import AppKit
import SwiftUI
import PrismCoreBridge
import PrismDesign
import PrismWire

// MARK: - 3. Video & Playlist Quality Picker Sheet (yt-dlp + Segmented Acceleration)

struct VideoPickerSheet: View {
    @Bindable var store: PrismStore
    let videoCapture: VideoCapture
    @Environment(\.prismAccentColor) private var accentColor

    @State private var isProbing = true
    @State private var probeError: String?
    @State private var probeResult: VideoProbe?
    @State private var mediaKindTab: String = "video" // "video" | "audio"
    @State private var selectedChoiceID: String?
    @State private var selectedEntryURLs: Set<String> = []
    @State private var lastToggledEntryURL: String?
    @State private var saveDir: String = ""
    @State private var embedSubtitles = true
    @State private var embedThumbnail = true
    @State private var embedChapters = true
    @State private var enableClipSection = false
    @State private var clipStartSecs: Double = 0
    @State private var clipEndSecs: Double = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("视频与流媒体画质选择", systemImage: "film.stack.fill")
                    .font(.title3.weight(.semibold))
                Spacer()
                if !isProbing {
                    Picker("", selection: $mediaKindTab) {
                        Text("视频画质").tag("video")
                        Text("仅提取音频").tag("audio")
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                }
            }

            if isProbing {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在通过 yt-dlp 解析流媒体清晰度与音轨信息…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text(videoCapture.pageUrl)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: 240)
            } else if let err = probeError {
                VStack(alignment: .leading, spacing: 12) {
                    Label("视频页面解析失败", systemImage: "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(PrismPalette.failed)
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)

                    if !videoCapture.streams.isEmpty {
                        Divider()
                        Text("已嗅探到的直连媒体流（可直接下载）：")
                            .font(.subheadline.weight(.medium))
                        List(videoCapture.streams) { stream in
                            HStack {
                                Text(stream.label ?? stream.url)
                                    .lineLimit(1)
                                Spacer()
                                Button("直接下载") {
                                    Task {
                                        let _: DownloadItem? = try? await store.client.invokeEncodable(
                                            "add_stream",
                                            params: StreamReq(stream: stream, pageUrl: videoCapture.pageUrl, title: videoCapture.title)
                                        )
                                        await store.cancelVideo(videoCapture.id)
                                    }
                                }
                            }
                        }
                        .frame(height: 120)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 220)
            } else if let probe = probeResult {
                probeContentView(probe)
            }

            HStack {
                Button("取消") {
                    Task { await store.cancelVideo(videoCapture.id) }
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                if probeResult != nil {
                    Button("稍后下载") {
                        submitVideo(mode: .later)
                    }
                    .prismGlassButton()

                    Button("立即高速下载") {
                        submitVideo(mode: .now)
                    }
                    .prismGlassButton(prominent: true)
                    .keyboardShortcut(.defaultAction)
                    .disabled(activeChoice == nil)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 540, idealWidth: 640, maxWidth: 880, minHeight: 380, idealHeight: 500)
        .task {
            saveDir = store.settings.downloads.defaultDir
            embedSubtitles = store.settings.video.embedSubtitles
            embedThumbnail = store.settings.video.embedThumbnail
            embedChapters = store.settings.video.embedChapters
            await runProbe()
        }
    }

    private struct StreamReq: Encodable, Sendable {
        let stream: SniffedStream
        let pageUrl: String?
        let title: String?
    }

    private var currentChoices: [VideoChoice] {
        guard case .video(let info) = probeResult else {
            return defaultPlaylistChoices
        }
        return info.choices.filter { $0.kind == mediaKindTab }
    }

    private var defaultPlaylistChoices: [VideoChoice] {
        [
            VideoChoice(
                id: "best-1080",
                kind: "video",
                audioLang: nil,
                label: "1080p 高清视频",
                subLabel: "MP4 · 自动优选编码",
                height: 1080,
                width: 1920,
                fps: nil,
                hdr: false,
                dynamicRange: nil,
                vcodec: nil,
                acodec: nil,
                estSize: nil,
                videoFormatId: nil,
                audioFormatId: nil,
                formatId: nil,
                container: "mp4",
                audioFormat: nil,
                audioBitrateKbps: nil,
                accelerable: true
            ),
            VideoChoice(
                id: "best-audio",
                kind: "audio",
                audioLang: nil,
                label: "高音质音轨 (M4A)",
                subLabel: "仅音频",
                height: nil,
                width: nil,
                fps: nil,
                hdr: false,
                dynamicRange: nil,
                vcodec: nil,
                acodec: nil,
                estSize: nil,
                videoFormatId: nil,
                audioFormatId: nil,
                formatId: nil,
                container: "mp4",
                audioFormat: "m4a",
                audioBitrateKbps: 192,
                accelerable: true
            )
        ].filter { $0.kind == mediaKindTab }
    }

    private var activeChoice: VideoChoice? {
        let list = currentChoices
        if let id = selectedChoiceID, let hit = list.first(where: { $0.id == id }) {
            return hit
        }
        return list.first
    }

    @ViewBuilder
    private func probeContentView(_ probe: VideoProbe) -> some View {
        switch probe {
        case .video(let info):
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(info.title)
                            .font(.headline)
                            .lineLimit(2)
                        HStack(spacing: 8) {
                            if let up = info.uploader ?? info.channel {
                                Text(up).font(.caption).foregroundStyle(.secondary)
                            }
                            if let dur = info.duration {
                                Text(PrismFormat.clock(dur))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            if info.hasDrm {
                                Text("受 DRM 保护")
                                    .font(.caption2)
                                    .foregroundStyle(PrismPalette.failed)
                            }
                        }
                    }
                    Spacer()
                }

                List(currentChoices, selection: $selectedChoiceID) { choice in
                    VideoChoiceRow(choice: choice, accentColor: accentColor)
                        .tag(choice.id)
                }
                .frame(minHeight: 160, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                HStack(spacing: 16) {
                    Toggle("内嵌字幕", isOn: $embedSubtitles)
                    Toggle("内嵌封面", isOn: $embedThumbnail)
                    Toggle("章节标记", isOn: $embedChapters)
                    if let dur = info.duration, dur > 10 {
                        Toggle("片段截取", isOn: $enableClipSection)
                    }
                }
                .font(.callout)

                if enableClipSection {
                    HStack {
                        Text("截取区间 (秒)：")
                            .font(.callout)
                        TextField("起始", value: $clipStartSecs, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 80)
                        Text("→")
                        TextField("结束", value: $clipEndSecs, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 80)
                    }
                }
            }

        case .playlist(let pl):
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(pl.title ?? "播放列表")
                        .font(.headline)
                    Spacer()
                    Text("已选 \(selectedEntryURLs.count) / \(pl.entries.count) 集 · 按住 Shift 可区间多选")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button("全选") {
                        selectedEntryURLs = Set(pl.entries.map(\.url))
                        lastToggledEntryURL = nil
                    }
                    Button("清空") {
                        selectedEntryURLs.removeAll()
                        lastToggledEntryURL = nil
                    }
                }

                List(pl.entries) { entry in
                    Toggle(isOn: Binding(
                        get: { selectedEntryURLs.contains(entry.url) },
                        set: { on in
                            togglePlaylistEntry(entry.url, checked: on, in: pl.entries)
                        }
                    )) {
                        HStack {
                            Text(entry.title ?? entry.url)
                                .font(.callout)
                                .lineLimit(1)
                            Spacer()
                            if let d = entry.duration {
                                Text(PrismFormat.clock(d))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                }
                .frame(minHeight: 180, maxHeight: .infinity)
            }
        }
    }

    private func togglePlaylistEntry(_ url: String, checked: Bool, in entries: [PlaylistEntry]) {
        let shiftHeld = NSEvent.modifierFlags.contains(.shift)
        if shiftHeld,
           let anchor = lastToggledEntryURL,
           let fromIdx = entries.firstIndex(where: { $0.url == anchor }),
           let toIdx = entries.firstIndex(where: { $0.url == url })
        {
            let range = min(fromIdx, toIdx)...max(fromIdx, toIdx)
            for idx in range {
                if checked {
                    selectedEntryURLs.insert(entries[idx].url)
                } else {
                    selectedEntryURLs.remove(entries[idx].url)
                }
            }
        } else {
            if checked {
                selectedEntryURLs.insert(url)
            } else {
                selectedEntryURLs.remove(url)
            }
        }
        lastToggledEntryURL = url
    }

    private func runProbe() async {
        isProbing = true
        probeError = nil
        do {
            let res = try await store.probeVideo(url: videoCapture.pageUrl)
            self.probeResult = res
            switch res {
            case .video(let info):
                selectedChoiceID = info.choices.first(where: { $0.kind == mediaKindTab })?.id
                if let dur = info.duration { clipEndSecs = min(dur, 60) }
            case .playlist(let pl):
                selectedEntryURLs = Set(pl.entries.map(\.url))
                selectedChoiceID = defaultPlaylistChoices.first?.id
            }
        } catch {
            self.probeError = error.localizedDescription
        }
        isProbing = false
    }

    private func submitVideo(mode: StartMode) {
        guard let choice = activeChoice, let probe = probeResult else { return }
        let opts = VideoOutputOptions(
            container: choice.container,
            audioFormat: choice.audioFormat,
            embedSubtitles: embedSubtitles,
            embedThumbnail: embedThumbnail,
            embedMetadata: true,
            embedChapters: embedChapters
        )

        let entries: [VideoDecisionEntry]
        var title: String?
        var thumb: String?
        var duration: Double?

        switch probe {
        case .video(let info):
            title = info.title
            thumb = info.thumbnail
            duration = info.duration
            entries = [VideoDecisionEntry(url: info.webpageUrl ?? videoCapture.pageUrl, title: info.title, index: nil)]
        case .playlist(let pl):
            title = pl.title
            entries = pl.entries.enumerated().compactMap { idx, e in
                guard selectedEntryURLs.contains(e.url) else { return nil }
                return VideoDecisionEntry(url: e.url, title: e.title, index: UInt32(idx + 1))
            }
        }

        let section = (enableClipSection && clipEndSecs > clipStartSecs)
            ? VideoSection(start: clipStartSecs, end: clipEndSecs)
            : nil

        let decision = VideoDecision(
            captureId: videoCapture.id,
            pageUrl: videoCapture.pageUrl,
            choice: choice,
            options: opts,
            saveDir: saveDir.isEmpty ? nil : saveDir,
            title: title,
            thumbnail: thumb,
            duration: duration,
            entries: entries,
            mode: mode,
            section: section
        )
        Task {
            await store.confirmVideo(decision)
        }
    }
}

// MARK: - 4. Torrent / Magnet File Selection Sheet

struct TorrentPickerSheet: View {
    @Bindable var store: PrismStore
    let source: String

    @State private var isLoading = true
    @State private var errorText: String?
    @State private var resolvedSource: TorrentSource?
    @State private var meta: TorrentMeta?
    @State private var selectedIndices: Set<Int> = []
    @State private var saveDir: String = ""

    private var selectedBytes: UInt64 {
        guard let files = meta?.files else { return 0 }
        return files.filter { selectedIndices.contains($0.index) }.reduce(0) { $0 + $1.size }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("BitTorrent 种子与磁力解析", systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.title3.weight(.semibold))
                Spacer()
                if let m = meta {
                    Text("已选 \(PrismFormat.bytes(selectedBytes)) / 共 \(PrismFormat.bytes(m.totalSize))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(source.lowercased().hasPrefix("magnet:")
                         ? "正在通过 DHT / Tracker 获取磁力链接元数据…"
                         : "正在读取种子文件目录结构…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 220)
            } else if let err = errorText {
                Label("种子解析失败：\(err)", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(PrismPalette.failed)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else if let m = meta {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(m.name).font(.headline)
                            Text("InfoHash: \(m.infoHash)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("全选") { selectedIndices = Set(m.files.map(\.index)) }
                        Button("反选") {
                            let all = Set(m.files.map(\.index))
                            selectedIndices = all.subtracting(selectedIndices)
                        }
                    }

                    List(m.files) { f in
                        Toggle(isOn: Binding(
                            get: { selectedIndices.contains(f.index) },
                            set: { on in
                                if on { selectedIndices.insert(f.index) }
                                else { selectedIndices.remove(f.index) }
                            }
                        )) {
                            HStack {
                                Text(f.path)
                                    .font(.callout)
                                    .lineLimit(1)
                                Spacer()
                                Text(PrismFormat.bytes(f.size))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                    .frame(minHeight: 180, maxHeight: .infinity)

                    HStack {
                        TextField("保存目录", text: $saveDir)
                            .textFieldStyle(.roundedBorder)
                        Button("浏览…") {
                            let panel = NSOpenPanel()
                            panel.canChooseDirectories = true
                            panel.canChooseFiles = false
                            if panel.runModal() == .OK, let url = panel.url {
                                saveDir = url.path
                            }
                        }
                    }
                }
            }

            HStack {
                Button("取消") {
                    store.activeTorrentSource = nil
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                if let m = meta, let src = resolvedSource {
                    Button("开始 BT 下载") {
                        let only: [Int]? = (selectedIndices.count == m.files.count)
                            ? nil
                            : Array(selectedIndices).sorted()
                        Task {
                            await store.addTorrent(
                                source: src,
                                name: m.name,
                                size: selectedBytes,
                                onlyFiles: only,
                                saveDir: saveDir.isEmpty ? nil : saveDir,
                                mode: .now
                            )
                        }
                    }
                    .prismGlassButton(prominent: true)
                    .keyboardShortcut(.defaultAction)
                    .disabled(selectedIndices.isEmpty)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 520, idealWidth: 620, maxWidth: 860, minHeight: 380, idealHeight: 500)
        .task {
            saveDir = store.settings.downloads.defaultDir
            do {
                let (src, m) = try await store.readAndInspectTorrent(source: source)
                resolvedSource = src
                meta = m
                selectedIndices = Set(m.files.map(\.index))
            } catch {
                errorText = error.localizedDescription
            }
            isLoading = false
        }
    }
}

// MARK: - 5. Batch Download Selection Sheet

struct BatchDownloadSheet: View {
    @Bindable var store: PrismStore
    let batch: BatchInfo

    @State private var selectedURLs: Set<String> = []
    @State private var filterExt: String = ""
    @State private var saveDir: String = ""

    private var visibleEntries: [BatchEntry] {
        let f = filterExt.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !f.isEmpty else { return batch.entries }
        return batch.entries.filter {
            $0.fileName.lowercased().contains(f) || $0.url.lowercased().contains(f)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(batch.title.isEmpty ? "批量下载选择" : batch.title, systemImage: "square.stack.3d.down.right.fill")
                    .font(.title3.weight(.semibold))
                Spacer()
                Text("已选 \(selectedURLs.count) / \(batch.entries.count) 项")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            HStack {
                TextField("按文件名或后缀筛选 (如 .pdf / .zip)", text: $filterExt)
                    .textFieldStyle(.roundedBorder)
                Button("全选可见") {
                    for e in visibleEntries { selectedURLs.insert(e.url) }
                }
                Button("清空") {
                    selectedURLs.removeAll()
                }
            }

            List(visibleEntries) { entry in
                Toggle(isOn: Binding(
                    get: { selectedURLs.contains(entry.url) },
                    set: { on in
                        if on { selectedURLs.insert(entry.url) }
                        else { selectedURLs.remove(entry.url) }
                    }
                )) {
                    HStack {
                        Text(entry.fileName.isEmpty ? entry.url : entry.fileName)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                        Spacer()
                        if let s = entry.size {
                            Text(PrismFormat.bytes(s))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .toggleStyle(.checkbox)
            }
            .frame(minHeight: 200, maxHeight: .infinity)

            HStack {
                TextField("保存目录", text: $saveDir)
                    .textFieldStyle(.roundedBorder)
                Button("浏览…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    if panel.runModal() == .OK, let url = panel.url {
                        saveDir = url.path
                    }
                }
            }

            HStack {
                Button("取消") {
                    Task { await store.cancelBatch(batch.id) }
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("加入主队列") {
                    submit(mode: .queue("main"))
                }
                .prismGlassButton()
                .disabled(selectedURLs.isEmpty)

                Button("立即批量下载 (\(selectedURLs.count))") {
                    submit(mode: .now)
                }
                .prismGlassButton(prominent: true)
                .keyboardShortcut(.defaultAction)
                .disabled(selectedURLs.isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 520, idealWidth: 620, maxWidth: 860, minHeight: 380, idealHeight: 500)
        .onAppear {
            selectedURLs = Set(batch.entries.map(\.url))
            saveDir = store.settings.downloads.defaultDir
        }
    }

    private func submit(mode: StartMode) {
        let urls = batch.entries.map(\.url).filter { selectedURLs.contains($0) }
        let decision = BatchDecision(
            id: batch.id,
            urls: urls,
            saveDir: saveDir.isEmpty ? nil : saveDir,
            mode: mode
        )
        Task {
            await store.confirmBatch(decision)
        }
    }
}

private struct VideoChoiceRow: View {
    let choice: VideoChoice
    let accentColor: Color
    @Environment(\.backgroundProminence) private var backgroundProminence

    var body: some View {
        let isProminent = backgroundProminence == .increased
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(choice.label)
                        .font(.body.weight(.medium))
                        .foregroundStyle(isProminent ? Color.white : Color.primary)
                    if choice.hdr {
                        Text("HDR")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(isProminent ? Color.white : Color.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(isProminent ? Color.white.opacity(0.22) : Color.orange.opacity(0.18), in: Capsule())
                    }
                    if choice.accelerable {
                        Text("多段加速")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(isProminent ? Color.white : accentColor)
                    }
                }
                Text(choice.subLabel)
                    .font(.subheadline)
                    .foregroundStyle(isProminent ? Color.white.opacity(0.85) : .secondary)
            }
            Spacer()
            if let est = choice.estSize {
                Text("~\(PrismFormat.bytes(est))")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(isProminent ? Color.white.opacity(0.9) : .secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
