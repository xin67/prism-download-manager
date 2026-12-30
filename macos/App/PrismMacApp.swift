import AppKit
import Darwin
import SwiftUI
import PrismCoreBridge
import PrismDesign
import PrismWire

/// Forwarding `NSWindowDelegate` proxy that preserves SwiftUI's internal `AppKitWindowDelegate`
/// (critical for macOS 26 `NavigationSplitView` Stage Manager transitions, occlusion updates,
/// Liquid Glass vibrancy, and toolbar sync) while intercepting only the close button.
@MainActor
private final class MainWindowDelegateProxy: NSObject, NSWindowDelegate {
    nonisolated(unsafe) weak var forwardDelegate: NSWindowDelegate?
    let onShouldClose: (NSWindow) -> Bool
    let onWillClose: (NSWindow) -> Void

    init(
        forwardDelegate: NSWindowDelegate?,
        onShouldClose: @escaping (NSWindow) -> Bool,
        onWillClose: @escaping (NSWindow) -> Void
    ) {
        self.forwardDelegate = forwardDelegate
        self.onShouldClose = onShouldClose
        self.onWillClose = onWillClose
        super.init()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if !onShouldClose(sender) {
            return false
        }
        return forwardDelegate?.windowShouldClose?(sender) ?? true
    }

    func windowWillClose(_ notification: Notification) {
        if let win = notification.object as? NSWindow {
            onWillClose(win)
        }
        forwardDelegate?.windowWillClose?(notification)
    }

    nonisolated override func responds(to aSelector: Selector!) -> Bool {
        if super.responds(to: aSelector) { return true }
        guard Thread.isMainThread, let forward = forwardDelegate else { return false }
        return forward.responds(to: aSelector)
    }

    nonisolated override func forwardingTarget(for aSelector: Selector!) -> Any? {
        guard Thread.isMainThread, let forward = forwardDelegate, forward.responds(to: aSelector) else {
            return nil
        }
        return forward
    }
}

@MainActor
final class PrismAppDelegate: NSObject, NSApplicationDelegate {
    let store = PrismStore()
    var dropzoneController: FloatingDropzoneController?
    weak var mainWindow: NSWindow?
    private var mainWindowDelegateProxy: MainWindowDelegateProxy?
    var openWindowByID: ((String) -> Void)?
    var isTerminating = false
    private var hasCompletedAsyncShutdown = false
    let startedInBackground: Bool = {
        let args = CommandLine.arguments
        return args.contains("--background") || args.contains("--minimized")
    }()

    func registerOpenWindow(_ action: OpenWindowAction) {
        openWindowByID = { id in
            action(id: id)
        }
        store.onOpenWindowID = { id in
            NSApp.activate(ignoringOtherApps: true)
            action(id: id)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Prism handles all networking in Rust (reqwest); zero out Foundation's idle URLCache.
        URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0)

        dropzoneController = FloatingDropzoneController(store: store)

        store.onShowMainWindow = { [weak self] in
            self?.bringMainWindowToFront()
        }
        store.onDropzoneVisibilityChanged = { [weak self] visible in
            self?.dropzoneController?.setVisible(visible)
        }
        store.onQuitRequested = { [weak self] in
            self?.performGracefulQuit()
        }
        store.onAppearanceChanged = { [weak self] appearance in
            self?.applyGlobalAppAppearance(appearance)
        }
        store.isMainWindowVisible = { [weak self] in
            self?.mainWindow?.isVisible == true
        }

        if startedInBackground {
            NSApp.setActivationPolicy(.accessory)
        } else {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }

        // macOS 26 natively resolves Light/Dark Dock icons from Assets.car without decoding a 1024px .icns bitmap into RAM.
        if Bundle.main.url(forResource: "Assets", withExtension: "car") == nil {
            applyAdaptiveApplicationIcon()
            DistributedNotificationCenter.default().addObserver(
                self,
                selector: #selector(interfaceThemeChanged),
                name: Notification.Name("AppleInterfaceThemeChangedNotification"),
                object: nil
            )
        }

        Task {
            await store.boot()
            applyGlobalAppAppearance(store.settings.appearance)
            handleLaunchArguments(CommandLine.arguments)
            if startedInBackground || store.settings.general.startMinimized {
                if let win = mainWindow {
                    win.orderOut(nil)
                }
                if store.settings.general.hideDockIcon {
                    NSApp.setActivationPolicy(.accessory)
                }
            }
        }
    }

    /// Synchronizes AppKit-level `NSApp.appearance` so every window titlebar, menu, sheet, open panel,
    /// and floating NSPanel switches Light/Dark consistently alongside SwiftUI views.
    func applyGlobalAppAppearance(_ appearance: AppearanceSettings) {
        switch appearance.theme {
        case "light":
            NSApp.appearance = NSAppearance(named: .aqua)
        case "dark":
            NSApp.appearance = NSAppearance(named: .darkAqua)
        default:
            NSApp.appearance = nil
        }
    }

    @objc private func interfaceThemeChanged() {
        applyAdaptiveApplicationIcon()
    }

    private func applyAdaptiveApplicationIcon() {
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if isDark,
           let darkURL = Bundle.main.url(forResource: "AppIcon-Dark", withExtension: "icns"),
           let darkImg = NSImage(contentsOf: darkURL)
        {
            NSApp.applicationIconImage = darkImg
        } else if let lightURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
                  let lightImg = NSImage(contentsOf: lightURL)
        {
            NSApp.applicationIconImage = lightImg
        }
    }

    func attachMainWindow(_ window: NSWindow) {
        guard mainWindow !== window else { return }
        mainWindow = window
        window.isReleasedWhenClosed = false

        // Wrap SwiftUI's internal AppKitWindowDelegate instead of overwriting it so Stage Manager
        // occlusion/focus/resize transitions never desync `NavigationSplitView` or sidebar vibrancy.
        let existing = (window.delegate as? MainWindowDelegateProxy)?.forwardDelegate ?? window.delegate
        let proxy = MainWindowDelegateProxy(
            forwardDelegate: existing,
            onShouldClose: { [weak self] win in
                self?.handleMainWindowShouldClose(win) ?? true
            },
            onWillClose: { [weak self] win in
                self?.handleMainWindowWillClose(win)
            }
        )
        mainWindowDelegateProxy = proxy
        window.delegate = proxy
    }

    /// Intercepts the top-left native red close traffic light button:
    /// hides the `NSWindow` via `orderOut(nil)` when `closeToTray` is enabled so `NavigationSplitView`
    /// and the sidebar stay mounted (zero reload, preserved scroll offset & width, no macOS 26
    /// scrollbar compositing glitches on reopen) while returning unused heap arenas to macOS.
    private func handleMainWindowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === mainWindow, !isTerminating else { return true }
        if store.settings.general.closeToTray && !store.settings.general.hideTrayIcon {
            sender.orderOut(nil)
            if store.settings.general.hideDockIcon && NSApp.activationPolicy() != .accessory {
                NSApp.setActivationPolicy(.accessory)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                malloc_zone_pressure_relief(nil, 0)
            }
            return false
        } else {
            performGracefulQuit()
            return false
        }
    }

    private func handleMainWindowWillClose(_ win: NSWindow) {
        guard win === mainWindow else { return }
        mainWindow = nil
        mainWindowDelegateProxy = nil
        if !isTerminating {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                malloc_zone_pressure_relief(nil, 0)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            bringMainWindowToFront()
            return false
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            for url in urls {
                if url.isFileURL {
                    if url.pathExtension.lowercased() == "torrent" {
                        store.activeTorrentSource = url.path
                        bringMainWindowToFront()
                    }
                    continue
                }
                switch url.scheme?.lowercased() {
                case "magnet":
                    store.activeTorrentSource = url.absoluteString
                    bringMainWindowToFront()
                case "http", "https", "ftp":
                    await store.addURL(url.absoluteString)
                    bringMainWindowToFront()
                default:
                    // Ignore unrelated URL schemes instead of feeding them to the download engine.
                    continue
                }
            }
        }
    }

    /// Performs asynchronous download checkpointing & `ipc.json` cleanup off the main thread
    /// so `⌘Q` / Dock Quit never freezes the UI with a beachball.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if hasCompletedAsyncShutdown {
            return .terminateNow
        }
        guard !isTerminating else {
            return .terminateLater
        }
        isTerminating = true
        Task { @MainActor in
            await store.shutdown()
            hasCompletedAsyncShutdown = true
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Idempotent synchronous fallback for abrupt OS logout/termination paths that bypass `applicationShouldTerminate`.
    func applicationWillTerminate(_ notification: Notification) {
        isTerminating = true
        store.shutdownSync()
    }

    func bringMainWindowToFront() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate(ignoringOtherApps: true)
        if let win = mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain && $0.identifier?.rawValue == "main" }) {
            if win.isMiniaturized {
                win.deminiaturize(nil)
            }
            win.makeKeyAndOrderFront(nil)
        } else if let open = openWindowByID {
            open("main")
            DispatchQueue.main.async { [weak self] in
                NSApp.activate(ignoringOtherApps: true)
                self?.mainWindow?.makeKeyAndOrderFront(nil)
            }
        }
    }

    func performGracefulQuit() {
        NSApp.terminate(nil)
    }

    private func handleLaunchArguments(_ args: [String]) {
        for arg in args.dropFirst() where !arg.hasPrefix("--") {
            if arg.lowercased().hasPrefix("magnet:") || arg.lowercased().hasSuffix(".torrent") {
                store.activeTorrentSource = arg
                bringMainWindowToFront()
            } else if arg.contains("://") {
                Task {
                    await store.addURL(arg)
                    bringMainWindowToFront()
                }
            }
        }
    }
}

/// One-shot NSWindow resolver that hooks `viewDidMoveToWindow` once without firing on every SwiftUI update.
final class WindowBridgeNSView: NSView {
    var onResolve: ((NSWindow) -> Void)?
    private weak var resolvedWindow: NSWindow?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let win = window, win !== resolvedWindow else { return }
        resolvedWindow = win
        onResolve?(win)
    }
}

struct MainWindowAccessor: NSViewRepresentable {
    let onResolve: (NSWindow) -> Void

    func makeNSView(context: Context) -> WindowBridgeNSView {
        let view = WindowBridgeNSView()
        view.onResolve = onResolve
        return view
    }

    func updateNSView(_ nsView: WindowBridgeNSView, context: Context) {
        // Intentionally empty: window is bound once in `viewDidMoveToWindow()`.
    }
}

/// Isolated leaf label for `MenuBarExtra` so 4 Hz download speed updates NEVER invalidate `AppGraph`.
/// Also captures `@Environment(\.openWindow)` at launch so `--background` and closed-to-tray sessions can reopen `"main"`.
private struct MenuBarStatusLabel: View {
    let store: PrismStore
    let onRegisterOpenWindow: (OpenWindowAction) -> Void
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: store.activeDownloadCount > 0
                  ? "arrow.down.circle.fill"
                  : "arrow.down.circle")
            if store.totalDownloadSpeed > 0 {
                Text(PrismFormat.speed(store.totalDownloadSpeed))
                    .font(.caption2.monospacedDigit())
            }
        }
        .onAppear {
            onRegisterOpenWindow(openWindow)
        }
    }
}

/// Thin wrapper so auxiliary windows observe global appearance, accent tint, and lightweight mode
/// inside their own view graph rather than invalidating `App.body`.
private struct ToolWindowContainer<Content: View>: View {
    let store: PrismStore
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .prismThemed(appearance: store.settings.appearance)
    }
}

/// Unconditional root wrapper for the main `Window` scene so observing `settings.appearance`
/// stays local to the main window graph without invalidating `App.body`, while keeping
/// `NavigationSplitView` permanently mounted as the direct root (zero reload on background reopen).
private struct MainWindowRoot: View {
    let store: PrismStore
    let onAttachWindow: (NSWindow) -> Void
    let onRegisterOpenWindow: (OpenWindowAction) -> Void
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        MainSplitView(store: store, onAttachWindow: onAttachWindow)
            .prismThemed(appearance: store.settings.appearance)
            .onAppear {
                onRegisterOpenWindow(openWindow)
            }
            .frame(minWidth: 680, minHeight: 440)
    }
}

@main
struct PrismMacApp: App {
    @NSApplicationDelegateAdaptor(PrismAppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        // 1. Primary macOS 26+ Liquid Glass Split Window (native top-left Red/Yellow/Green traffic lights)
        Window("Prism", id: "main") {
            MainWindowRoot(
                store: appDelegate.store,
                onAttachWindow: { window in appDelegate.attachMainWindow(window) },
                onRegisterOpenWindow: { action in appDelegate.registerOpenWindow(action) }
            )
        }
        .defaultLaunchBehavior(appDelegate.startedInBackground ? .suppressed : .presented)
        .restorationBehavior(.disabled)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1120, height: 720)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .appVisibility) {
                Button("显示 Prism 主窗口") {
                    if appDelegate.openWindowByID == nil {
                        appDelegate.registerOpenWindow(openWindow)
                    }
                    appDelegate.bringMainWindowToFront()
                }
                .keyboardShortcut("0", modifiers: .command)
            }
            CommandGroup(after: .textEditing) {
                Button("搜索下载任务") {
                    if appDelegate.openWindowByID == nil {
                        appDelegate.registerOpenWindow(openWindow)
                    }
                    appDelegate.bringMainWindowToFront()
                    appDelegate.store.searchFocusRequestID += 1
                }
                .keyboardShortcut("f", modifiers: .command)
            }
            CommandMenu("工具箱") {
                Button("站点爬虫 (Site Grabber)…") {
                    openWindow(id: "grabber")
                }
                .keyboardShortcut("1", modifiers: [.command, .shift])

                Button("媒体工坊 (FFmpeg 转码与体积瘦身)…") {
                    openWindow(id: "media-tools")
                }
                .keyboardShortcut("2", modifiers: [.command, .shift])

                Button("Hugging Face 模型下载…") {
                    openWindow(id: "huggingface")
                }
                .keyboardShortcut("3", modifiers: [.command, .shift])

                Divider()

                Button("切换桌面液态玻璃悬浮球") {
                    appDelegate.store.toggleDropzone()
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            }
        }

        // 2. Retained Power Tools (Site Grabber, FFmpeg Media Tools, Hugging Face) — NO Prism Send!
        Window("站点爬虫", id: "grabber") {
            ToolWindowContainer(store: appDelegate.store) {
                SiteGrabberView(store: appDelegate.store)
            }
        }
        .defaultLaunchBehavior(.suppressed)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 860, height: 560)
        .windowToolbarStyle(.unified)

        Window("媒体工坊", id: "media-tools") {
            ToolWindowContainer(store: appDelegate.store) {
                MediaToolsView(store: appDelegate.store)
            }
        }
        .defaultLaunchBehavior(.suppressed)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 780, height: 560)
        .windowToolbarStyle(.unified)

        Window("Hugging Face 模型下载", id: "huggingface") {
            ToolWindowContainer(store: appDelegate.store) {
                HuggingFaceView(store: appDelegate.store)
            }
        }
        .defaultLaunchBehavior(.suppressed)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 800, height: 580)
        .windowToolbarStyle(.unified)

        // 3. Native macOS Settings (⌘,)
        Settings {
            ToolWindowContainer(store: appDelegate.store) {
                PrismSettingsView(store: appDelegate.store)
            }
        }
        .windowResizability(.contentMinSize)

        // 4. Native macOS MenuBarExtra Tray
        // Strictly guarded against macOS 26/27 KVO re-entrant `isInserted` write-backs!
        MenuBarExtra(
            isInserted: Binding(
                get: { appDelegate.store.showMenuBarIcon },
                set: { inserted in
                    appDelegate.store.setMenuBarIconVisible(inserted)
                }
            )
        ) {
            PrismMenuBarView(store: appDelegate.store)
        } label: {
            MenuBarStatusLabel(store: appDelegate.store) { action in
                appDelegate.registerOpenWindow(action)
            }
        }
    }
}
