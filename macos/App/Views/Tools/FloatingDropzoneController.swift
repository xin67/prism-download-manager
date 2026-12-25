import AppKit
import SwiftUI
import UniformTypeIdentifiers
import PrismCoreBridge
import PrismDesign
import PrismWire

@MainActor
final class FloatingDropzoneController {
    private var panel: NSPanel?
    private var moveObserver: NSObjectProtocol?
    private unowned let store: PrismStore
    private let frameAutosaveKey = "PrismFloatingDropzoneOrigin"

    init(store: PrismStore) {
        self.store = store
    }

    func setVisible(_ visible: Bool) {
        if visible {
            show()
        } else {
            teardown()
        }
    }

    /// Fully releases the NSPanel, NSHostingView, Liquid Glass surface, and NotificationCenter observer
    /// so hiding the dropzone leaves zero memory or 4 Hz observation overhead behind.
    private func teardown() {
        if let observer = moveObserver {
            NotificationCenter.default.removeObserver(observer)
            moveObserver = nil
        }
        if let p = panel {
            p.contentView = nil
            p.orderOut(nil)
            p.close()
            panel = nil
        }
    }

    private func show() {
        if let panel {
            panel.orderFrontRegardless()
            return
        }

        let host = NSHostingView(rootView: FloatingDropzoneOrbView(store: store))
        host.sizingOptions = [.intrinsicContentSize]
        let idealSize = host.fittingSize
        let initialRect = NSRect(
            x: 0,
            y: 0,
            width: max(214, idealSize.width),
            height: max(62, idealSize.height)
        )

        let p = NSPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.contentView = host
        p.setContentSize(initialRect.size)

        if let saved = UserDefaults.standard.string(forKey: frameAutosaveKey) {
            let pt = NSPointFromString(saved)
            p.setFrameOrigin(pt)
        } else if let screen = NSScreen.main?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: screen.maxX - initialRect.width - 28, y: screen.minY + 90))
        }

        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: p,
            queue: .main
        ) { [weak p, frameAutosaveKey] _ in
            MainActor.assumeIsolated {
                guard let origin = p?.frame.origin else { return }
                UserDefaults.standard.set(NSStringFromPoint(origin), forKey: frameAutosaveKey)
            }
        }

        self.panel = p
        p.orderFrontRegardless()
    }
}

private struct FloatingDropzoneOrbView: View {
    @Bindable var store: PrismStore
    @State private var isDropTargeted = false

    var body: some View {
        let accent = PrismPalette.resolvedAccent(for: store.settings.appearance)
        PrismGlassGroup(spacing: 8) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .stroke(.primary.opacity(0.12), lineWidth: 3)
                        .frame(width: 34, height: 34)

                    if store.activeDownloadCount > 0 {
                        Circle()
                            .trim(from: 0, to: max(0.08, store.overallActiveFraction))
                            .stroke(
                                accent,
                                style: StrokeStyle(lineWidth: 3, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .frame(width: 34, height: 34)
                    }

                    Image(systemName: isDropTargeted ? "plus.circle.fill" : "arrow.down.to.line.compact")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(store.activeDownloadCount > 0 || isDropTargeted ? accent : .primary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    if store.activeDownloadCount > 0 {
                        Text(PrismFormat.speed(store.totalDownloadSpeed))
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .lineLimit(1)
                            .fixedSize()
                        Text("\(store.activeDownloadCount) 个任务进行中")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                    } else {
                        Text(isDropTargeted ? "松手立即下载" : "Prism 悬浮窗")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .fixedSize()
                        Text("拖入链接或种子")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }

                Button {
                    store.showDropzone = false
                    store.onDropzoneVisibilityChanged?(false)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("隐藏桌面悬浮球")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(minWidth: 202)
            .fixedSize()
            .prismGlass(.regular, in: Capsule(), interactive: true, tint: isDropTargeted ? accent : nil)
            .scaleEffect(isDropTargeted ? 1.04 : 1.0)
            .animation(.bouncy(duration: 0.28), value: isDropTargeted)
        }
        .padding(8)
        .prismThemed(appearance: store.settings.appearance)
        .onTapGesture(count: 2) {
            store.onShowMainWindow?()
        }
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $isDropTargeted) { providers in
            for provider in providers {
                if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                        let url = (data as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) } ?? (data as? URL)
                        guard let fileURL = url else { return }
                        Task { @MainActor in
                            if fileURL.pathExtension.lowercased() == "torrent" {
                                store.activeTorrentSource = fileURL.path
                                store.onShowMainWindow?()
                            }
                        }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { data, _ in
                        let url = (data as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) } ?? (data as? URL)
                        guard let str = url?.absoluteString else { return }
                        Task { @MainActor in
                            await store.addURL(str)
                            store.onShowMainWindow?()
                        }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { data, _ in
                        let text = (data as? Data).flatMap { String(data: $0, encoding: .utf8) } ?? (data as? String)
                        guard let clean = text?.trimmingCharacters(in: .whitespacesAndNewlines), !clean.isEmpty else { return }
                        Task { @MainActor in
                            await store.addURL(clean)
                            store.onShowMainWindow?()
                        }
                    }
                }
            }
            return true
        }
    }
}
