import AppKit
import SwiftUI
import UniformTypeIdentifiers
import PrismCoreBridge
import PrismDesign
import PrismWire

struct PrismSettingsView: View {
    @Bindable var store: PrismStore

    @State private var integrationStatus: IntegrationStatus?
    @State private var toolStatus: ToolStatus?
    @State private var stats: Statistics?
    @State private var isRepairingIntegration = false
    @State private var isUpdatingTools = false
    @State private var listTransferNotice: String?

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("通用", systemImage: "gearshape") }

            appearanceTab
                .tabItem { Label("液态玻璃外观", systemImage: "sparkles.rectangle.stack") }

            downloadsTab
                .tabItem { Label("下载与解压", systemImage: "arrow.down.doc") }

            networkTab
                .tabItem { Label("连接与代理", systemImage: "network") }

            integrationTab
                .tabItem { Label("浏览器与 MCP", systemImage: "puzzlepiece.extension") }

            videoTab
                .tabItem { Label("视频组件", systemImage: "film.stack") }

            statisticsTab
                .tabItem { Label("流量统计", systemImage: "chart.bar.xaxis") }
        }
        .frame(minWidth: 580, idealWidth: 660, maxWidth: .infinity, minHeight: 420, idealHeight: 500, maxHeight: .infinity)
    }

    // MARK: - 1. General Tab

    private var generalTab: some View {
        Form {
            Section("窗口与驻留行为") {
                Toggle("点击左上角红色关闭按钮时隐藏至菜单栏（保持后台下载）", isOn: Binding(
                    get: { store.settings.general.closeToTray },
                    set: { v in Task { await store.patchSettings(["general": ["closeToTray": v]]) } }
                ))

                Toggle("主窗口关闭隐藏时一并隐藏 Dock 图标", isOn: Binding(
                    get: { store.settings.general.hideDockIcon },
                    set: { v in Task { await store.patchSettings(["general": ["hideDockIcon": v]]) } }
                ))

                Toggle("启动时最小化至菜单栏静默运行", isOn: Binding(
                    get: { store.settings.general.startMinimized },
                    set: { v in Task { await store.patchSettings(["general": ["startMinimized": v]]) } }
                ))
            }

            Section("剪贴板与通知音效") {
                Toggle("自动监听剪贴板中的下载链接", isOn: Binding(
                    get: { store.settings.clipboard.monitor },
                    set: { v in Task { await store.patchSettings(["clipboard": ["monitor": v]]) } }
                ))

                Toggle("下载完成或失败时发送 macOS 系统通知", isOn: Binding(
                    get: { store.settings.general.notifications },
                    set: { v in Task { await store.patchSettings(["general": ["notifications": v]]) } }
                ))

                Toggle("播放完成与队列提示音效", isOn: Binding(
                    get: { store.settings.sounds.enabled },
                    set: { v in Task { await store.patchSettings(["sounds": ["enabled": v]]) } }
                ))

                Toggle("删除任务时优先移入内部废纸篓", isOn: Binding(
                    get: { store.settings.general.useTrash },
                    set: { v in Task { await store.patchSettings(["general": ["useTrash": v]]) } }
                ))
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 2. Appearance Tab (macOS 26 Liquid Glass & Lightweight)

    private var normalizedAccentID: String {
        let raw = store.settings.appearance.accent.lowercased()
        switch raw {
        case "", "system": return "system"
        case "prism", "blue": return "blue"
        case "purple", "indigo": return "indigo"
        case "cyan", "teal": return "teal"
        case "emerald", "green": return "green"
        case "amber", "orange": return "orange"
        case "rose", "pink": return "pink"
        case "custom": return "custom"
        default: return "blue"
        }
    }

    private var appearanceTab: some View {
        Form {
            Section("外观模式与全局主题色") {
                Picker("色彩外观", selection: Binding(
                    get: { store.settings.appearance.theme },
                    set: { v in Task { await store.patchSettings(["appearance": ["theme": v]]) } }
                )) {
                    Text("跟随 macOS 系统").tag("system")
                    Text("浅色外观").tag("light")
                    Text("深色外观").tag("dark")
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("主题强调色")
                        Spacer()
                        Text(activeAccentTitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 12) {
                        ForEach(PrismPalette.accentPresets) { preset in
                            let isSelected = normalizedAccentID == preset.id
                            Button {
                                Task {
                                    await store.patchSettings(["appearance": ["accent": preset.id]])
                                }
                            } label: {
                                ZStack {
                                    if preset.id == "system" {
                                        Circle()
                                            .fill(
                                                AngularGradient(
                                                    colors: [.blue, .indigo, .pink, .orange, .green, .teal, .blue],
                                                    center: .center
                                                )
                                            )
                                            .frame(width: 22, height: 22)
                                    } else {
                                        Circle()
                                            .fill(preset.swatch)
                                            .frame(width: 22, height: 22)
                                    }

                                    if isSelected {
                                        Circle()
                                            .strokeBorder(.primary.opacity(0.65), lineWidth: 2)
                                            .frame(width: 28, height: 28)
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(width: 30, height: 30)
                                .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help(preset.title)
                            .accessibilityLabel(preset.title)
                        }

                        Divider()
                            .frame(height: 20)

                        ColorPicker(
                            "自定义",
                            selection: Binding(
                                get: { PrismPalette.resolvedAccent(for: store.settings.appearance) },
                                set: { newColor in
                                    if let hex = PrismPalette.hexString(from: newColor) {
                                        Task {
                                            await store.patchSettings([
                                                "appearance": [
                                                    "accent": "custom",
                                                    "customAccent": hex
                                                ]
                                            ])
                                        }
                                    }
                                }
                            ),
                            supportsOpacity: false
                        )
                        .labelsHidden()
                        .help("选取自定义全局强调色")
                    }
                }
                .padding(.vertical, 4)

                Picker("列表行密度", selection: Binding(
                    get: { store.settings.appearance.density },
                    set: { v in Task { await store.patchSettings(["appearance": ["density": v]]) } }
                )) {
                    Text("标准舒适").tag("comfortable")
                    Text("高密紧凑").tag("compact")
                }
            }

            Section("macOS 26 液态玻璃与性能") {
                Toggle("在侧栏展示智能文件分类", isOn: Binding(
                    get: { store.settings.appearance.showCategories },
                    set: { v in Task { await store.patchSettings(["appearance": ["showCategories": v]]) } }
                ))

                Toggle("极简轻量渲染模式（关闭动态液态玻璃采样，采用纯色低开销表面）", isOn: Binding(
                    get: { store.settings.appearance.lightweight },
                    set: { v in Task { await store.patchSettings(["appearance": ["lightweight": v]]) } }
                ))
            }
        }
        .formStyle(.grouped)
    }

    private var activeAccentTitle: String {
        if normalizedAccentID == "custom" {
            let hex = store.settings.appearance.customAccent
            return hex.isEmpty ? "自定义颜色" : "自定义 (\(hex.uppercased()))"
        }
        return PrismPalette.accentPresets.first(where: { $0.id == normalizedAccentID })?.title ?? "跟随系统"
    }

    // MARK: - 3. Downloads & Archives Tab

    private var downloadsTab: some View {
        Form {
            Section("存储目录与多段加速引擎") {
                HStack {
                    TextField("默认保存目录", text: Binding(
                        get: { store.settings.downloads.defaultDir },
                        set: { _ in }
                    ))
                    .disabled(true)
                    Button("更改…") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        if panel.runModal() == .OK, let url = panel.url {
                            Task { await store.patchSettings(["downloads": ["defaultDir": url.path]]) }
                        }
                    }
                }

                Toggle("按文件分类自动创建子文件夹（Video / Music / Compressed…）", isOn: Binding(
                    get: { store.settings.downloads.useCategoryFolders },
                    set: { v in Task { await store.patchSettings(["downloads": ["useCategoryFolders": v]]) } }
                ))

                Stepper(
                    "单任务默认并发连接数：\(store.settings.downloads.defaultConnections) 线程",
                    value: Binding(
                        get: { Int(store.settings.downloads.defaultConnections) },
                        set: { v in Task { await store.patchSettings(["downloads": ["defaultConnections": v]]) } }
                    ),
                    in: 1...32
                )

                Stepper(
                    "全局最大同时下载任务数：\(store.settings.downloads.maxSimultaneous)",
                    value: Binding(
                        get: { Int(store.settings.downloads.maxSimultaneous) },
                        set: { v in Task { await store.patchSettings(["downloads": ["maxSimultaneous": v]]) } }
                    ),
                    in: 1...20
                )

                Toggle("启动 Prism 时自动恢复上次退出时正在运行的下载", isOn: Binding(
                    get: { store.settings.downloads.continueOnStart },
                    set: { v in Task { await store.patchSettings(["downloads": ["continueOnStart": v]]) } }
                ))
            }

            Section("归档自动解压") {
                Toggle("压缩包（ZIP / 7z / RAR / TAR）下载完成后自动解压至同名文件夹", isOn: Binding(
                    get: { store.settings.archives.autoExtract },
                    set: { v in Task { await store.patchSettings(["archives": ["autoExtract": v]]) } }
                ))
                Toggle("自动解压成功后删除源压缩包", isOn: Binding(
                    get: { store.settings.archives.deleteAfter },
                    set: { v in Task { await store.patchSettings(["archives": ["deleteAfter": v]]) } }
                ))
            }

            Section("下载列表导入与导出") {
                HStack(spacing: 10) {
                    Button("导入列表或 .txt 链接文件…") {
                        let panel = NSOpenPanel()
                        panel.title = "导入下载列表或纯文本链接文件"
                        panel.allowedContentTypes = [.json, .plainText]
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK, let url = panel.url {
                            Task { listTransferNotice = await store.importDownloadList(from: url.path) }
                        }
                    }

                    Button("导出下载列表 (.json)…") {
                        let panel = NSSavePanel()
                        panel.title = "导出下载列表"
                        panel.allowedContentTypes = [.json]
                        panel.nameFieldStringValue = "prism-downloads.json"
                        if panel.runModal() == .OK, let url = panel.url {
                            Task { listTransferNotice = await store.exportDownloadList(to: url.path) }
                        }
                    }
                }
                if let notice = listTransferNotice {
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(notice.hasPrefix("导入失败") || notice.hasPrefix("导出失败") ? PrismPalette.failed : PrismPalette.completed)
                }
                Text("支持 Prism 导出的 JSON 列表，或每行一条链接的纯文本 .txt 文件（自动打开批量勾选面板）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 4. Network & Proxy Tab

    private var networkTab: some View {
        Form {
            Section("HTTP 与连接调优") {
                Picker("HTTP 协议策略", selection: Binding(
                    get: { store.settings.connection.httpVersion },
                    set: { v in Task { await store.patchSettings(["connection": ["httpVersion": v]]) } }
                )) {
                    Text("HTTP/1.1 独立多连接（大文件吞吐最优）").tag("http1")
                    Text("自动协商 HTTP/2").tag("auto")
                }

                Stepper(
                    "单服务器最大并发连接：\(store.settings.connection.maxConnectionsPerHost)",
                    value: Binding(
                        get: { Int(store.settings.connection.maxConnectionsPerHost) },
                        set: { v in Task { await store.patchSettings(["connection": ["maxConnectionsPerHost": v]]) } }
                    ),
                    in: 1...32
                )
            }

            Section("代理服务器") {
                Picker("代理模式", selection: Binding(
                    get: { store.settings.proxy.mode },
                    set: { v in Task { await store.patchSettings(["proxy": ["mode": v]]) } }
                )) {
                    Text("跟随 macOS 系统代理").tag("system")
                    Text("直连（不使用代理）").tag("none")
                    Text("自定义 HTTP 代理").tag("http")
                    Text("自定义 SOCKS5 代理").tag("socks5")
                }

                if store.settings.proxy.mode == "http" || store.settings.proxy.mode == "socks5" {
                    TextField("代理地址 (如 127.0.0.1:7890)", text: Binding(
                        get: { store.settings.proxy.address },
                        set: { v in Task { await store.patchSettings(["proxy": ["address": v]]) } }
                    ))
                    Toggle("BitTorrent 节点连接一并走 SOCKS5 代理", isOn: Binding(
                        get: { store.settings.proxy.torrents },
                        set: { v in Task { await store.patchSettings(["proxy": ["torrents": v]]) } }
                    ))
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 5. Browser Extension & MCP Tab

    private var integrationTab: some View {
        Form {
            Section("AI 智能体 (Antigravity MCP) 与命令行控制") {
                Toggle("允许 MCP 服务与本地脚本通过 prism-native-host 控制 Prism", isOn: Binding(
                    get: { store.settings.automation.enabled },
                    set: { v in Task { await store.patchSettings(["automation": ["enabled": v]]) } }
                ))
                Text("开启后，Antigravity 内置的 prism MCP（add_download / list_downloads / show_prism 等）可直接驱动本原生 SwiftUI 外壳。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("浏览器 Native Messaging 注册状态") {
                HStack {
                    if let st = integrationStatus {
                        Label(
                            st.hostExists == true ? "Native Host 就绪" : "未找到 prism-native-host",
                            systemImage: st.hostExists == true ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(st.hostExists == true ? PrismPalette.completed : PrismPalette.paused)
                    } else {
                        Text("正在检测浏览器清单…").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        repairIntegration()
                    } label: {
                        if isRepairingIntegration {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("一键注册 / 修复全部浏览器")
                        }
                    }
                    .prismGlassButton(prominent: true)
                    .controlSize(.small)
                }

                if let browsers = integrationStatus?.browsers {
                    ForEach(browsers.filter(\.installed)) { b in
                        HStack {
                            Text(b.name ?? b.browser.capitalized)
                            Spacer()
                            Text(b.registered && b.pointsToThisHost ? "已注册连接" : "待修复")
                                .font(.caption)
                                .foregroundStyle(b.registered && b.pointsToThisHost ? PrismPalette.completed : PrismPalette.paused)
                        }
                    }
                }

                HStack {
                    Button("在 Finder 显示 Chromium 扩展目录") {
                        revealExtension(firefox: false)
                    }
                    .controlSize(.small)
                    Button("在 Finder 显示 Firefox 扩展目录") {
                        revealExtension(firefox: true)
                    }
                    .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
        .task {
            integrationStatus = try? await store.client.invoke("integration_status")
        }
    }

    // MARK: - 6. Video Tools Tab

    private var videoTab: some View {
        Form {
            Section("流媒体工具链（优先复用本机 Homebrew / PATH 组件，启动不自动下载）") {
                toolRow(name: "yt-dlp 解析器", info: toolStatus?.ytDlp)
                toolRow(name: "FFmpeg 混流与转码", info: toolStatus?.ffmpeg)
                toolRow(name: "FFprobe 媒体探测", info: toolStatus?.ffprobe)
                toolRow(name: "Deno JS 运行时", info: toolStatus?.deno)

                HStack(spacing: 10) {
                    Button("重新检测本机组件") {
                        Task {
                            toolStatus = try? await store.client.invoke("tool_status")
                        }
                    }
                    .controlSize(.small)

                    Spacer()

                    Button {
                        refreshVideoTools(update: true)
                    } label: {
                        if isUpdatingTools {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("手动下载 / 更新托管组件")
                        }
                    }
                    .prismGlassButton(prominent: true)
                    .controlSize(.small)
                }
            }

            Section("默认画质与封装偏好") {
                Picker("默认首选分辨率", selection: Binding(
                    get: { Int(store.settings.video.preferredHeight) },
                    set: { v in Task { await store.patchSettings(["video": ["preferredHeight": v]]) } }
                )) {
                    Text("4K (2160p)").tag(2160)
                    Text("2K (1440p)").tag(1440)
                    Text("1080p 高清").tag(1080)
                    Text("720p").tag(720)
                }

                Toggle("使用 Prism 多连接引擎加速 HTTP 视频流", isOn: Binding(
                    get: { store.settings.video.accelerate },
                    set: { v in Task { await store.patchSettings(["video": ["accelerate": v]]) } }
                ))

                Toggle("完成后自动无损转封装为 MP4 容器", isOn: Binding(
                    get: { store.settings.video.remuxToMp4 },
                    set: { v in Task { await store.patchSettings(["video": ["remuxToMp4": v]]) } }
                ))
            }
        }
        .formStyle(.grouped)
        .task {
            toolStatus = try? await store.client.invoke("tool_status")
        }
    }

    // MARK: - 7. Statistics Tab

    private var statisticsTab: some View {
        Form {
            if let s = stats {
                Section("累计传输概览") {
                    LabeledContent("已完成文件总数", value: "\(s.total.files) 个")
                    LabeledContent("累计下载数据量", value: PrismFormat.bytes(s.total.bytes))
                }

                if !s.hosts.isEmpty {
                    Section("热门来源站点 Top 8") {
                        ForEach(s.hosts.prefix(8)) { h in
                            LabeledContent(h.key, value: "\(h.files) 个 · \(PrismFormat.bytes(h.bytes))")
                        }
                    }
                }

                Section {
                    Button("清空历史流量统计", role: .destructive) {
                        Task {
                            try? await store.client.invokeVoid("clear_statistics")
                            stats = try? await store.client.invoke("statistics")
                        }
                    }
                }
            } else {
                ProgressView("正在加载统计数据…")
            }
        }
        .formStyle(.grouped)
        .task {
            stats = try? await store.client.invoke("statistics")
        }
    }

    @ViewBuilder
    private func toolRow(name: String, info: ToolInfo?) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                if let path = info?.path, !path.isEmpty {
                    Text(path)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer()
            if let info {
                let sourceLabel: String = {
                    switch info.source {
                    case "system": return "本机组件"
                    case "managed": return "Prism 托管"
                    case "custom": return "自定义路径"
                    default: return "未安装"
                    }
                }()
                Text(info.version.map { "\($0) · \(sourceLabel)" } ?? sourceLabel)
                    .font(.caption.monospaced())
                    .foregroundStyle(info.source == "missing" ? PrismPalette.paused : PrismPalette.completed)
            } else {
                Text("检测中…").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func repairIntegration() {
        isRepairingIntegration = true
        Task {
            defer { isRepairingIntegration = false }
            do {
                integrationStatus = try await store.client.invoke("repair_integration")
            } catch {
                store.alertMessage = error.localizedDescription
            }
        }
    }

    private func revealExtension(firefox: Bool) {
        Task {
            if let folder: String = try? await store.client.invoke("extension_folder", paramsDict: ["firefox": firefox]) {
                NSWorkspace.shared.open(URL(fileURLWithPath: folder))
            } else {
                store.alertMessage = "未找到内置解包扩展目录，请通过打包脚本构建完整 Prism.app。"
            }
        }
    }

    private func refreshVideoTools(update: Bool) {
        isUpdatingTools = true
        Task {
            defer { isUpdatingTools = false }
            _ = try? await store.client.invokeRaw(method: "ensure_tools")
            if update {
                _ = try? await store.client.invokeRaw(method: "update_ytdlp")
            }
            toolStatus = try? await store.client.invoke("tool_status")
        }
    }
}
