import SwiftUI
import PrismCoreBridge
import PrismDesign
import PrismWire

struct DownloadInspectorView: View {
    @Bindable var store: PrismStore
    @Environment(\.prismAccentColor) private var accentColor
    @State private var details: ItemDetails?
    @State private var editedConnections: Double = 8
    @State private var editedLimitKB: String = "0"
    @State private var editedURL: String = ""
    @State private var editedChecksum: String = ""
    @State private var torrentFiles: TorrentFilesResponse?
    @State private var selectedTorrentIndices: Set<Int> = []

    var body: some View {
        Group {
            if let item = store.primarySelectedItem {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        headerSection(item: item)
                        Divider()
                        segmentAndSpeedSection(item: item)
                        if item.kind == .torrent {
                            Divider()
                            torrentFilesSection(item: item)
                        }
                        Divider()
                        propertiesSection(item: item)
                    }
                    .padding(16)
                }
                .prismScrollEdgeEffect(.soft, for: .vertical)
                .task(id: "\(item.id)-\(item.status.rawValue)") {
                    syncFields(from: item)
                    await pollDetailsLoop(item: item)
                }
            } else {
                ContentUnavailableView(
                    "未选择任务",
                    systemImage: "gauge.with.dots.needle.50percent",
                    description: Text("在列表中选中任意下载项，即可实时检视最多 32 线程动态分段进度、速度曲线与校验配置。")
                )
            }
        }
        .inspectorColumnWidth(min: 280, ideal: 330, max: 440)
    }

    @ViewBuilder
    private func headerSection(item: DownloadItem) -> some View {
        let snap = store.liveProgress[item.id]
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Image(systemName: PrismPalette.categoryIcon(categoryId: item.category, kind: item.kind, fileName: item.fileName))
                    .font(.title2)
                    .foregroundStyle(PrismPalette.statusColor(snap?.status ?? item.status, accent: accentColor))
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.displayTitle)
                        .font(.headline)
                        .textSelection(.enabled)
                    Text(item.saveDir)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            HStack {
                PrismStatusPill(status: snap?.status ?? item.status, detail: snap?.detail)
                if let resumable = item.resumable {
                    Text(resumable ? "支持断点续传 (206)" : "单流不可续传")
                        .font(.caption2)
                        .foregroundStyle(resumable ? PrismPalette.completed : PrismPalette.paused)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.primary.opacity(0.06), in: Capsule())
                }
            }
        }
    }

    @ViewBuilder
    private func segmentAndSpeedSection(item: DownloadItem) -> some View {
        let segments = details?.segments ?? []
        let history = details?.speedHistory ?? []
        let totalSize = details?.progress?.size ?? item.size ?? 0

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(item.kind == .torrent ? "区块完成度映射" : "动态多线程分段映射")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if !segments.isEmpty {
                    Text("\(segments.count) 个分段块")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            SegmentBarCanvas(
                segments: segments,
                torrentMap: details?.torrent?.pieces?.map,
                totalSize: totalSize,
                isCompleted: (store.liveProgress[item.id]?.status ?? item.status) == .completed,
                accentColor: accentColor
            )
            .frame(height: 22)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            HStack {
                Text("实时传输速率曲线")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                let peak = history.max() ?? 0
                if peak > 0 {
                    Text("峰值 \(PrismFormat.speed(peak))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            SpeedSparklineCanvas(samples: history, accentColor: accentColor)
                .frame(height: 84)
                .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    @ViewBuilder
    private func torrentFilesSection(item: DownloadItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("种子内部文件与节点")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let peers = details?.torrent?.peers {
                    Text("\(peers.count) 个活跃节点")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if let tf = torrentFiles {
                ForEach(tf.meta.files.prefix(25)) { file in
                    Toggle(isOn: Binding(
                        get: { selectedTorrentIndices.contains(file.index) },
                        set: { on in
                            if on { selectedTorrentIndices.insert(file.index) }
                            else { selectedTorrentIndices.remove(file.index) }
                            let indices = Array(selectedTorrentIndices).sorted()
                            Task {
                                try? await store.client.invokeVoid(
                                    "set_torrent_files",
                                    paramsDict: ["id": item.id, "files": indices]
                                )
                            }
                        }
                    )) {
                        HStack {
                            Text(file.path)
                                .font(.caption)
                                .lineLimit(1)
                            Spacer()
                            Text(PrismFormat.bytes(file.size))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            }
        }
    }

    @ViewBuilder
    private func propertiesSection(item: DownloadItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("任务连接与校验参数")
                .font(.subheadline.weight(.semibold))

            if item.kind == .http || item.kind == .ftp {
                HStack {
                    Text("并发连接数：\(Int(editedConnections))")
                        .font(.caption.monospacedDigit())
                    Slider(value: $editedConnections, in: 1...32, step: 1) { editing in
                        if !editing {
                            Task {
                                await store.updateItem(
                                    id: item.id,
                                    patch: ItemPatch(connections: UInt8(editedConnections))
                                )
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("单任务限速 (KB/s，0 为不限)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    TextField("0", text: $editedLimitKB)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospacedDigit())
                    Button("应用") {
                        let kb = UInt64(editedLimitKB.trimmingCharacters(in: .whitespaces)) ?? 0
                        Task {
                            await store.updateItem(id: item.id, patch: ItemPatch(speedLimit: kb * 1024))
                        }
                    }
                    .controlSize(.small)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("下载源地址 (刷新过期直链)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    TextField("https://...", text: $editedURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    Button("更新") {
                        let trimmed = editedURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty, trimmed != item.url else { return }
                        Task {
                            await store.updateItem(id: item.id, patch: ItemPatch(url: trimmed))
                        }
                    }
                    .controlSize(.small)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("哈希校验 (如 sha256:hex 或 md5:hex)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    TextField("sha256:...", text: $editedChecksum)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospaced())
                    Button("保存") {
                        let val = editedChecksum.trimmingCharacters(in: .whitespacesAndNewlines)
                        Task {
                            await store.updateItem(
                                id: item.id,
                                patch: ItemPatch(checksum: val.isEmpty ? nil : val)
                            )
                        }
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private func syncFields(from item: DownloadItem) {
        editedConnections = Double(max(1, item.connections))
        editedLimitKB = "\(item.speedLimit / 1024)"
        editedURL = item.url
        editedChecksum = item.checksum ?? ""
        torrentFiles = nil
    }

    /// Fetches details immediately on selection/status change, and ONLY loops at 500ms while active
    /// (zero idle RPC polling for completed, paused, or failed tasks).
    private func pollDetailsLoop(item: DownloadItem) async {
        let itemID = item.id
        if item.kind == .torrent {
            if let tf: TorrentFilesResponse = try? await store.client.invoke("torrent_files", paramsDict: ["id": itemID]) {
                self.torrentFiles = tf
                self.selectedTorrentIndices = Set(tf.selected)
            }
        }
        if let fetched = await store.fetchItemDetails(id: itemID), self.details != fetched {
            self.details = fetched
        }
        while !Task.isCancelled {
            let active = item.status.isActive || (store.liveProgress[itemID]?.status.isActive ?? false)
            guard active else { break }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { break }
            if let fetched = await store.fetchItemDetails(id: itemID), self.details != fetched {
                self.details = fetched
            }
        }
    }
}

private struct SegmentBarCanvas: View {
    let segments: [SegmentInfo]
    let torrentMap: [Double]?
    let totalSize: UInt64
    let isCompleted: Bool
    let accentColor: Color

    var body: some View {
        Canvas { ctx, size in
            let fullRect = CGRect(origin: .zero, size: size)
            ctx.fill(Path(fullRect), with: .color(.primary.opacity(0.08)))

            if isCompleted {
                ctx.fill(Path(fullRect), with: .color(PrismPalette.completed))
                return
            }

            if let map = torrentMap, !map.isEmpty {
                let cellW = size.width / CGFloat(map.count)
                for (i, share) in map.enumerated() where share > 0 {
                    let r = CGRect(x: CGFloat(i) * cellW, y: 0, width: max(1, cellW - 0.5), height: size.height)
                    ctx.fill(Path(r), with: .color(accentColor.opacity(0.25 + 0.75 * share)))
                }
                return
            }

            guard totalSize > 0, !segments.isEmpty else { return }
            let total = Double(totalSize)
            for seg in segments {
                let x0 = CGFloat(Double(seg.start) / total) * size.width
                let xPos = CGFloat(Double(min(seg.pos, totalSize)) / total) * size.width
                if xPos > x0 {
                    let doneRect = CGRect(x: x0, y: 0, width: max(1.5, xPos - x0), height: size.height)
                    ctx.fill(
                        Path(doneRect),
                        with: .color(seg.speed > 0 ? accentColor : PrismPalette.completed.opacity(0.8))
                    )
                }
            }
        }
    }
}

private struct SpeedSparklineCanvas: View {
    let samples: [UInt64]
    let accentColor: Color

    var body: some View {
        Canvas { ctx, size in
            let valid = samples.suffix(120)
            guard valid.count >= 2, let maxSpeed = valid.max(), maxSpeed > 0 else { return }
            let stepX = size.width / CGFloat(max(1, valid.count - 1))
            let maxD = Double(maxSpeed) * 1.12

            var strokePath = Path()
            for (idx, val) in valid.enumerated() {
                let x = CGFloat(idx) * stepX
                let y = size.height - CGFloat(Double(val) / maxD) * (size.height - 10) - 4
                if idx == 0 {
                    strokePath.move(to: CGPoint(x: x, y: y))
                } else {
                    strokePath.addLine(to: CGPoint(x: x, y: y))
                }
            }

            var areaPath = strokePath
            areaPath.addLine(to: CGPoint(x: size.width, y: size.height))
            areaPath.addLine(to: CGPoint(x: 0, y: size.height))
            areaPath.closeSubpath()

            ctx.fill(
                areaPath,
                with: .linearGradient(
                    Gradient(colors: [accentColor.opacity(0.32), accentColor.opacity(0.02)]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            ctx.stroke(strokePath, with: .color(accentColor), lineWidth: 1.8)
        }
    }
}
