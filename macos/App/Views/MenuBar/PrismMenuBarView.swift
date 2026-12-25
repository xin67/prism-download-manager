import AppKit
import SwiftUI
import PrismCoreBridge
import PrismWire

struct PrismMenuBarView: View {
    @Bindable var store: PrismStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if store.activeDownloadCount > 0 {
            Text("正在下载 \(store.activeDownloadCount) 项 · \(PrismFormat.speed(store.totalDownloadSpeed))")
        } else {
            Text("Prism 就绪（空闲）")
        }

        Divider()

        Button("显示 Prism 主窗口") {
            openWindow(id: "main")
            store.onShowMainWindow?()
        }
        .keyboardShortcut("0", modifiers: .command)

        Button("新建下载任务…") {
            openWindow(id: "main")
            store.onShowMainWindow?()
            store.showNewURLSheet = true
        }
        .keyboardShortcut("n", modifiers: .command)

        Divider()

        Button("全部继续") {
            Task { await store.resumeAll() }
        }
        Button("全部暂停") {
            Task { await store.pauseAll() }
        }

        Toggle("启用全局限速", isOn: Binding(
            get: { store.settings.downloads.speedLimiterEnabled },
            set: { _ in Task { await store.toggleSpeedLimiter() } }
        ))

        Toggle("显示液态玻璃桌面悬浮球", isOn: Binding(
            get: { store.showDropzone },
            set: { _ in store.toggleDropzone() }
        ))

        Divider()

        Menu("打开高级工具") {
            Button("站点爬虫 (Site Grabber)") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "grabber")
            }
            Button("媒体转码与体积瘦身 (FFmpeg)") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "media-tools")
            }
            Button("Hugging Face 模型高速下载") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "huggingface")
            }
        }

        SettingsLink {
            Text("设置…")
        }
        .keyboardShortcut(",", modifiers: .command)

        Divider()

        Button("退出 Prism") {
            store.onQuitRequested?()
        }
        .keyboardShortcut("q", modifiers: .command)
    }
}
