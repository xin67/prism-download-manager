import AppKit
import SwiftUI
import PrismCoreBridge
import PrismDesign
import PrismWire

// MARK: - 1. New Download Entry Sheet (Single URL / Wildcard Pattern / Multi-line Text / Video)

struct NewDownloadSheet: View {
    @Bindable var store: PrismStore
    @Environment(\.dismiss) private var dismiss

    private enum EntryMode: String, CaseIterable {
        case single = "直链 / 磁力"
        case video = "视频选画质"
        case batchText = "多链接粘贴"
        case pattern = "通配符序列"
    }

    @State private var mode: EntryMode = .single
    @State private var urlInput = ""
    @State private var refererInput = ""
    @State private var usernameInput = ""
    @State private var passwordInput = ""
    @State private var showAuth = false
    @State private var multiText = ""
    @State private var patternInput = "https://example.com/part[01-10].zip"
    @State private var isSubmitting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("新建下载任务", systemImage: "arrow.down.circle.fill")
                    .font(.title3.weight(.semibold))
                Spacer()
                Picker("", selection: $mode) {
                    ForEach(EntryMode.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 340)
            }

            switch mode {
            case .single:
                VStack(alignment: .leading, spacing: 10) {
                    Text("下载链接 (支持 HTTP / HTTPS / FTP / magnet:)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    TextField("https://example.com/archive.zip 或 magnet:?xt=urn:btih:...", text: $urlInput)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { submit() }

                    DisclosureGroup("高级选项 (Referer 与服务器认证)", isExpanded: $showAuth) {
                        VStack(spacing: 8) {
                            TextField("Referer 来源页 (可选)", text: $refererInput)
                                .textFieldStyle(.roundedBorder)
                            HStack {
                                TextField("用户名", text: $usernameInput)
                                    .textFieldStyle(.roundedBorder)
                                SecureField("密码", text: $passwordInput)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                        .padding(.top, 6)
                    }
                    .font(.subheadline)
                }

            case .video:
                VStack(alignment: .leading, spacing: 8) {
                    Text("视频页面链接 (YouTube / Bilibili / Vimeo / HLS / DASH 等)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    TextField("https://...", text: $urlInput)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { submit() }
                    Text("将通过内置 yt-dlp 嗅探分辨率、HDR 编码、多语言音轨、字幕与分集播放列表。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

            case .batchText:
                VStack(alignment: .leading, spacing: 8) {
                    Text("粘贴包含多个下载链接的文本（每行或空格分隔均可自动提取）")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $multiText)
                        .font(.callout.monospaced())
                        .frame(height: 150)
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.12)))
                }

            case .pattern:
                VStack(alignment: .leading, spacing: 8) {
                    Text("通配符批量展开规则（如 [001-100] 或 [a-z]）")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    TextField("https://example.com/file_[001-020].zip", text: $patternInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.body.monospaced())
                }
            }

            HStack {
                Button("粘贴剪贴板") {
                    pasteFromClipboard()
                }
                .prismGlassButton()

                Spacer()

                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Button {
                    submit()
                } label: {
                    if isSubmitting {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("下一步")
                    }
                }
                .prismGlassButton(prominent: true)
                .keyboardShortcut(.defaultAction)
                .disabled(isSubmitting || isCurrentInputEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 480, idealWidth: 560, maxWidth: 760)
        .onAppear {
            autoFillFromClipboardIfURL()
        }
    }

    private var isCurrentInputEmpty: Bool {
        switch mode {
        case .single, .video:
            return urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .batchText:
            return multiText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .pattern:
            return patternInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func autoFillFromClipboardIfURL() {
        guard let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !clip.isEmpty else { return }
        let lines = clip.components(separatedBy: .whitespacesAndNewlines).filter {
            $0.hasPrefix("http://") || $0.hasPrefix("https://") || $0.hasPrefix("ftp://") || $0.hasPrefix("magnet:")
        }
        if lines.count > 1 {
            mode = .batchText
            multiText = clip
        } else if let first = lines.first {
            urlInput = first
        }
    }

    private func pasteFromClipboard() {
        guard let clip = NSPasteboard.general.string(forType: .string) else { return }
        switch mode {
        case .single, .video: urlInput = clip.trimmingCharacters(in: .whitespacesAndNewlines)
        case .batchText: multiText = clip
        case .pattern: patternInput = clip.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private func submit() {
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            dismiss()
            switch mode {
            case .single:
                await store.addURL(
                    urlInput,
                    referer: refererInput.isEmpty ? nil : refererInput,
                    username: usernameInput.isEmpty ? nil : usernameInput,
                    password: passwordInput.isEmpty ? nil : passwordInput
                )
            case .video:
                await store.openVideoPicker(url: urlInput.trimmingCharacters(in: .whitespacesAndNewlines))
            case .batchText:
                await store.openBatchFromText(multiText)
            case .pattern:
                await store.openBatchFromPattern(patternInput)
            }
        }
    }
}

// MARK: - 2. Capture Confirm Sheet (Server Probe + Free Space + Remote ZIP Peek)

struct CaptureConfirmSheet: View {
    @Bindable var store: PrismStore
    let capture: CaptureInfo
    @Environment(\.prismAccentColor) private var accentColor

    @State private var fileName: String = ""
    @State private var saveDir: String = ""
    @State private var selectedCategory: String = "other"
    @State private var descriptionText: String = ""
    @State private var openWhenFinished: Bool = false
    @State private var conflictPolicy: String = "rename"
    @State private var authUsername: String = ""
    @State private var authPassword: String = ""
    @State private var freeBytes: UInt64?

    // Remote ZIP Peek ("What's inside")
    @State private var showZipPeek = false
    @State private var isLoadingZip = false
    @State private var zipFiles: [ZipFile] = []
    @State private var zipError: String?

    private var isZipCandidate: Bool {
        fileName.lowercased().hasSuffix(".zip") || capture.mime?.contains("zip") == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header with live probe indicator
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(accentColor.opacity(0.14))
                        .frame(width: 44, height: 44)
                    Image(systemName: PrismPalette.categoryIcon(categoryId: selectedCategory, kind: capture.kind, fileName: fileName))
                        .font(.title2)
                        .foregroundStyle(accentColor)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("确认下载文件")
                            .font(.headline)
                        if capture.probing {
                            ProgressView().controlSize(.small)
                            Text("正在探测文件信息…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else if let size = capture.size {
                            Text(PrismFormat.bytes(size))
                                .font(.callout.monospacedDigit().weight(.semibold))
                                .foregroundStyle(accentColor)
                        }
                        if let resumable = capture.resumable {
                            Text(resumable ? "支持多线程续传" : "单连接")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(resumable ? PrismPalette.completed : PrismPalette.paused)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(.primary.opacity(0.06), in: Capsule())
                        }
                    }
                    Text(capture.finalUrl ?? capture.url)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }

            if let already = capture.already {
                Label("列表中已存在同地址下载记录（\(already)）", systemImage: "info.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(PrismPalette.paused)
            }

            if let probeErr = capture.probeError {
                Label("探测警告：\(probeErr)", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(PrismPalette.failed)
            }

            if capture.needsAuth {
                HStack {
                    TextField("HTTP 认证用户名", text: $authUsername)
                        .textFieldStyle(.roundedBorder)
                    SecureField("密码", text: $authPassword)
                        .textFieldStyle(.roundedBorder)
                    Button("重新探测") {
                        Task {
                            await store.reprobeCapture(id: capture.id, username: authUsername, password: authPassword)
                        }
                    }
                }
            }

            Form {
                TextField("保存文件名", text: $fileName)

                HStack {
                    Picker("所属分类", selection: $selectedCategory) {
                        ForEach(store.categories) { cat in
                            Text(cat.localizedName).tag(cat.id)
                        }
                    }
                    if capture.exists {
                        Picker("同名处理", selection: $conflictPolicy) {
                            Text("自动重命名保留两者").tag("rename")
                            Text("覆盖已有文件").tag("overwrite")
                        }
                    }
                }

                HStack {
                    TextField("保存位置", text: $saveDir)
                    Button("选择…") {
                        chooseFolder()
                    }
                }

                if let free = freeBytes {
                    Text("目标磁盘可用空间：\(PrismFormat.bytes(free))")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Toggle("下载完成后立即打开文件", isOn: $openWhenFinished)
            }
            .formStyle(.grouped)
            .frame(maxHeight: 240)

            // Remote ZIP contents preview without downloading whole archive!
            if isZipCandidate {
                DisclosureGroup("远程预览 ZIP 压缩包内容（无需下载整包即可单文件提取）", isExpanded: $showZipPeek) {
                    zipPeekContent
                }
                .font(.callout.weight(.medium))
                .onChange(of: showZipPeek) { _, expanded in
                    if expanded && zipFiles.isEmpty && !isLoadingZip {
                        loadZipContents()
                    }
                }
            }

            HStack(spacing: 10) {
                Button("取消") {
                    Task { await store.cancelCapture(capture.id) }
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("稍后下载") {
                    confirm(mode: .later)
                }
                .prismGlassButton()

                Menu("加入队列") {
                    ForEach(store.queues) { q in
                        Button(q.localizedName) {
                            confirm(mode: .queue(q.id))
                        }
                    }
                }
                .frame(width: 110)

                Button("立即下载") {
                    confirm(mode: .now)
                }
                .prismGlassButton(prominent: true)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 520, idealWidth: 600, maxWidth: 820)
        .onAppear {
            syncFromCapture(capture)
        }
        .onChange(of: capture) { _, updated in
            if fileName.isEmpty || fileName == "download" {
                fileName = updated.fileName
            }
            selectedCategory = updated.category
            if saveDir.isEmpty { saveDir = updated.saveDir }
        }
    }

    @ViewBuilder
    private var zipPeekContent: some View {
        if isLoadingZip {
            HStack {
                ProgressView().controlSize(.small)
                Text("正在通过 Range 请求读取远程 ZIP 中央目录…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)
        } else if let err = zipError {
            Text("无法预览该 ZIP：\(err)")
                .font(.caption)
                .foregroundStyle(PrismPalette.failed)
        } else {
            List(zipFiles) { zf in
                HStack {
                    Image(systemName: zf.encrypted ? "lock.doc" : "doc")
                        .foregroundStyle(.secondary)
                    Text(zf.path)
                        .font(.callout)
                        .lineLimit(1)
                    Spacer()
                    Text(PrismFormat.bytes(zf.size))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if zf.extractable {
                        Button("单独提取") {
                            Task {
                                if let saved = try? await store.extractSingleZipFile(
                                    captureID: capture.id,
                                    index: zf.index,
                                    destinationDir: saveDir
                                ) {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: saved)])
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }
            .frame(height: 140)
        }
    }

    private func syncFromCapture(_ c: CaptureInfo) {
        fileName = c.fileName
        saveDir = c.saveDir
        selectedCategory = c.category
        descriptionText = c.description
        openWhenFinished = store.settings.downloads.openWhenFinished
        refreshFreeSpace()
    }

    private func refreshFreeSpace() {
        let dir = saveDir
        guard !dir.isEmpty else { return }
        Task {
            freeBytes = try? await store.client.invoke("free_space", paramsDict: ["path": dir])
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            saveDir = url.path
            refreshFreeSpace()
        }
    }

    private func loadZipContents() {
        isLoadingZip = true
        zipError = nil
        Task {
            defer { isLoadingZip = false }
            do {
                zipFiles = try await store.fetchZipContents(captureID: capture.id)
            } catch {
                zipError = error.localizedDescription
            }
        }
    }

    private func confirm(mode: StartMode) {
        let decision = CaptureDecision(
            id: capture.id,
            fileName: fileName.trimmingCharacters(in: .whitespacesAndNewlines),
            saveDir: saveDir.trimmingCharacters(in: .whitespacesAndNewlines),
            category: selectedCategory,
            description: descriptionText,
            mode: mode,
            username: authUsername.isEmpty ? nil : authUsername,
            password: authPassword.isEmpty ? nil : authPassword,
            rememberDir: true,
            conflict: conflictPolicy,
            openWhenFinished: openWhenFinished
        )
        Task {
            await store.confirmCapture(decision)
        }
    }
}
