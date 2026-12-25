import AppKit
import SwiftUI
import UniformTypeIdentifiers
import PrismCoreBridge
import PrismDesign
import PrismWire

struct MediaToolsView: View {
    @Bindable var store: PrismStore
    @Environment(\.prismAccentColor) private var accentColor

    private enum ToolTab: String, CaseIterable {
        case convert = "格式转换"
        case shrink = "体积瘦身"
        case zip = "打包 ZIP"
    }

    @State private var tab: ToolTab = .convert
    @State private var inspectedFiles: [MediaFileInfo] = []
    @State private var shrinkPlans: [ShrinkPlan] = []
    @State private var isInspecting = false
    @State private var targetFormat: MediaTarget = .mp4
    @State private var quality: MediaQuality = .standard
    @State private var targetMB: Double = 20
    @State private var presetLabel: String = "Discord"
    @State private var isDropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Adaptive top header
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    headerTitle
                    Spacer(minLength: 8)
                    modePicker
                        .frame(maxWidth: 320)
                }
                VStack(alignment: .leading, spacing: 10) {
                    headerTitle
                    modePicker
                }
            }

            // Flexible input files / drop target area
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("待处理文件 (\(inspectedFiles.count))")
                        .font(.subheadline.weight(.semibold))
                    if isInspecting {
                        ProgressView().controlSize(.small)
                        Text("正在分析媒体参数…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Button("添加文件…") { pickFiles() }
                        .prismGlassButton()
                        .controlSize(.small)
                    if !inspectedFiles.isEmpty {
                        Button("清空") {
                            inspectedFiles.removeAll()
                            shrinkPlans.removeAll()
                        }
                        .controlSize(.small)
                    }
                }

                if inspectedFiles.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "square.and.arrow.down.on.square")
                            .font(.title)
                            .foregroundStyle(.secondary)
                        Text("将视频、音频或图片拖入此处，或点击「添加文件」")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: 112, maxHeight: store.mediaJobs.isEmpty ? .infinity : 170)
                    .background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    List {
                        ForEach(Array(inspectedFiles.enumerated()), id: \.element.id) { idx, file in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(file.name)
                                        .font(.callout.weight(.medium))
                                        .lineLimit(1)
                                    HStack(spacing: 8) {
                                        Text(PrismFormat.bytes(file.size))
                                        if let w = file.width, let h = file.height {
                                            Text("\(w)×\(h)")
                                        }
                                        if let d = file.duration {
                                            Text(PrismFormat.clock(d))
                                        }
                                        if tab == .shrink, shrinkPlans.indices.contains(idx) {
                                            let plan = shrinkPlans[idx]
                                            Text("预估: \(plan.verdict == "alreadySmall" ? "已小于目标" : (plan.estSize.map { PrismFormat.bytes($0) } ?? plan.verdict))")
                                                .foregroundStyle(accentColor)
                                        }
                                    }
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 4)
                                Button {
                                    inspectedFiles.remove(at: idx)
                                    refreshShrinkPlans()
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.tertiary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .listStyle(.inset)
                    .frame(minHeight: 112, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .overlay {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                handleFileDrop(providers)
            }

            // Responsive parameter & action card
            VStack(alignment: .leading, spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        toolParameterControls
                        Spacer(minLength: 8)
                        executeButton
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        toolParameterControls
                        HStack {
                            Spacer()
                            executeButton
                        }
                    }
                }
            }
            .padding(12)
            .background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            Divider()

            // Active & finished jobs section
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("处理任务队列 (\(store.mediaJobs.count))")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if store.mediaJobs.contains(where: { $0.state == .done || $0.state == .failed || $0.state == .cancelled }) {
                        Button("清理已结束记录") {
                            Task {
                                _ = try? await store.client.invokeRaw(method: "media_clear")
                                await store.refreshMediaJobs()
                            }
                        }
                        .controlSize(.small)
                    }
                }

                if store.mediaJobs.isEmpty {
                    Text("暂无正在运行或历史转码任务。")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 4)
                } else {
                    List(store.mediaJobs) { job in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(job.name)
                                        .font(.callout.weight(.medium))
                                        .lineLimit(1)
                                    Spacer(minLength: 6)
                                    Text(jobStateLabel(job.state))
                                        .font(.caption)
                                        .foregroundStyle(jobStateColor(job.state))
                                }
                                if job.state == .running || job.state == .preparing {
                                    ProgressView(value: job.progress ?? 0.1)
                                        .tint(accentColor)
                                        .controlSize(.small)
                                }
                                HStack {
                                    if let after = job.after {
                                        Text("\(PrismFormat.bytes(job.before)) → \(PrismFormat.bytes(after))")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(PrismPalette.completed)
                                    } else {
                                        Text("原始大小 \(PrismFormat.bytes(job.before))")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    if let detail = job.detail, job.state == .failed {
                                        Text(detail)
                                            .font(.caption2)
                                            .foregroundStyle(PrismPalette.failed)
                                            .lineLimit(1)
                                    }
                                }
                            }

                            if job.state == .done, let out = job.output {
                                Button("定位文件") {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: out)])
                                }
                                .controlSize(.small)
                            } else if job.state == .running || job.state == .queued || job.state == .preparing {
                                Button("取消") {
                                    Task {
                                        try? await store.client.invokeVoid("media_cancel", paramsDict: ["id": job.id])
                                    }
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                    .listStyle(.inset)
                    .frame(minHeight: 110, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .padding(18)
        .frame(minWidth: 540, minHeight: 420, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: tab) { _, newTab in
            if newTab == .shrink { refreshShrinkPlans() }
        }
        .task {
            await store.refreshMediaJobs()
        }
    }

    private var headerTitle: some View {
        Label("媒体工坊 (转码 · 瘦身 · 归档)", systemImage: "wand.and.stars")
            .font(.title3.weight(.semibold))
            .lineLimit(1)
    }

    private var modePicker: some View {
        Picker("", selection: $tab) {
            ForEach(ToolTab.allCases, id: \.self) { t in
                Text(t.rawValue).tag(t)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    @ViewBuilder
    private var toolParameterControls: some View {
        switch tab {
        case .convert:
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    convertFormatPicker
                    convertQualityPicker
                }
                VStack(alignment: .leading, spacing: 8) {
                    convertFormatPicker
                    convertQualityPicker
                }
            }

        case .shrink:
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    shrinkPresetCluster
                    shrinkSliderRow
                }
                VStack(alignment: .leading, spacing: 8) {
                    shrinkPresetCluster
                    shrinkSliderRow
                }
            }

        case .zip:
            Text("将在原文件同级目录打包生成标准无损 ZIP 压缩包")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var convertFormatPicker: some View {
        Picker("目标格式", selection: $targetFormat) {
            ForEach(availableTargets) { t in
                Text(t.upperLabel).tag(t)
            }
        }
        .frame(minWidth: 140, maxWidth: 190)
    }

    private var convertQualityPicker: some View {
        Picker("输出质量", selection: $quality) {
            ForEach(MediaQuality.allCases, id: \.self) { q in
                Text(q.localizedTitle).tag(q)
            }
        }
        .frame(minWidth: 160, maxWidth: 220)
    }

    private var shrinkPresetCluster: some View {
        HStack(spacing: 6) {
            presetButton("Discord", mb: 20)
            presetButton("邮件", mb: 25)
            presetButton("WhatsApp", mb: 16)
        }
    }

    private var shrinkSliderRow: some View {
        HStack(spacing: 8) {
            Text("上限 \(Int(targetMB)) MB")
                .font(.callout.monospacedDigit())
                .fixedSize()
            Slider(value: $targetMB, in: 2...200, step: 1) { editing in
                if !editing {
                    presetLabel = "\(Int(targetMB))MB"
                    refreshShrinkPlans()
                }
            }
            .frame(minWidth: 110, maxWidth: 180)
        }
    }

    private var executeButton: some View {
        Button("开始执行") {
            startMediaJob()
        }
        .prismGlassButton(prominent: true)
        .disabled(inspectedFiles.isEmpty || isInspecting)
    }

    private var availableTargets: [MediaTarget] {
        if let first = inspectedFiles.first, !first.targets.isEmpty {
            return first.targets
        }
        return MediaTarget.allCases
    }

    @ViewBuilder
    private func presetButton(_ title: String, mb: Double) -> some View {
        Button("\(title) · \(Int(mb))M") {
            targetMB = mb
            presetLabel = title
            refreshShrinkPlans()
        }
        .prismGlassButton(prominent: Int(targetMB) == Int(mb))
        .controlSize(.small)
    }

    private func jobStateLabel(_ st: MediaJobState) -> String {
        switch st {
        case .queued: return "排队中"
        case .preparing: return "准备组件中"
        case .running: return "转码处理中"
        case .done: return "已完成"
        case .failed: return "失败"
        case .cancelled: return "已取消"
        }
    }

    private func jobStateColor(_ st: MediaJobState) -> Color {
        switch st {
        case .done: return PrismPalette.completed
        case .failed: return PrismPalette.failed
        case .cancelled: return .secondary
        case .queued, .preparing, .running: return accentColor
        }
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = (tab == .zip)
        if panel.runModal() == .OK {
            inspectPaths(panel.urls.map(\.path))
        }
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        for p in providers where p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                let url: URL?
                if let d = data as? Data {
                    url = URL(dataRepresentation: d, relativeTo: nil)
                } else {
                    url = data as? URL
                }
                guard let path = url?.path else { return }
                Task { @MainActor in
                    inspectPaths([path])
                }
            }
        }
        return true
    }

    private func inspectPaths(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        isInspecting = true
        Task {
            defer { isInspecting = false }
            if let results: [MediaFileInfo] = try? await store.client.invoke("media_inspect", paramsDict: ["paths": paths]) {
                for r in results where !inspectedFiles.contains(where: { $0.path == r.path }) {
                    inspectedFiles.append(r)
                }
                if let firstTarget = inspectedFiles.first?.targets.first,
                   !availableTargets.contains(targetFormat)
                {
                    targetFormat = firstTarget
                }
                refreshShrinkPlans()
            }
        }
    }

    private func refreshShrinkPlans() {
        guard tab == .shrink, !inspectedFiles.isEmpty else { return }
        struct Req: Encodable, Sendable {
            let files: [MediaFileInfo]
            let targetBytes: UInt64
        }
        let targetBytes = UInt64(targetMB * 1_000_000)
        Task {
            if let plans: [ShrinkPlan] = try? await store.client.invokeEncodable(
                "media_plan",
                params: Req(files: inspectedFiles, targetBytes: targetBytes)
            ) {
                self.shrinkPlans = plans
            }
        }
    }

    private func startMediaJob() {
        let paths = inspectedFiles.map(\.path)
        let req: MediaRequest
        switch tab {
        case .convert:
            req = .convert(paths: paths, target: targetFormat, quality: quality)
        case .shrink:
            req = .shrink(paths: paths, targetBytes: UInt64(targetMB * 1_000_000), label: presetLabel)
        case .zip:
            req = .zip(paths: paths)
        }
        Task {
            do {
                let _: [MediaJob] = try await store.client.invokeEncodable("media_start", params: ["request": req])
                await store.refreshMediaJobs()
            } catch {
                store.alertMessage = error.localizedDescription
            }
        }
    }
}
