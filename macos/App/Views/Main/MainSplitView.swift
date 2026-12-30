import AppKit
import SwiftUI
import PrismCoreBridge
import PrismDesign
import PrismWire

struct MainSplitView: View {
    @Bindable var store: PrismStore
    var onAttachWindow: ((NSWindow) -> Void)? = nil
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var isSearchPresented = false
    @State private var videoURLInput = ""

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(store: store)
                .navigationSplitViewColumnWidth(min: 185, ideal: 215, max: 270)
        } detail: {
            DownloadListView(store: store)
                .background {
                    if let onAttachWindow {
                        MainWindowAccessor(onResolve: onAttachWindow)
                            .frame(width: 0, height: 0)
                            .allowsHitTesting(false)
                    }
                }
                .navigationTitle(currentNavigationTitle)
                .navigationSubtitle(currentNavigationSubtitle)
                .searchable(text: $store.searchText, isPresented: $isSearchPresented, placement: .toolbar, prompt: "搜索任务")
                .onChange(of: store.searchFocusRequestID) { _, _ in
                    isSearchPresented = true
                }
                .toolbar {
                    MainToolbarContent(store: store)
                }
                .inspector(isPresented: $store.showInspector) {
                    DownloadInspectorView(store: store)
                }
        }
        // Native macOS 26 morphing sheets for all foreground capture flows
        .sheet(isPresented: $store.showNewURLSheet) {
            NewDownloadSheet(store: store)
                .prismThemed(appearance: store.settings.appearance)
        }
        .sheet(item: $store.activeCapture) { capture in
            CaptureConfirmSheet(store: store, capture: capture)
                .prismThemed(appearance: store.settings.appearance)
        }
        .sheet(item: $store.activeVideoCapture) { videoCap in
            VideoPickerSheet(store: store, videoCapture: videoCap)
                .prismThemed(appearance: store.settings.appearance)
        }
        .sheet(item: $store.activeBatch) { batch in
            BatchDownloadSheet(store: store, batch: batch)
                .prismThemed(appearance: store.settings.appearance)
        }
        .sheet(isPresented: Binding(
            get: { store.activeTorrentSource != nil },
            set: { if !$0 { store.activeTorrentSource = nil } }
        )) {
            if let src = store.activeTorrentSource {
                TorrentPickerSheet(store: store, source: src)
                    .prismThemed(appearance: store.settings.appearance)
            }
        }
        .alert("解析视频链接", isPresented: $store.showVideoURLPrompt) {
            TextField("https://www.youtube.com/watch?v=...", text: $videoURLInput)
            Button("取消", role: .cancel) {}
            Button("解析画质") {
                let url = videoURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
                if !url.isEmpty {
                    Task { await store.openVideoPicker(url: url) }
                }
            }
        }
        .onChange(of: store.showVideoURLPrompt) { _, opened in
            if opened {
                if let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   clip.hasPrefix("http://") || clip.hasPrefix("https://")
                {
                    videoURLInput = clip
                } else {
                    videoURLInput = ""
                }
            }
        }
        .alert("提示", isPresented: Binding(
            get: { store.alertMessage != nil },
            set: { if !$0 { store.alertMessage = nil } }
        )) {
            Button("确定", role: .cancel) { store.alertMessage = nil }
        } message: {
            Text(store.alertMessage ?? "")
        }
    }

    private var currentNavigationTitle: String {
        switch store.selectedFilter {
        case .category(let id):
            return store.categories.first(where: { $0.id == id })?.localizedName ?? "文件分类"
        case .queue(let id):
            return store.queues.first(where: { $0.id == id })?.localizedName ?? "调度队列"
        default:
            return store.selectedFilter.title
        }
    }

    private var currentNavigationSubtitle: String {
        let count = store.cachedFilteredItems.count
        if store.activeDownloadCount > 0 {
            return "\(count) 项 · \(store.activeDownloadCount) 个活跃任务"
        }
        return "\(count) 项"
    }
}
