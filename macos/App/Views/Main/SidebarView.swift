import AppKit
import SwiftUI
import PrismCoreBridge
import PrismDesign
import PrismWire

struct SidebarView: View {
    @Bindable var store: PrismStore

    private func count(for filter: SidebarFilter) -> Int {
        store.sidebarCounts.count(for: filter)
    }

    /// Official SwiftUI `ListItemTint` synced to the user's chosen global accent color.
    /// Passing `nil` defers to macOS system accent; AppKit automatically inverts both icon and text
    /// to crisp white on active selected rows.
    private var sidebarItemTint: ListItemTint? {
        if let custom = PrismPalette.tintOverride(for: store.settings.appearance) {
            return .preferred(custom)
        }
        return nil
    }

    var body: some View {
        List(selection: $store.selectedFilter) {
            Section("任务视图") {
                sidebarRow(filter: .all, title: "全部任务", icon: "tray.full.fill")
                sidebarRow(filter: .downloading, title: "下载中", icon: "arrow.down.circle.fill")
                sidebarRow(filter: .unfinished, title: "未完成", icon: "clock.fill")
                sidebarRow(filter: .completed, title: "已完成", icon: "checkmark.circle.fill")
                sidebarRow(filter: .pinned, title: "已置顶", icon: "pin.fill")
                sidebarRow(filter: .trash, title: "废纸篓", icon: "trash.fill")
            }

            if store.settings.appearance.showCategories && !store.categories.isEmpty {
                Section("文件分类") {
                    ForEach(store.categories) { cat in
                        sidebarRow(
                            filter: .category(cat.id),
                            title: cat.localizedName,
                            icon: sidebarCategoryIcon(cat.id)
                        )
                        .contextMenu {
                            Button("在 Finder 中打开分类目录") {
                                let dir = cat.saveDir ?? store.settings.downloads.defaultDir
                                if !dir.isEmpty {
                                    NSWorkspace.shared.open(URL(fileURLWithPath: dir))
                                }
                            }
                        }
                    }
                }
            }

            if !store.queues.isEmpty {
                Section("调度队列") {
                    ForEach(store.queues) { queue in
                        let filter = SidebarFilter.queue(queue.id)
                        Label(
                            queue.localizedName,
                            systemImage: queue.running ? "bolt.horizontal.circle.fill" : "list.bullet.rectangle.fill"
                        )
                        .listItemTint(sidebarItemTint)
                        .badge(count(for: filter))
                        .tag(filter)
                        .contextMenu {
                            Button {
                                Task {
                                    if queue.running {
                                        await store.stopQueue(queue.id)
                                    } else {
                                        await store.startQueue(queue.id)
                                    }
                                }
                            } label: {
                                Label(
                                    queue.running ? "停止此队列" : "启动此队列",
                                    systemImage: queue.running ? "stop.fill" : "play.fill"
                                )
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .prismScrollEdgeEffect(.soft, for: .vertical)
    }

    @ViewBuilder
    private func sidebarRow(filter: SidebarFilter, title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .listItemTint(sidebarItemTint)
            .badge(count(for: filter))
            .tag(filter)
    }

    private func sidebarCategoryIcon(_ categoryId: String) -> String {
        switch categoryId {
        case "video": return "play.rectangle.fill"
        case "music", "audio": return "waveform"
        case "compressed", "archive": return "doc.zipper"
        case "documents": return "doc.text.fill"
        case "programs": return "shippingbox.fill"
        case "images": return "photo.fill"
        default: return "doc.fill"
        }
    }
}
