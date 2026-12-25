import AppKit
import SwiftUI
import UniformTypeIdentifiers
import PrismCoreBridge
import PrismDesign
import PrismWire

/// Isolated leaf toolbar item so 4 Hz `totalDownloadSpeed` ticks NEVER rebuild `NSToolbarView` or sibling buttons.
private struct LiveSpeedToolbarButton: View {
    @Bindable var store: PrismStore
    @Environment(\.prismAccentColor) private var accentColor
    @State private var showSpeedPopover = false
    @State private var customLimitMB: Double = 5.0

    var body: some View {
        Button {
            let current = store.settings.downloads.speedLimit
            customLimitMB = current > 0 ? max(0.5, Double(current) / 1_048_576.0) : 5.0
            showSpeedPopover.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: store.settings.downloads.speedLimiterEnabled ? "gauge.with.dots.needle.33percent" : "arrow.down.circle")
                    .foregroundStyle(store.settings.downloads.speedLimiterEnabled ? PrismPalette.paused : accentColor)
                Text(PrismFormat.speed(store.totalDownloadSpeed))
                    .font(.callout.monospacedDigit().weight(.medium))
            }
        }
        .help("实时总下载速率与全局限速控制")
        .popover(isPresented: $showSpeedPopover, arrowEdge: .bottom) {
            speedLimiterPopover
        }
    }

    private var speedLimiterPopover: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("全局限速与完成后动作", systemImage: "speedometer")
                    .font(.headline)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { store.settings.downloads.speedLimiterEnabled },
                    set: { _ in Task { await store.toggleSpeedLimiter() } }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("快速预设上限")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach([1, 5, 10, 20, 50], id: \.self) { mb in
                        Button("\(mb) MB/s") {
                            customLimitMB = Double(mb)
                            let bytes = UInt64(mb) * 1_048_576
                            Task {
                                await store.patchSettings([
                                    "downloads": [
                                        "speedLimit": bytes,
                                        "speedLimiterEnabled": true
                                    ]
                                ])
                            }
                        }
                        .prismGlassButton(
                            prominent: store.settings.downloads.speedLimiterEnabled
                                && store.settings.downloads.speedLimit == UInt64(mb) * 1_048_576
                        )
                        .controlSize(.small)
                    }
                }
            }

            HStack {
                Text("自定义：\(String(format: "%.1f", customLimitMB)) MB/s")
                    .font(.callout.monospacedDigit())
                Slider(value: $customLimitMB, in: 0.5...100, step: 0.5) { editing in
                    if !editing {
                        let bytes = UInt64(customLimitMB * 1_048_576.0)
                        Task {
                            await store.patchSettings(["downloads": ["speedLimit": bytes]])
                        }
                    }
                }
            }

            Divider()

            HStack {
                Text("全部下载完成后")
                    .font(.callout)
                Spacer()
                Menu(store.whenDoneAction.localizedTitle) {
                    ForEach([PostAction.none, .sound, .exit, .sleep, .lock, .shutdown], id: \.self) { act in
                        Button(act.localizedTitle) {
                            Task { await store.setWhenDone(act) }
                        }
                    }
                }
                .frame(width: 140)
            }
        }
        .padding(16)
        .frame(width: 340)
    }
}

struct MainToolbarContent: ToolbarContent {
    @Bindable var store: PrismStore
    @Environment(\.openWindow) private var openWindow

    var body: some ToolbarContent {
        // Cluster 1: Add & Capture
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                store.showNewURLSheet = true
            } label: {
                Label("新建下载", systemImage: "plus")
            }
            .keyboardShortcut("n", modifiers: .command)
            .help("新建直链、磁力或批量下载 (⌘N)")

            Button {
                store.showVideoURLPrompt = true
            } label: {
                Label("视频选画质", systemImage: "film.stack")
            }
            .help("使用 yt-dlp 解析网页视频或播放列表画质")

            Button {
                pickTorrentFile()
            } label: {
                Label("打开种子", systemImage: "point.3.connected.trianglepath.dotted")
            }
            .help("打开本地 .torrent 种子文件")
        }

        PrismToolbarSpacer(.fixed)

        // Cluster 2: Task Controls
        ToolbarItemGroup(placement: .primaryAction) {
            let hasSelection = !store.selectedItemIDs.isEmpty
            Button {
                let ids = Array(store.selectedItemIDs)
                Task {
                    if hasSelection {
                        await store.startItems(ids)
                    } else {
                        await store.resumeAll()
                    }
                }
            } label: {
                Label(hasSelection ? "开始选中" : "全部继续", systemImage: "play.fill")
            }
            .help(hasSelection ? "继续选中的下载任务" : "继续所有暂停任务")

            Button {
                let ids = Array(store.selectedItemIDs)
                Task {
                    if hasSelection {
                        await store.pauseItems(ids)
                    } else {
                        await store.pauseAll()
                    }
                }
            } label: {
                Label(hasSelection ? "暂停选中" : "全部暂停", systemImage: "pause.fill")
            }
            .help(hasSelection ? "暂停选中的下载任务" : "暂停所有活跃任务")

            if store.selectedFilter == .trash {
                Button(role: .destructive) {
                    Task { await store.emptyTrash() }
                } label: {
                    Label("清空废纸篓", systemImage: "trash.slash")
                }
                .help("清空废纸篓记录")
            } else {
                Button {
                    Task { await store.removeCompleted() }
                } label: {
                    Label("清理已完成", systemImage: "sparkles")
                }
                .help("从列表中移除已完成且未置顶的记录（保留磁盘文件）")
            }
        }

        PrismToolbarSpacer(.flexible)

        // Cluster 3: Isolated Live Speed Pill + Sort + Toolbox Secondary Menu + Inspector
        ToolbarItemGroup(placement: .primaryAction) {
            LiveSpeedToolbarButton(store: store)

            Menu {
                Picker("排序方式", selection: $store.sortOrder) {
                    ForEach(DownloadSortOrder.allCases, id: \.self) { order in
                        Text(order.rawValue).tag(order)
                    }
                }
            } label: {
                Label("排序", systemImage: "arrow.up.arrow.down")
            }
            .help("切换列表排序规则")

            Menu {
                Button {
                    openWindow(id: "grabber")
                } label: {
                    Label("站点爬虫 (Site Grabber)…", systemImage: "globe.americas")
                }

                Button {
                    openWindow(id: "media-tools")
                } label: {
                    Label("媒体工坊 (FFmpeg 转码与瘦身)…", systemImage: "wand.and.stars")
                }

                Button {
                    openWindow(id: "huggingface")
                } label: {
                    Label("Hugging Face 模型下载…", systemImage: "cpu")
                }

                Divider()

                Toggle(
                    "显示桌面液态玻璃悬浮球",
                    isOn: Binding(
                        get: { store.showDropzone },
                        set: { _ in store.toggleDropzone() }
                    )
                )
            } label: {
                Label("工具箱", systemImage: "wrench.and.screwdriver")
            }
            .help("高级工具箱与桌面悬浮球")

            Button {
                store.showInspector.toggle()
            } label: {
                Label("分段详情", systemImage: "sidebar.trailing")
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            .help("展开或收起右侧分段连接与速度曲线抽屉 (⌥⌘I)")
        }
    }

    private func pickTorrentFile() {
        let panel = NSOpenPanel()
        panel.title = "选择 BitTorrent 种子文件"
        panel.allowedContentTypes = [UTType(filenameExtension: "torrent") ?? .data]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            store.activeTorrentSource = url.path
        }
    }
}
