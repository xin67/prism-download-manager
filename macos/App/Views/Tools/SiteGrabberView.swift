import AppKit
import SwiftUI
import PrismCoreBridge
import PrismDesign
import PrismWire

struct SiteGrabberView: View {
    @Bindable var store: PrismStore
    @Environment(\.prismAccentColor) private var accentColor

    @State private var selectedProjectID: String?
    @State private var projectName = "新建站点抓取"
    @State private var startURL = ""
    @State private var depth: Double = 2
    @State private var scope: GrabberScope = .sameHost
    @State private var extensionsInput = "pdf, zip, mp4, dmg"
    @State private var includeEmbedded = true
    @State private var filterQuery = ""
    @State private var selectedFileURLs: Set<String> = []
    @State private var keepStructure = true
    @State private var saveDir = ""

    private var currentFiles: [FoundFile] {
        guard let pid = selectedProjectID else { return [] }
        let raw = store.grabberLiveFiles[pid] ?? []
        let q = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return raw }
        return raw.filter {
            $0.fileName.lowercased().contains(q) || $0.url.lowercased().contains(q)
        }
    }

    private var isCurrentRunning: Bool {
        guard let pid = selectedProjectID else { return false }
        return store.grabberVisitStatus[pid]?.running ?? false
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedProjectID) {
                Section("爬虫项目") {
                    ForEach(store.grabberProjects) { proj in
                        let running = store.grabberVisitStatus[proj.id]?.running == true
                        GrabberProjectSidebarRow(
                            name: proj.name,
                            url: proj.config.startUrl,
                            running: running,
                            accentColor: accentColor
                        )
                        .tag(proj.id)
                        .contextMenu {
                            Button("删除此项目", role: .destructive) {
                                deleteProject(proj.id)
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollIndicators(.hidden, axes: .vertical)
            .navigationSplitViewColumnWidth(min: 170, ideal: 205, max: 260)
            .toolbar {
                ToolbarItem {
                    Button {
                        selectedProjectID = nil
                        projectName = "站点抓取 \(store.grabberProjects.count + 1)"
                        startURL = ""
                    } label: {
                        Label("新建项目", systemImage: "plus")
                    }
                    .help("新建站点爬虫项目")
                }
            }
        } detail: {
            VStack(alignment: .leading, spacing: 12) {
                // Pinned adaptive crawler configuration card
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        TextField("起始网址 https://example.com/resources/", text: $startURL)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit {
                                if !startURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isCurrentRunning {
                                    startCrawl()
                                }
                            }

                        if isCurrentRunning, let pid = selectedProjectID {
                            Button("停止爬取") {
                                Task {
                                    try? await store.client.invokeVoid("stop_grabber", paramsDict: ["projectId": pid])
                                }
                            }
                            .prismGlassButton()
                        } else {
                            Button("开始爬取") {
                                startCrawl()
                            }
                            .prismGlassButton(prominent: true)
                            .disabled(startURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            projectNameField.frame(width: 140)
                            scopePicker.frame(maxWidth: 185)
                            depthStepper
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                projectNameField
                                scopePicker
                            }
                            depthStepper
                        }
                    }

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            extensionsField
                            embeddedToggle
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            extensionsField
                            embeddedToggle
                        }
                    }
                }
                .padding(12)
                .background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                // Adaptive status & selection bar
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        crawlStatusLabel
                        Spacer(minLength: 6)
                        filterControls
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        crawlStatusLabel
                        filterControls
                    }
                }

                // Flexible discovered files area (prevents empty state from pushing header down)
                Group {
                    if currentFiles.isEmpty {
                        ContentUnavailableView(
                            "尚无抓取结果",
                            systemImage: "globe.americas",
                            description: Text("输入目标网页 URL 并设定深度与扩展名，站点爬虫将按广度优先自动嗅探全部静态资源。")
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List(currentFiles) { file in
                            Toggle(isOn: Binding(
                                get: { selectedFileURLs.contains(file.url) },
                                set: { on in
                                    if on { selectedFileURLs.insert(file.url) }
                                    else { selectedFileURLs.remove(file.url) }
                                }
                            )) {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(file.fileName.isEmpty ? file.url : file.fileName)
                                            .font(.body.weight(.medium))
                                            .lineLimit(1)
                                        Text(file.url)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    if let s = file.size {
                                        Text(PrismFormat.bytes(s))
                                            .font(.subheadline.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                        .listStyle(.inset)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Adaptive footer action bar
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        saveDirControls
                        keepStructureToggle
                        Spacer(minLength: 6)
                        importButton
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        saveDirControls
                        HStack {
                            keepStructureToggle
                            Spacer()
                            importButton
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 580, minHeight: 420)
        .onAppear {
            saveDir = store.settings.downloads.defaultDir
            if selectedProjectID == nil, let first = store.grabberProjects.first {
                selectedProjectID = first.id
                loadProjectIntoForm(first)
            }
        }
        .onChange(of: selectedProjectID) { _, newID in
            if let newID, let proj = store.grabberProjects.first(where: { $0.id == newID }) {
                loadProjectIntoForm(proj)
            }
        }
    }

    private var projectNameField: some View {
        TextField("项目名称", text: $projectName)
            .textFieldStyle(.roundedBorder)
    }

    private var scopePicker: some View {
        Picker("范围", selection: $scope) {
            ForEach(GrabberScope.allCases, id: \.self) { s in
                Text(s.localizedTitle).tag(s)
            }
        }
    }

    private var depthStepper: some View {
        Stepper("深度：\(Int(depth)) 层", value: $depth, in: 1...5)
            .font(.callout.monospacedDigit())
            .fixedSize()
    }

    private var extensionsField: some View {
        TextField("后缀过滤 (如 pdf, zip, mp4；留空抓取全部非网页)", text: $extensionsInput)
            .textFieldStyle(.roundedBorder)
    }

    private var embeddedToggle: some View {
        Toggle("含音视频/图片标签", isOn: $includeEmbedded)
            .font(.callout)
            .fixedSize()
    }

    private var crawlStatusLabel: some View {
        HStack(spacing: 6) {
            if let pid = selectedProjectID, let st = store.grabberVisitStatus[pid] {
                if st.running {
                    ProgressView().controlSize(.small)
                }
                Text("已扫 \(st.pages) 页 · 待扫 \(st.queued) 页 · 发现 \(currentFiles.count) 个文件")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("发现 \(currentFiles.count) 个可下载资源")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var filterControls: some View {
        HStack(spacing: 8) {
            TextField("搜索结果…", text: $filterQuery)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 120, maxWidth: 190)
            Button("全选") {
                selectedFileURLs = Set(currentFiles.map(\.url))
            }
            Button("清空") {
                selectedFileURLs.removeAll()
            }
        }
    }

    private var saveDirControls: some View {
        HStack(spacing: 6) {
            TextField("保存目录", text: $saveDir)
                .textFieldStyle(.roundedBorder)
            Button("选择目录…") {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                if panel.runModal() == .OK, let url = panel.url {
                    saveDir = url.path
                }
            }
        }
    }

    private var keepStructureToggle: some View {
        Toggle("保留子目录结构", isOn: $keepStructure)
            .font(.callout)
            .fixedSize()
    }

    private var importButton: some View {
        Button("导入下载 (\(selectedFileURLs.count))") {
            enqueueSelected()
        }
        .prismGlassButton(prominent: true)
        .disabled(selectedFileURLs.isEmpty || selectedProjectID == nil)
    }

    private func loadProjectIntoForm(_ proj: GrabberProject) {
        store.ensureGrabberFilesHydrated(for: proj)
        projectName = proj.name
        startURL = proj.config.startUrl
        depth = Double(max(1, proj.config.depth))
        scope = proj.config.scope
        extensionsInput = proj.config.extensions.joined(separator: ", ")
        includeEmbedded = proj.config.includeEmbedded
        selectedFileURLs = Set((store.grabberLiveFiles[proj.id] ?? []).map(\.url))
    }

    private func startCrawl() {
        let exts = extensionsInput
            .split(whereSeparator: { $0 == "," || $0 == " " || $0 == ";" })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased() }
            .filter { !$0.isEmpty }

        let cfg = GrabberConfig(
            startUrl: startURL.trimmingCharacters(in: .whitespacesAndNewlines),
            depth: UInt32(depth),
            scope: scope,
            extensions: exts,
            includeEmbedded: includeEmbedded,
            maxPages: store.settings.grabber.maxPages,
            concurrency: store.settings.grabber.concurrentRequests
        )

        struct Req: Encodable, Sendable {
            let projectId: String?
            let name: String
            let config: GrabberConfig
        }

        Task {
            do {
                let proj: GrabberProject = try await store.client.invokeEncodable(
                    "start_grabber",
                    params: Req(projectId: selectedProjectID, name: projectName, config: cfg)
                )
                selectedProjectID = proj.id
                await store.refreshGrabberProjects()
            } catch {
                store.alertMessage = error.localizedDescription
            }
        }
    }

    private func deleteProject(_ id: String) {
        Task {
            try? await store.client.invokeVoid("delete_grabber_project", paramsDict: ["projectId": id])
            if selectedProjectID == id {
                selectedProjectID = nil
            }
            await store.refreshGrabberProjects()
        }
    }

    private func enqueueSelected() {
        guard let pid = selectedProjectID else { return }
        let urls = Array(selectedFileURLs)
        Task {
            do {
                var dict: [String: Any] = [
                    "projectId": pid,
                    "urls": urls,
                    "keepStructure": keepStructure
                ]
                if !saveDir.isEmpty { dict["saveDir"] = saveDir }
                let count: Int = try await store.client.invoke("download_grabbed", paramsDict: dict)
                store.alertMessage = "已将 \(count) 个站点文件加入下载队列。"
            } catch {
                store.alertMessage = error.localizedDescription
            }
        }
    }
}

private struct GrabberProjectSidebarRow: View {
    let name: String
    let url: String
    let running: Bool
    let accentColor: Color
    @Environment(\.backgroundProminence) private var backgroundProminence

    var body: some View {
        let isProminent = backgroundProminence == .increased
        HStack(spacing: 8) {
            Image(systemName: running ? "antenna.radiowaves.left.and.right" : "globe.americas")
                .foregroundStyle(isProminent ? Color.white : (running ? accentColor : .secondary))
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.body)
                    .foregroundStyle(isProminent ? Color.white : Color.primary)
                    .lineLimit(1)
                Text(url)
                    .font(.caption)
                    .foregroundStyle(isProminent ? Color.white.opacity(0.84) : .secondary)
                    .lineLimit(1)
            }
        }
    }
}
