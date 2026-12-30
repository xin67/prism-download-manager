import AppKit
import SwiftUI
import UniformTypeIdentifiers
import PrismCoreBridge
import PrismDesign
import PrismWire

struct DownloadListView: View {
    @Bindable var store: PrismStore
    @Environment(\.prismAccentColor) private var accentColor
    @State private var isDropTargeted = false
    @State private var archivePasswordPromptItem: DownloadItem?
    @State private var archivePasswordInput = ""

    var body: some View {
        let displayed = store.cachedFilteredItems

        Group {
            if displayed.isEmpty {
                emptyStateView
            } else {
                List(selection: $store.selectedItemIDs) {
                    ForEach(displayed) { item in
                        DownloadRowHost(
                            store: store,
                            item: item,
                            compact: store.settings.appearance.density == "compact",
                            onToggleRun: { toggleItem(item) },
                            onOpen: { store.openItemInSystem(item) },
                            onReveal: { store.revealItemInFinder(item) }
                        )
                        .tag(item.id)
                        .onDrag {
                            let effectiveStatus = store.liveProgress[item.id]?.status ?? item.status
                            if effectiveStatus.isFinished && FileManager.default.fileExists(atPath: item.fullPath.path) {
                                return NSItemProvider(object: item.fullPath as NSURL)
                            }
                            return NSItemProvider(object: (item.finalUrl ?? item.url) as NSString)
                        }
                        .contextMenu {
                            rowContextMenu(for: item)
                        }
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: false))
                .prismScrollEdgeEffect(.soft, for: .vertical)
            }
        }
        .overlay {
            if isDropTargeted {
                ConcentricRectangle(corners: .concentric(minimum: .fixed(16)), isUniform: true)
                    .stroke(accentColor, style: StrokeStyle(lineWidth: 2.5, dash: [8, 6]))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .prismSafeAreaBar(edge: .bottom) {
            bottomOverlayBar
        }
        .alert("输入压缩包解压密码", isPresented: Binding(
            get: { archivePasswordPromptItem != nil },
            set: { if !$0 { archivePasswordPromptItem = nil } }
        )) {
            SecureField("解压密码", text: $archivePasswordInput)
            Button("取消", role: .cancel) { archivePasswordPromptItem = nil }
            Button("解压") {
                if let target = archivePasswordPromptItem {
                    let pwd = archivePasswordInput
                    archivePasswordPromptItem = nil
                    archivePasswordInput = ""
                    Task { _ = await store.extractArchiveItem(id: target.id, password: pwd, remember: true) }
                }
            }
        }
    }

    @ViewBuilder
    private var emptyStateView: some View {
        ContentUnavailableView {
            Label(
                store.searchText.isEmpty ? "暂无下载任务" : "未找到匹配的任务",
                systemImage: store.searchText.isEmpty ? "arrow.down.doc" : "magnifyingglass"
            )
        } description: {
            Text(
                store.searchText.isEmpty
                    ? "拖入链接或 .torrent 种子，或使用浏览器扩展与 ⌘N 开启最高 32 线程分段加速下载。"
                    : "请尝试更换搜索关键词或切换左侧分类视图。"
            )
        } actions: {
            if store.searchText.isEmpty {
                Button {
                    store.showNewURLSheet = true
                } label: {
                    Label("新建下载", systemImage: "plus")
                }
                .prismGlassButton(prominent: true)
            }
        }
    }

    @ViewBuilder
    private var bottomOverlayBar: some View {
        if let countdown = store.postActionCountdown {
            PrismGlassGroup(spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "timer")
                        .foregroundStyle(PrismPalette.paused)
                    Text("所有下载已完成，将在 \(countdown.seconds) 秒后执行「\(countdown.action.localizedTitle)」")
                        .font(.callout.monospacedDigit())
                    Button("立即取消") {
                        Task { await store.cancelPostAction() }
                    }
                    .prismGlassButton(prominent: true)
                    .controlSize(.small)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .prismGlass(.regular, in: Capsule())
                .padding(.bottom, 8)
            }
        } else if let toolProg = store.toolsDownloadBanner {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("正在准备媒体组件 \(toolProg.tool)… (\(PrismFormat.bytes(toolProg.downloaded)))")
                    .font(.caption.monospacedDigit())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .prismGlass(.regular, in: Capsule())
            .padding(.bottom, 8)
        }
    }

    private func toggleItem(_ item: DownloadItem) {
        let status = store.liveProgress[item.id]?.status ?? item.status
        Task {
            if status.isActive || status == .queued {
                await store.pauseItems([item.id])
            } else if status.isFinished {
                store.openItemInSystem(item)
            } else {
                await store.startItems([item.id])
            }
        }
    }

    @ViewBuilder
    private func rowContextMenu(for item: DownloadItem) -> some View {
        let targetIDs = store.selectedItemIDs.contains(item.id)
            ? Array(store.selectedItemIDs)
            : [item.id]
        let status = store.liveProgress[item.id]?.status ?? item.status

        if item.trashed {
            Button {
                Task { await store.restoreItems(targetIDs) }
            } label: {
                Label("还原任务", systemImage: "arrow.uturn.backward")
            }
            Divider()
            Button(role: .destructive) {
                Task { await store.deleteItems(targetIDs, deleteFiles: false, permanent: true) }
            } label: {
                Label("从列表彻底移除", systemImage: "trash")
            }
            Button(role: .destructive) {
                Task { await store.deleteItems(targetIDs, deleteFiles: true, permanent: true) }
            } label: {
                Label("彻底删除并移除磁盘文件", systemImage: "trash.fill")
            }
        } else {
            if status.isFinished {
                Button {
                    store.openItemInSystem(item)
                } label: {
                    Label("打开文件", systemImage: "arrow.up.forward.app")
                }
            }
            Button {
                store.revealItemInFinder(item)
            } label: {
                Label("在 Finder 中显示", systemImage: "folder")
            }

            if status.isFinished && item.isExtractableArchive {
                Button {
                    Task {
                        let out = await store.extractArchiveItem(id: item.id)
                        if out?.reason == "needsPassword" {
                            archivePasswordPromptItem = item
                        }
                    }
                } label: {
                    Label("解压归档到同级目录", systemImage: "doc.zipper")
                }
            }

            Divider()

            if status.isActive || status == .queued {
                Button {
                    Task { await store.pauseItems(targetIDs) }
                } label: {
                    Label("暂停下载", systemImage: "pause.fill")
                }
            } else if !status.isFinished {
                Button {
                    Task { await store.startItems(targetIDs) }
                } label: {
                    Label("继续下载", systemImage: "play.fill")
                }
            }

            Button {
                Task { await store.redownload(item.id) }
            } label: {
                Label("重新下载", systemImage: "arrow.clockwise")
            }

            Button {
                store.selectedItemIDs = [item.id]
                store.showInspector = true
            } label: {
                Label("查看分段连接与属性", systemImage: "sidebar.trailing")
            }

            Button {
                Task { await store.setPinned(targetIDs, pinned: !item.pinned) }
            } label: {
                Label(item.pinned ? "取消置顶" : "置顶保留", systemImage: item.pinned ? "pin.slash" : "pin")
            }

            Menu("移入调度队列") {
                Button("移出队列（独立任务）") {
                    Task { await store.assignToQueue(ids: targetIDs, queueID: nil) }
                }
                Divider()
                ForEach(store.queues) { q in
                    Button(q.localizedName) {
                        Task { await store.assignToQueue(ids: targetIDs, queueID: q.id) }
                    }
                }
            }

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.finalUrl ?? item.url, forType: .string)
            } label: {
                Label("复制下载链接", systemImage: "doc.on.doc")
            }

            Divider()

            Button(role: .destructive) {
                Task {
                    await store.deleteItems(
                        targetIDs,
                        deleteFiles: false,
                        permanent: !store.settings.general.useTrash
                    )
                }
            } label: {
                Label(store.settings.general.useTrash ? "移入废纸篓" : "移除记录", systemImage: "trash")
            }

            Button(role: .destructive) {
                Task { await store.deleteItems(targetIDs, deleteFiles: true, permanent: true) }
            } label: {
                Label("删除记录及本地文件", systemImage: "trash.fill")
            }
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                    let url: URL?
                    if let d = data as? Data {
                        url = URL(dataRepresentation: d, relativeTo: nil)
                    } else {
                        url = data as? URL
                    }
                    guard let fileURL = url else { return }
                    Task { @MainActor in
                        if fileURL.pathExtension.lowercased() == "torrent" {
                            store.activeTorrentSource = fileURL.path
                        }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { data, _ in
                    let url: URL?
                    if let d = data as? Data {
                        url = URL(dataRepresentation: d, relativeTo: nil)
                    } else {
                        url = data as? URL
                    }
                    guard let target = url?.absoluteString else { return }
                    Task { @MainActor in
                        await store.addURL(target)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { data, _ in
                    let str: String?
                    if let d = data as? Data {
                        str = String(data: d, encoding: .utf8)
                    } else {
                        str = data as? String
                    }
                    guard let text = str?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
                    Task { @MainActor in
                        let lines = text.components(separatedBy: .whitespacesAndNewlines).filter {
                            $0.contains("://") || $0.hasPrefix("magnet:")
                        }
                        if lines.count > 1 {
                            await store.openBatchFromText(text)
                        } else if let single = lines.first {
                            await store.addURL(single)
                        }
                    }
                }
            }
        }
        return accepted
    }
}

/// Per-row isolation bridge so 4 Hz `liveProgress` ticks never invalidate the outer `List` container.
private struct DownloadRowHost: View {
    let store: PrismStore
    let item: DownloadItem
    let compact: Bool
    let onToggleRun: () -> Void
    let onOpen: () -> Void
    let onReveal: () -> Void

    var body: some View {
        DownloadRowView(
            item: item,
            progress: item.status.isActive ? store.liveProgress[item.id] : nil,
            compact: compact,
            onToggleRun: onToggleRun,
            onOpen: onOpen,
            onReveal: onReveal
        )
    }
}

struct DownloadRowView: View {
    let item: DownloadItem
    let progress: ProgressSnapshot?
    let compact: Bool
    let onToggleRun: () -> Void
    let onOpen: () -> Void
    let onReveal: () -> Void
    @Environment(\.prismAccentColor) private var accentColor
    @Environment(\.backgroundProminence) private var backgroundProminence

    private var effectiveStatus: DownloadStatus {
        progress?.status ?? item.status
    }

    private var downloadedBytes: UInt64 {
        progress?.downloaded ?? item.downloaded
    }

    private var totalBytes: UInt64? {
        progress?.size ?? item.size
    }

    private var fraction: Double {
        if let f = progress?.fraction, f > 0 { return min(1.0, max(0.0, f)) }
        if effectiveStatus == .completed { return 1.0 }
        guard let total = totalBytes, total > 0 else { return 0 }
        return min(1.0, Double(downloadedBytes) / Double(total))
    }

    var body: some View {
        let isProminent = backgroundProminence == .increased
        let color = PrismPalette.statusColor(effectiveStatus, accent: accentColor)
        let secondaryForeground: Color = isProminent ? Color.white.opacity(0.86) : .secondary

        HStack(spacing: 12) {
            // File type emblem (isolated child view so macOS List backgroundProminence always propagates cleanly)
            DownloadFileEmblem(
                symbolName: PrismPalette.categoryIcon(categoryId: item.category, kind: item.kind, fileName: item.fileName),
                color: color,
                compact: compact
            )

            // Center title, progress bar, and metrics
            VStack(alignment: .leading, spacing: compact ? 4 : 6) {
                HStack(spacing: 6) {
                    if item.pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption)
                            .foregroundStyle(isProminent ? Color.white : accentColor)
                    }
                    Text(item.displayTitle)
                        .font(.system(size: compact ? 13 : 14, weight: .medium))
                        .foregroundStyle(isProminent ? Color.white : Color.primary)
                        .lineLimit(1)
                    if let quality = item.media?.quality, !quality.isEmpty {
                        Text(quality)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(isProminent ? Color.white : .secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(isProminent ? Color.white.opacity(0.22) : Color.primary.opacity(0.07), in: Capsule())
                    }
                    Spacer(minLength: 8)
                    PrismStatusPill(status: effectiveStatus, detail: progress?.detail)
                }

                if !effectiveStatus.isFinished {
                    ProgressView(value: fraction)
                        .tint(isProminent ? Color.white : color)
                        .controlSize(.small)
                }

                HStack(spacing: 10) {
                    if let total = totalBytes, total > 0 {
                        Text(effectiveStatus.isFinished
                             ? PrismFormat.bytes(total)
                             : "\(PrismFormat.bytes(downloadedBytes)) / \(PrismFormat.bytes(total)) (\(Int((fraction * 100).rounded()))%)")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(secondaryForeground)
                    } else {
                        Text(PrismFormat.bytes(downloadedBytes))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(secondaryForeground)
                    }

                    if let speed = progress?.speed, speed > 0 {
                        Text(PrismFormat.speed(speed))
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundStyle(isProminent ? Color.white : accentColor)
                    }

                    if let eta = progress?.etaSecs, eta > 0 {
                        Text("剩余 \(PrismFormat.eta(eta))")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(secondaryForeground)
                    }

                    if let conns = progress?.connections, conns > 1 {
                        Text("\(conns) 线程")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(secondaryForeground)
                    }

                    if let err = item.error, effectiveStatus == .failed {
                        Text(err)
                            .font(.subheadline)
                            .foregroundStyle(isProminent ? Color.white : PrismPalette.failed)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Text(PrismFormat.relativeTimestamp(item.finishedAt ?? item.addedAt))
                        .font(.subheadline)
                        .foregroundStyle(secondaryForeground)
                }
            }

            // Quick inline action buttons (clear hit targets & inverted white contrast on selection)
            HStack(spacing: 4) {
                Button(action: onToggleRun) {
                    Image(systemName: effectiveStatus.isFinished
                          ? "arrow.up.forward.app"
                          : ((effectiveStatus.isActive || effectiveStatus == .queued) ? "pause.fill" : "play.fill"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isProminent ? Color.white : Color.primary)
                        .frame(width: 30, height: 30)
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.borderless)
                .help(effectiveStatus.isFinished ? "打开文件" : (effectiveStatus.isActive ? "暂停" : "开始"))

                Button(action: onReveal) {
                    Image(systemName: "folder")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isProminent ? Color.white : Color.primary)
                        .frame(width: 30, height: 30)
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.borderless)
                .help("在 Finder 中显示")
            }
        }
        .padding(.vertical, compact ? 4 : 7)
        .contentShape(Rectangle())
    }
}

private struct DownloadFileEmblem: View {
    let symbolName: String
    let color: Color
    let compact: Bool
    @Environment(\.backgroundProminence) private var backgroundProminence

    var body: some View {
        let isProminent = backgroundProminence == .increased
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isProminent ? Color.white.opacity(0.22) : color.opacity(0.13))
                .frame(width: compact ? 34 : 40, height: compact ? 34 : 40)
            Image(systemName: symbolName)
                .font(compact ? .body.weight(.medium) : .title3.weight(.medium))
                .foregroundStyle(isProminent ? Color.white : color)
        }
    }
}
