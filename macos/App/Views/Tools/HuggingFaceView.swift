import AppKit
import SwiftUI
import PrismCoreBridge
import PrismDesign
import PrismWire

struct HuggingFaceView: View {
    @Bindable var store: PrismStore
    @Environment(\.prismAccentColor) private var accentColor

    @State private var queryInput = ""
    @State private var searchHits: [HfHit] = []
    @State private var activeRepo: HfRepo?
    @State private var onDiskFiles: Set<String> = []
    @State private var selectedFilePaths: Set<String> = []
    @State private var selectedVariantLabel: String?
    @State private var targetFolder = ""
    @State private var useMirror = false
    @State private var isLoading = false
    @State private var statusError: String?

    private var selectedTotalSize: UInt64 {
        guard let repo = activeRepo else { return 0 }
        return repo.files
            .filter { selectedFilePaths.contains($0.path) }
            .reduce(0) { $0 + $1.size }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Pinned top header (adapts cleanly on narrow windows)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    headerTitle
                    Spacer(minLength: 8)
                    mirrorToggle
                }
                VStack(alignment: .leading, spacing: 8) {
                    headerTitle
                    mirrorToggle
                }
            }

            // Pinned search bar
            HStack(spacing: 8) {
                TextField("输入仓库 ID (如 Qwen/Qwen3-8B-GGUF) 或搜索关键词…", text: $queryInput)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { performQuery() }

                Button("检索 / 解析") {
                    performQuery()
                }
                .prismGlassButton(prominent: true)
                .disabled(queryInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
            }

            // Flexible main content region (occupies remaining height so header stays top-anchored!)
            Group {
                if isLoading {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在查询 Hugging Face Hub 仓库文件树与 SHA-256 校验摘要…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let err = statusError {
                    VStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.largeTitle)
                            .foregroundStyle(PrismPalette.failed)
                        Text("查询失败")
                            .font(.headline)
                        Text(err)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .textSelection(.enabled)
                            .frame(maxWidth: 460)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let repo = activeRepo {
                    repoDetailSection(repo)
                } else if !searchHits.isEmpty {
                    List(searchHits) { hit in
                        Button {
                            loadRepo(hit.id)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: hit.gguf ? "memorychip" : "cube.box")
                                    .font(.title3)
                                    .foregroundStyle(accentColor)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(hit.id)
                                            .font(.body.weight(.medium))
                                            .lineLimit(1)
                                        if hit.gguf {
                                            Text("GGUF")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(accentColor)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(accentColor.opacity(0.14), in: Capsule())
                                        }
                                        if hit.gated {
                                            Image(systemName: "lock.fill")
                                                .font(.caption)
                                                .foregroundStyle(PrismPalette.paused)
                                        }
                                    }
                                    if let tag = hit.pipelineTag {
                                        Text(tag)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 8)
                                if let dl = hit.downloads {
                                    Label("\(dl)", systemImage: "arrow.down.circle")
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.inset)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView(
                        "搜索或粘贴 Hugging Face 仓库",
                        systemImage: "cpu",
                        description: Text("自动识别 GGUF 量化分卷与 Safetensors 权重组，多连接满速拉取并在下载完成后自动校验 SHA-256。")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(18)
        .frame(minWidth: 520, minHeight: 400, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task {
            useMirror = store.settings.huggingFace.endpoint.contains("hf-mirror")
            if let pending = store.pendingHuggingFaceRepo, !pending.isEmpty {
                queryInput = pending
                store.pendingHuggingFaceRepo = nil
                performQuery()
            }
        }
    }

    private var headerTitle: some View {
        Label("Hugging Face 模型与数据集下载", systemImage: "cpu")
            .font(.title3.weight(.semibold))
            .lineLimit(1)
    }

    private var mirrorToggle: some View {
        Toggle("使用 hf-mirror.com 镜像", isOn: $useMirror)
            .toggleStyle(.switch)
            .font(.callout)
            .onChange(of: useMirror) { _, mirrorOn in
                let ep = mirrorOn ? "https://hf-mirror.com" : ""
                Task {
                    await store.patchSettings(["huggingFace": ["endpoint": ep]])
                }
            }
    }

    @ViewBuilder
    private func repoDetailSection(_ repo: HfRepo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    repoIdentityCluster(repo)
                    Spacer(minLength: 8)
                    selectionSummaryText
                }
                VStack(alignment: .leading, spacing: 6) {
                    repoIdentityCluster(repo)
                    selectionSummaryText
                }
            }

            if !repo.suggestion.variants.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Text("智能量化规格：")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        ForEach(repo.suggestion.variants) { v in
                            Button("\(v.label) (\(PrismFormat.bytes(v.size)))") {
                                selectedVariantLabel = v.label
                                selectedFilePaths = Set(v.files + repo.suggestion.extras)
                            }
                            .prismGlassButton(prominent: selectedVariantLabel == v.label)
                        }
                    }
                }
            }

            List(repo.files) { file in
                Toggle(isOn: Binding(
                    get: { selectedFilePaths.contains(file.path) },
                    set: { on in
                        if on { selectedFilePaths.insert(file.path) }
                        else { selectedFilePaths.remove(file.path) }
                    }
                )) {
                    HStack(spacing: 8) {
                        Text(file.path)
                            .font(.callout.monospaced())
                            .lineLimit(1)
                        if onDiskFiles.contains(file.path) {
                            Text("本地已存在")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(PrismPalette.completed)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(PrismPalette.completed.opacity(0.12), in: Capsule())
                        }
                        Spacer(minLength: 4)
                        if file.sha256 != nil {
                            Text("SHA256")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(PrismFormat.bytes(file.size))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
                .toggleStyle(.checkbox)
            }
            .listStyle(.inset)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    folderPickerRow
                    repoActionButtons(repo)
                }
                VStack(alignment: .leading, spacing: 8) {
                    folderPickerRow
                    HStack {
                        Spacer()
                        repoActionButtons(repo)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func repoIdentityCluster(_ repo: HfRepo) -> some View {
        HStack(spacing: 8) {
            if !searchHits.isEmpty {
                Button {
                    activeRepo = nil
                } label: {
                    Label("返回", systemImage: "chevron.left")
                }
            }
            Text(repo.id)
                .font(.headline)
                .lineLimit(1)
            if let tag = repo.pipelineTag {
                Text(tag)
                    .font(.subheadline)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(.primary.opacity(0.06), in: Capsule())
                    .lineLimit(1)
            }
        }
    }

    private var selectionSummaryText: some View {
        Text("已选 \(selectedFilePaths.count) 个文件 · \(PrismFormat.bytes(selectedTotalSize))")
            .font(.callout.monospacedDigit().weight(.medium))
            .foregroundStyle(accentColor)
    }

    private var folderPickerRow: some View {
        HStack(spacing: 8) {
            TextField("模型落地目录", text: $targetFolder)
                .textFieldStyle(.roundedBorder)
            Button("选择目录…") {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                if panel.runModal() == .OK, let url = panel.url {
                    targetFolder = url.path
                }
            }
        }
    }

    @ViewBuilder
    private func repoActionButtons(_ repo: HfRepo) -> some View {
        HStack(spacing: 8) {
            Button("全选") { selectedFilePaths = Set(repo.files.map(\.path)) }

            Button("加入队列下载") {
                enqueueModel(repo)
            }
            .prismGlassButton(prominent: true)
            .disabled(selectedFilePaths.isEmpty)
        }
    }

    private func performQuery() {
        let q = queryInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        if q.contains("/") || q.contains("://") {
            loadRepo(q)
        } else {
            isLoading = true
            statusError = nil
            activeRepo = nil
            Task {
                defer { isLoading = false }
                do {
                    searchHits = try await store.client.invoke("hf_search", paramsDict: ["query": q])
                } catch {
                    statusError = error.localizedDescription
                }
            }
        }
    }

    private func loadRepo(_ input: String) {
        isLoading = true
        statusError = nil
        Task {
            defer { isLoading = false }
            do {
                let repo: HfRepo = try await store.client.invoke("hf_repo", paramsDict: ["input": input])
                self.activeRepo = repo
                self.targetFolder = repo.folder
                self.selectedVariantLabel = repo.suggestion.variant
                self.selectedFilePaths = Set(repo.suggestion.files.isEmpty ? repo.files.map(\.path) : repo.suggestion.files)

                struct PresentReq: Encodable, Sendable {
                    let kind: HfKind
                    let id: String
                    let sha: String
                    let folder: String
                    let files: [HfFile]
                }
                if let pres: HfPresent = try? await store.client.invokeEncodable(
                    "hf_present",
                    params: ["args": PresentReq(kind: repo.kind, id: repo.id, sha: repo.sha, folder: repo.folder, files: repo.files)]
                ) {
                    self.onDiskFiles = Set(pres.onDisk)
                }
            } catch {
                statusError = error.localizedDescription
            }
        }
    }

    private func enqueueModel(_ repo: HfRepo) {
        let chosen = repo.files.filter { selectedFilePaths.contains($0.path) }
        let req = HfAddRequest(
            kind: repo.kind,
            id: repo.id,
            sha: repo.sha,
            files: chosen,
            folder: targetFolder.isEmpty ? repo.folder : targetFolder,
            mode: nil
        )
        Task {
            do {
                let count: Int = try await store.client.invokeEncodable("hf_add", params: ["args": req])
                store.alertMessage = "已将 \(repo.id) 的 \(count) 个模型分卷加入 Hugging Face 队列。"
                store.onShowMainWindow?()
            } catch {
                statusError = error.localizedDescription
            }
        }
    }
}
