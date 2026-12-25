import AppKit
import SwiftUI
import PrismCoreBridge
import PrismDesign
import PrismWire

struct SidebarView: View {
    @Bindable var store: PrismStore
    @Environment(\.prismAccentColor) private var accentColor

    private func count(for filter: SidebarFilter) -> Int {
        store.sidebarCounts.count(for: filter)
    }

    var body: some View {
        List(selection: $store.selectedFilter) {
            Section("任务视图") {
                sidebarRow(filter: .all, title: "全部任务", icon: "tray.full")
                sidebarRow(filter: .downloading, title: "下载中", icon: "arrow.down.circle")
                sidebarRow(filter: .unfinished, title: "未完成", icon: "clock")
                sidebarRow(filter: .completed, title: "已完成", icon: "checkmark.circle")
                sidebarRow(filter: .pinned, title: "已置顶", icon: "pin")
                sidebarRow(filter: .trash, title: "废纸篓", icon: "trash")
            }

            if store.settings.appearance.showCategories && !store.categories.isEmpty {
                Section("文件分类") {
                    ForEach(store.categories) { cat in
                        sidebarRow(
                            filter: .category(cat.id),
                            title: cat.localizedName,
                            icon: PrismPalette.categoryIcon(categoryId: cat.id)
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
                        let isSelected = store.selectedFilter == filter
                        let c = count(for: filter)
                        HStack(spacing: 8) {
                            Image(systemName: queue.running ? "bolt.horizontal.circle" : "list.number")
                                .symbolRenderingMode(.monochrome)
                                .foregroundStyle(isSelected ? accentColor : .secondary)
                                .frame(width: 18)
                            Text(queue.localizedName)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if c > 0 {
                                Text("\(c)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Button {
                                Task {
                                    if queue.running {
                                        await store.stopQueue(queue.id)
                                    } else {
                                        await store.startQueue(queue.id)
                                    }
                                }
                            } label: {
                                Image(systemName: queue.running ? "stop.fill" : "play.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help(queue.running ? "停止队列" : "启动队列")
                        }
                        .tag(filter)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .prismScrollEdgeEffect(.soft, for: .vertical)
    }

    @ViewBuilder
    private func sidebarRow(filter: SidebarFilter, title: String, icon: String) -> some View {
        let total = count(for: filter)
        let isSelected = store.selectedFilter == filter
        HStack(spacing: 8) {
            Image(systemName: icon)
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(isSelected ? accentColor : .secondary)
                .frame(width: 18)
            Text(title)
                .lineLimit(1)
            Spacer(minLength: 4)
            if total > 0 {
                Text("\(total)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .tag(filter)
    }
}
