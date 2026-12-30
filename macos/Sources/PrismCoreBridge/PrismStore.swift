import AppKit
import Foundation
import IOKit.pwr_mgt
import Observation
import UserNotifications
import PrismWire

public enum SidebarFilter: Hashable, Sendable {
    case all
    case downloading
    case unfinished
    case completed
    case pinned
    case trash
    case category(String)
    case queue(String)

    public var title: String {
        switch self {
        case .all: return "全部任务"
        case .downloading: return "下载中"
        case .unfinished: return "未完成"
        case .completed: return "已完成"
        case .pinned: return "已置顶"
        case .trash: return "废纸篓"
        case .category(let id): return id
        case .queue(let id): return id
        }
    }
}

public enum DownloadSortOrder: String, CaseIterable, Sendable {
    case addedDesc = "最新添加"
    case nameAsc = "名称 A→Z"
    case sizeDesc = "体积从大到小"
    case statusAsc = "按状态分组"
}

public struct SidebarCounts: Equatable, Sendable {
    public var all: Int = 0
    public var downloading: Int = 0
    public var unfinished: Int = 0
    public var completed: Int = 0
    public var pinned: Int = 0
    public var trash: Int = 0
    public var byCategory: [String: Int] = [:]
    public var byQueue: [String: Int] = [:]

    public func count(for filter: SidebarFilter) -> Int {
        switch filter {
        case .all: return all
        case .downloading: return downloading
        case .unfinished: return unfinished
        case .completed: return completed
        case .pinned: return pinned
        case .trash: return trash
        case .category(let id): return byCategory[id] ?? 0
        case .queue(let id): return byQueue[id] ?? 0
        }
    }
}

@MainActor
@Observable
public final class PrismStore {
    @ObservationIgnored public let client = PrismRuntimeClient()

    // Core collections
    public private(set) var isReady = false
    public private(set) var appVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.0"
    public private(set) var dataDir = ""
    public private(set) var items: [DownloadItem] = []
    public private(set) var categories: [DownloadCategory] = []
    public private(set) var queues: [Queue] = []
    public private(set) var settings = PrismSettings()
    public private(set) var grabberProjects: [GrabberProject] = []
    public private(set) var grabberLiveFiles: [String: [FoundFile]] = [:]
    public private(set) var grabberVisitStatus: [String: (pages: UInt32, queued: UInt32, running: Bool)] = [:]
    public private(set) var mediaJobs: [MediaJob] = []

    /// Precomputed O(1) sidebar counters and filtered list (rebuilt ONLY on structural changes, NEVER on 4 Hz speed ticks).
    public private(set) var sidebarCounts = SidebarCounts()
    public private(set) var cachedFilteredItems: [DownloadItem] = []

    /// Dedicated MenuBarExtra visibility flag (decoupled from full `settings` struct to prevent AppGraph invalidation storms).
    public var showMenuBarIcon: Bool = true

    /// Isolated 4 Hz progress dictionary: mutated ONLY when values actually change.
    public private(set) var liveProgress: [String: ProgressSnapshot] = [:]
    public private(set) var totalDownloadSpeed: UInt64 = 0
    public private(set) var activeDownloadCount: Int = 0
    public private(set) var whenDoneAction: PostAction = .none
    public private(set) var postActionCountdown: (action: PostAction, seconds: UInt32)?
    public private(set) var toolsDownloadBanner: (tool: String, downloaded: UInt64, total: UInt64?)?

    // UI selection & navigation state
    public var selectedFilter: SidebarFilter = .all {
        didSet {
            if oldValue != selectedFilter { rebuildDerivedLists() }
        }
    }
    public var selectedItemIDs: Set<String> = []
    public var searchText: String = "" {
        didSet {
            if oldValue != searchText { rebuildDerivedLists() }
        }
    }
    public var sortOrder: DownloadSortOrder = .addedDesc {
        didSet {
            if oldValue != sortOrder { rebuildDerivedLists() }
        }
    }
    public var showInspector: Bool = false
    public var showDropzone: Bool = false
    public var searchFocusRequestID: Int = 0

    // Modal sheets / capture flows
    public var showNewURLSheet: Bool = false
    public var showVideoURLPrompt: Bool = false
    public var activeCapture: CaptureInfo?
    public var activeZipProgress: ZipProgress?
    public var activeBatch: BatchInfo?
    public var activeVideoCapture: VideoCapture?
    public var activeTorrentSource: String?
    public var pendingHuggingFaceRepo: String?
    public var alertMessage: String?

    // Shell lifecycle hooks (strictly non-observed to prevent SwiftUI graph invalidation)
    @ObservationIgnored public var onShowMainWindow: (() -> Void)?
    @ObservationIgnored public var onOpenWindowID: ((String) -> Void)?
    @ObservationIgnored public var onQuitRequested: (() -> Void)?
    @ObservationIgnored public var onDropzoneVisibilityChanged: ((Bool) -> Void)?
    @ObservationIgnored public var onAppearanceChanged: ((AppearanceSettings) -> Void)?
    @ObservationIgnored public var isMainWindowVisible: (() -> Bool)?

    // Internal guards & throttles
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var sleepAssertionID: IOPMAssertionID = 0
    @ObservationIgnored private var hasSleepAssertion = false
    @ObservationIgnored private var lastSoundTime: Date = .distantPast
    @ObservationIgnored private var notificationTimestamps: [Date] = []

    public init() {}

    // MARK: - Derived List & Counts Cache

    public var filteredItems: [DownloadItem] {
        cachedFilteredItems
    }

    public var primarySelectedItem: DownloadItem? {
        guard let firstID = selectedItemIDs.first else { return nil }
        return items.first(where: { $0.id == firstID })
    }

    public var overallActiveFraction: Double {
        var totalBytes: UInt64 = 0
        var doneBytes: UInt64 = 0
        for snap in liveProgress.values {
            if let size = snap.size, size > 0 {
                totalBytes &+= size
                doneBytes &+= min(size, snap.downloaded)
            }
        }
        guard totalBytes > 0 else { return activeDownloadCount > 0 ? 0.15 : 0 }
        return Double(doneBytes) / Double(totalBytes)
    }

    private func rebuildDerivedLists() {
        var counts = SidebarCounts()
        for item in items {
            if item.trashed {
                counts.trash += 1
                continue
            }
            counts.all += 1
            if item.status.isActive { counts.downloading += 1 }
            if item.status.isFinished { counts.completed += 1 } else { counts.unfinished += 1 }
            if item.pinned { counts.pinned += 1 }
            counts.byCategory[item.category, default: 0] += 1
            if let qid = item.queueId {
                counts.byQueue[qid, default: 0] += 1
            }
        }
        if sidebarCounts != counts {
            sidebarCounts = counts
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = items.filter { item in
            switch selectedFilter {
            case .trash:
                guard item.trashed else { return false }
            case .all:
                guard !item.trashed else { return false }
            case .downloading:
                guard !item.trashed && item.status.isActive else { return false }
            case .unfinished:
                guard !item.trashed && !item.status.isFinished else { return false }
            case .completed:
                guard !item.trashed && item.status.isFinished else { return false }
            case .pinned:
                guard !item.trashed && item.pinned else { return false }
            case .category(let catID):
                guard !item.trashed && item.category == catID else { return false }
            case .queue(let qID):
                guard !item.trashed && item.queueId == qID else { return false }
            }

            if !query.isEmpty {
                return item.fileName.lowercased().contains(query)
                    || item.url.lowercased().contains(query)
                    || (item.media?.title?.lowercased().contains(query) ?? false)
                    || item.description.lowercased().contains(query)
            }
            return true
        }

        let sorted: [DownloadItem]
        switch sortOrder {
        case .addedDesc:
            sorted = filtered.sorted { $0.addedAt > $1.addedAt }
        case .nameAsc:
            sorted = filtered.sorted {
                $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending
            }
        case .sizeDesc:
            sorted = filtered.sorted { ($0.size ?? $0.downloaded) > ($1.size ?? $1.downloaded) }
        case .statusAsc:
            sorted = filtered.sorted { $0.status.rawValue < $1.status.rawValue }
        }

        if cachedFilteredItems != sorted {
            cachedFilteredItems = sorted
        }
    }

    private func applySettingsIfChanged(_ updated: PrismSettings) {
        let appearanceChanged = settings.appearance != updated.appearance
        if settings != updated {
            settings = updated
        }
        if appearanceChanged {
            onAppearanceChanged?(updated.appearance)
        }
        let shouldShowMenuBar = !updated.general.hideTrayIcon
        if showMenuBarIcon != shouldShowMenuBar {
            showMenuBarIcon = shouldShowMenuBar
        }
    }

    // MARK: - Startup & Shutdown

    public func boot(optionsJSON: String? = nil) async {
        guard !isReady else { return }
        do {
            try await client.start(optionsJSON: optionsJSON)
            startEventListener()
            let boot: BootstrapPayload = try await client.invoke("bootstrap")
            applyBootstrap(boot)
            if let wd: PostAction = try? await client.invoke("when_done"), whenDoneAction != wd {
                self.whenDoneAction = wd
            }
            self.isReady = true
            requestNotificationAuthorizationIfNeeded()
        } catch {
            self.alertMessage = error.localizedDescription
        }
    }

    public func shutdown() async {
        eventTask?.cancel()
        eventTask = nil
        updateSleepAssertion(isActive: false)
        await client.shutdownAsync()
        isReady = false
    }

    public func shutdownSync() {
        eventTask?.cancel()
        eventTask = nil
        updateSleepAssertion(isActive: false)
        client.shutdownSync()
        isReady = false
    }

    private func applyBootstrap(_ boot: BootstrapPayload) {
        self.appVersion = boot.version
        self.dataDir = boot.dataDir
        self.items = boot.items
        self.categories = boot.categories.sorted { $0.position < $1.position }
        self.queues = boot.queues.sorted { $0.position < $1.position }
        applySettingsIfChanged(boot.settings)
        self.grabberProjects = boot.grabberProjects
        if let firstCap = boot.captures.first {
            self.activeCapture = firstCap
        }
        rebuildDerivedLists()
        recomputeActiveCount()
    }

    /// Lazily hydrates grabber project file lists only when the user actually inspects a project.
    public func ensureGrabberFilesHydrated(for project: GrabberProject) {
        guard grabberLiveFiles[project.id] == nil, let files = project.results?.files else { return }
        grabberLiveFiles[project.id] = files
    }

    /// Lazily loads media conversion jobs only when the user opens the Media Tools window.
    public func refreshMediaJobs() async {
        guard isReady else { return }
        if let jobs: [MediaJob] = try? await client.invoke("media_jobs"), mediaJobs != jobs {
            self.mediaJobs = jobs
        }
    }

    /// Refreshes saved Site Grabber projects after creating or deleting a project.
    public func refreshGrabberProjects() async {
        guard isReady else { return }
        if let projects: [GrabberProject] = try? await client.invoke("grabber_projects"),
           grabberProjects != projects
        {
            self.grabberProjects = projects
        }
    }

    private func startEventListener() {
        guard eventTask == nil else { return }
        let stream = client.events
        eventTask = Task { [weak self] in
            for await event in stream {
                guard !Task.isCancelled, let self else { break }
                self.handleCoreEvent(event)
            }
        }
    }

    // MARK: - 4 Hz Event Dispatch & Diff Isolation

    public func handleCoreEvent(_ event: CoreEvent) {
        switch event {
        case .itemsAdded(let added):
            var changed = false
            for newItem in added {
                if let idx = items.firstIndex(where: { $0.id == newItem.id }) {
                    if items[idx] != newItem {
                        items[idx] = newItem
                        changed = true
                    }
                } else {
                    items.insert(newItem, at: 0)
                    changed = true
                }
            }
            if changed {
                rebuildDerivedLists()
                recomputeActiveCount()
            }

        case .itemUpdated(let updated):
            var changed = false
            if let idx = items.firstIndex(where: { $0.id == updated.id }) {
                if items[idx] != updated {
                    items[idx] = updated
                    changed = true
                }
            } else {
                items.insert(updated, at: 0)
                changed = true
            }
            if !updated.status.isActive, liveProgress[updated.id] != nil {
                liveProgress.removeValue(forKey: updated.id)
            }
            if changed {
                rebuildDerivedLists()
                recomputeActiveCount()
            }

        case .itemsRemoved(let removedIDs):
            let set = Set(removedIDs)
            items.removeAll { set.contains($0.id) }
            selectedItemIDs.subtract(set)
            for id in set where liveProgress[id] != nil {
                liveProgress.removeValue(forKey: id)
            }
            rebuildDerivedLists()
            recomputeActiveCount()

        case .progress(let snapshots):
            if snapshots.isEmpty && liveProgress.isEmpty && totalDownloadSpeed == 0 && activeDownloadCount == 0 {
                return
            }
            var newSpeed: UInt64 = 0
            var seenIDs = Set<String>(minimumCapacity: snapshots.count)
            for snap in snapshots {
                seenIDs.insert(snap.id)
                newSpeed &+= snap.speed
                if liveProgress[snap.id] != snap {
                    liveProgress[snap.id] = snap
                }
            }
            for existingID in Array(liveProgress.keys) where !seenIDs.contains(existingID) {
                liveProgress.removeValue(forKey: existingID)
            }
            if totalDownloadSpeed != newSpeed {
                totalDownloadSpeed = newSpeed
            }
            recomputeActiveCount()

        case .queuesChanged(let list):
            let sorted = list.sorted { $0.position < $1.position }
            if queues != sorted { queues = sorted }

        case .categoriesChanged(let list):
            let sorted = list.sorted { $0.position < $1.position }
            if categories != sorted { categories = sorted }

        case .settingsChanged(let s):
            applySettingsIfChanged(s)

        case .captureRequested(let info):
            activeCapture = info
            presentCaptureSurfaceIfNeeded()

        case .captureUpdated(let info):
            if activeCapture?.id == info.id && activeCapture != info {
                activeCapture = info
            }

        case .zipProgress(let zp):
            if activeZipProgress != zp { activeZipProgress = zp }

        case .batchRequested(let batch):
            activeBatch = batch
            presentCaptureSurfaceIfNeeded()

        case .videoRequested(let vc):
            activeVideoCapture = vc
            presentCaptureSurfaceIfNeeded()

        case .completed(let item):
            liveProgress.removeValue(forKey: item.id)
            if let idx = items.firstIndex(where: { $0.id == item.id }) {
                items[idx] = item
            }
            rebuildDerivedLists()
            recomputeActiveCount()
            postSystemNotification(title: "下载已完成", body: item.fileName)

        case .failed(let item):
            liveProgress.removeValue(forKey: item.id)
            if let idx = items.firstIndex(where: { $0.id == item.id }) {
                items[idx] = item
            }
            rebuildDerivedLists()
            recomputeActiveCount()
            postSystemNotification(
                title: "下载失败",
                body: "\(item.fileName)\n\(item.error ?? "")"
            )

        case .openFile(_, let path):
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: url.path) {
                NSWorkspace.shared.open(url)
            }

        case .queueFinished(_, let name):
            postSystemNotification(title: "队列已完成", body: "\(name) 中的所有下载已完成。")

        case .postActionPending(let action, let seconds):
            postActionCountdown = (action, seconds)

        case .whenDoneChanged(let action):
            if whenDoneAction != action { whenDoneAction = action }
            if action == .none { postActionCountdown = nil }

        case .playSound(let kind):
            playFeedbackSound(kind: kind)

        case .notify(let title, let body):
            postSystemNotification(title: title, body: body)

        case .leftToBrowser(let host):
            postSystemNotification(title: "已交回浏览器下载", body: "\(host) 仅允许浏览器会话直接下载该文件。")

        case .openTorrent(let source):
            activeTorrentSource = source
            presentCaptureSurfaceIfNeeded()

        case .openModel(let source):
            pendingHuggingFaceRepo = source
            onOpenWindowID?("huggingface")

        case .clipboardUrls(let urls):
            guard settings.clipboard.monitor, !urls.isEmpty else { break }
            Task {
                if !settings.clipboard.ask {
                    _ = try? await client.invokeRaw(
                        method: "add_copied_links",
                        paramsJSON: try? String(data: JSONSerialization.data(withJSONObject: ["urls": urls]), encoding: .utf8)
                    )
                } else if urls.count == 1 {
                    await addURL(urls[0], source: .clipboard)
                } else {
                    await openBatchFromText(urls.joined(separator: "\n"), title: "来自剪贴板的链接")
                }
            }

        case .grabber(let projectID, let gEvent):
            switch gEvent {
            case .pageVisited(_, _, let pages, let queued):
                grabberVisitStatus[projectID] = (pages, queued, true)
            case .fileFound(let file):
                var list = grabberLiveFiles[projectID] ?? []
                if !list.contains(where: { $0.url == file.url }) {
                    list.append(file)
                    grabberLiveFiles[projectID] = list
                }
            case .finished(let pages, _, _):
                grabberVisitStatus[projectID] = (pages, 0, false)
            case .pageError:
                break
            }

        case .toolsProgress(let tool, let downloaded, let total):
            if let total, downloaded >= total {
                toolsDownloadBanner = nil
            } else {
                toolsDownloadBanner = (tool, downloaded, total)
            }

        case .mediaJob(let job):
            if let idx = mediaJobs.firstIndex(where: { $0.id == job.id }) {
                if mediaJobs[idx] != job { mediaJobs[idx] = job }
            } else {
                mediaJobs.insert(job, at: 0)
            }

        case .showMain:
            onShowMainWindow?()

        case .exitRequested:
            onQuitRequested?()

        case .unknown:
            break
        }
    }

    private func presentCaptureSurfaceIfNeeded() {
        if isMainWindowVisible?() != true {
            onShowMainWindow?()
        }
    }

    private func recomputeActiveCount() {
        let count = max(sidebarCounts.downloading, liveProgress.count)
        if activeDownloadCount != count {
            activeDownloadCount = count
        }
        if count == 0 && totalDownloadSpeed != 0 {
            totalDownloadSpeed = 0
        }
        updateSleepAssertion(isActive: count > 0)
    }

    // MARK: - macOS Power, Sound & Notification Integration

    private func updateSleepAssertion(isActive: Bool) {
        if isActive && !hasSleepAssertion {
            let reason = "Prism 正在后台执行下载任务" as CFString
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason,
                &sleepAssertionID
            )
            if result == kIOReturnSuccess {
                hasSleepAssertion = true
            }
        } else if !isActive && hasSleepAssertion {
            IOPMAssertionRelease(sleepAssertionID)
            sleepAssertionID = 0
            hasSleepAssertion = false
        }
    }

    private func playFeedbackSound(kind: String) {
        guard settings.sounds.enabled else { return }
        let now = Date()
        guard now.timeIntervalSince(lastSoundTime) >= 1.0 else { return }
        lastSoundTime = now

        let fileName: String
        switch kind {
        case "failed": fileName = "failed"
        case "queue": fileName = "queue"
        default:
            let choice = settings.sounds.completeSound
            fileName = (choice.isEmpty || choice == "classic") ? "complete" : "complete-\(choice)"
        }

        if let soundURL = Bundle.main.url(forResource: fileName, withExtension: "wav", subdirectory: "sounds")
            ?? Bundle.main.url(forResource: "complete", withExtension: "wav", subdirectory: "sounds"),
           let sound = NSSound(contentsOf: soundURL, byReference: true)
        {
            sound.volume = Float(settings.sounds.volume)
            sound.play()
        } else {
            NSSound(named: NSSound.Name("Glass"))?.play()
        }
    }

    private func requestNotificationAuthorizationIfNeeded() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func postSystemNotification(title: String, body: String) {
        guard settings.general.notifications, Bundle.main.bundleIdentifier != nil else { return }
        let now = Date()
        notificationTimestamps.removeAll { now.timeIntervalSince($0) > 10.0 }
        guard notificationTimestamps.count < 3 else { return }
        notificationTimestamps.append(now)

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    // MARK: - User Actions (Downloads & Captures)

    public func toggleDropzone() {
        showDropzone.toggle()
        onDropzoneVisibilityChanged?(showDropzone)
    }

    public func setMenuBarIconVisible(_ visible: Bool) {
        guard visible != showMenuBarIcon else { return }
        showMenuBarIcon = visible
        let hideTray = !visible
        guard hideTray != settings.general.hideTrayIcon else { return }
        Task {
            await patchSettings(["general": ["hideTrayIcon": hideTray]])
        }
    }

    public func addURL(
        _ url: String,
        referer: String? = nil,
        username: String? = nil,
        password: String? = nil,
        fileName: String? = nil,
        source: CaptureSource = .manual
    ) async {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if trimmed.lowercased().hasPrefix("magnet:") || trimmed.lowercased().hasSuffix(".torrent") {
            activeTorrentSource = trimmed
            return
        }
        do {
            var dict: [String: Any] = ["url": trimmed, "source": source.rawValue]
            if let referer, !referer.isEmpty { dict["referer"] = referer }
            if let username, !username.isEmpty { dict["username"] = username }
            if let password, !password.isEmpty { dict["password"] = password }
            if let fileName, !fileName.isEmpty { dict["fileName"] = fileName }
            let cap: CaptureInfo = try await client.invoke("add_url", paramsDict: dict)
            self.activeCapture = cap
        } catch {
            self.alertMessage = error.localizedDescription
        }
    }

    public func confirmCapture(_ decision: CaptureDecision) async {
        do {
            let _: DownloadItem = try await client.invokeEncodable("confirm_capture", params: ["decision": decision])
            if activeCapture?.id == decision.id {
                activeCapture = nil
                activeZipProgress = nil
            }
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    public func cancelCapture(_ id: String) async {
        try? await client.invokeVoid("cancel_capture", paramsDict: ["id": id])
        if activeCapture?.id == id {
            activeCapture = nil
            activeZipProgress = nil
        }
    }

    public func reprobeCapture(id: String, username: String?, password: String?) async {
        var dict: [String: Any] = ["id": id]
        if let username { dict["username"] = username }
        if let password { dict["password"] = password }
        try? await client.invokeVoid("reprobe_capture", paramsDict: dict)
    }

    public func fetchZipContents(captureID: String) async throws -> [ZipFile] {
        try await client.invoke("zip_contents", paramsDict: ["id": captureID])
    }

    public func extractSingleZipFile(captureID: String, index: UInt32, destinationDir: String) async throws -> String {
        try await client.invoke(
            "extract_zip_file",
            paramsDict: ["id": captureID, "index": index, "dir": destinationDir]
        )
    }

    public func openBatchFromPattern(_ pattern: String) async {
        do {
            let info: BatchInfo = try await client.invoke("batch_from_pattern", paramsDict: ["pattern": pattern])
            self.activeBatch = info
        } catch {
            self.alertMessage = error.localizedDescription
        }
    }

    public func openBatchFromText(_ text: String, title: String? = nil) async {
        do {
            var dict: [String: Any] = ["text": text]
            if let title { dict["title"] = title }
            let info: BatchInfo = try await client.invoke("batch_from_text", paramsDict: dict)
            self.activeBatch = info
        } catch {
            self.alertMessage = error.localizedDescription
        }
    }

    public func confirmBatch(_ decision: BatchDecision) async {
        do {
            let _: Int = try await client.invokeEncodable("confirm_batch", params: ["decision": decision])
            if activeBatch?.id == decision.id { activeBatch = nil }
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    public func cancelBatch(_ id: String) async {
        try? await client.invokeVoid("cancel_batch", paramsDict: ["id": id])
        if activeBatch?.id == id { activeBatch = nil }
    }

    public func openVideoPicker(url: String) async {
        do {
            let cap: VideoCapture = try await client.invoke("open_video_url", paramsDict: ["url": url])
            self.activeVideoCapture = cap
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    public func probeVideo(url: String) async throws -> VideoProbe {
        try await client.invoke("probe_video", paramsDict: ["url": url])
    }

    public func confirmVideo(_ decision: VideoDecision) async {
        do {
            let _: Int = try await client.invokeEncodable("confirm_video", params: ["decision": decision])
            if activeVideoCapture?.id == decision.captureId {
                activeVideoCapture = nil
            }
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    public func cancelVideo(_ id: String) async {
        try? await client.invokeVoid("cancel_video", paramsDict: ["id": id])
        if activeVideoCapture?.id == id { activeVideoCapture = nil }
    }

    // MARK: - Torrents

    public func readAndInspectTorrent(source: String) async throws -> (TorrentSource, TorrentMeta) {
        let torrentSource: TorrentSource
        if source.lowercased().hasPrefix("magnet:") || source.contains("://") {
            torrentSource = .url(source)
        } else {
            torrentSource = try await client.invoke("read_torrent_file", paramsDict: ["path": source])
        }
        struct Req: Encodable, Sendable { let source: TorrentSource }
        let meta: TorrentMeta = try await client.invokeEncodable("inspect_torrent", params: Req(source: torrentSource))
        return (torrentSource, meta)
    }

    public func addTorrent(
        source: TorrentSource,
        name: String,
        size: UInt64?,
        onlyFiles: [Int]?,
        saveDir: String?,
        mode: StartMode
    ) async {
        struct Payload: Encodable, Sendable {
            let source: TorrentSource
            let name: String
            let size: UInt64?
            let onlyFiles: [Int]?
            let saveDir: String?
            let mode: StartMode
        }
        do {
            let _: DownloadItem = try await client.invokeEncodable(
                "add_torrent",
                params: Payload(
                    source: source,
                    name: name,
                    size: size,
                    onlyFiles: onlyFiles,
                    saveDir: saveDir,
                    mode: mode
                )
            )
            activeTorrentSource = nil
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    // MARK: - Item Lifecycle Actions

    public func startItems(_ ids: [String]) async {
        try? await client.invokeVoid("start_items", paramsDict: ["ids": ids])
    }

    public func pauseItems(_ ids: [String]) async {
        try? await client.invokeVoid("pause_items", paramsDict: ["ids": ids])
    }

    public func pauseAll() async {
        try? await client.invokeVoid("pause_all")
    }

    public func resumeAll() async {
        try? await client.invokeVoid("resume_all")
    }

    public func deleteItems(_ ids: [String], deleteFiles: Bool = false, permanent: Bool = false) async {
        do {
            try await client.invokeVoid(
                "delete_items",
                paramsDict: ["ids": ids, "deleteFiles": deleteFiles, "permanent": permanent]
            )
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    public func restoreItems(_ ids: [String]) async {
        try? await client.invokeVoid("restore_items", paramsDict: ["ids": ids])
    }

    public func emptyTrash() async {
        try? await client.invokeVoid("empty_trash")
    }

    public func removeCompleted() async {
        try? await client.invokeVoid("remove_completed")
    }

    public func setPinned(_ ids: [String], pinned: Bool) async {
        try? await client.invokeVoid("set_pinned", paramsDict: ["ids": ids, "pinned": pinned])
    }

    public func redownload(_ id: String) async {
        do {
            try await client.invokeVoid("redownload", paramsDict: ["id": id])
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    public func updateItem(id: String, patch: ItemPatch) async {
        struct Req: Encodable, Sendable {
            let id: String
            let patch: ItemPatch
        }
        do {
            let _: DownloadItem = try await client.invokeEncodable("update_item", params: Req(id: id, patch: patch))
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    public func fetchItemDetails(id: String) async -> ItemDetails? {
        try? await client.invoke("item_details", paramsDict: ["id": id])
    }

    public func extractArchiveItem(id: String, password: String? = nil, remember: Bool = false) async -> ExtractOutcome? {
        var dict: [String: Any] = ["id": id, "remember": remember]
        if let password, !password.isEmpty { dict["password"] = password }
        do {
            let out: ExtractOutcome = try await client.invoke("extract_item", paramsDict: dict)
            if let folder = out.folder {
                NSWorkspace.shared.open(URL(fileURLWithPath: folder))
            }
            return out
        } catch {
            alertMessage = error.localizedDescription
            return nil
        }
    }

    public func openItemInSystem(_ item: DownloadItem) {
        let fileURL = item.fullPath
        if FileManager.default.fileExists(atPath: fileURL.path) {
            NSWorkspace.shared.open(fileURL)
        } else if item.kind == .torrent {
            NSWorkspace.shared.open(URL(fileURLWithPath: item.saveDir))
        } else {
            alertMessage = "文件不存在或已被移动：\(fileURL.path)"
        }
    }

    public func revealItemInFinder(_ item: DownloadItem) {
        let fileURL = item.fullPath
        if FileManager.default.fileExists(atPath: fileURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([fileURL])
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: item.saveDir))
        }
    }

    // MARK: - Settings, Speed Limiter, Queues & Categories

    public func toggleSpeedLimiter() async {
        if let enabled: Bool = try? await client.invoke("toggle_speed_limiter"),
           settings.downloads.speedLimiterEnabled != enabled
        {
            settings.downloads.speedLimiterEnabled = enabled
        }
    }

    public func patchSettings(_ patch: [String: Any]) async {
        do {
            let updated: PrismSettings = try await client.invoke("update_settings", paramsDict: ["patch": patch])
            applySettingsIfChanged(updated)
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    public func startQueue(_ id: String) async {
        try? await client.invokeVoid("start_queue", paramsDict: ["id": id])
    }

    public func stopQueue(_ id: String) async {
        try? await client.invokeVoid("stop_queue", paramsDict: ["id": id])
    }

    public func upsertQueue(_ queue: Queue) async {
        if let list: [Queue] = try? await client.invokeEncodable("upsert_queue", params: ["queue": queue]) {
            let sorted = list.sorted { $0.position < $1.position }
            if queues != sorted { queues = sorted }
        }
    }

    public func deleteQueue(_ id: String) async {
        if let list: [Queue] = try? await client.invoke("delete_queue", paramsDict: ["id": id]) {
            let sorted = list.sorted { $0.position < $1.position }
            if queues != sorted { queues = sorted }
        }
    }

    public func assignToQueue(ids: [String], queueID: String?) async {
        var dict: [String: Any] = ["ids": ids]
        if let queueID { dict["queueId"] = queueID }
        try? await client.invokeVoid("assign_to_queue", paramsDict: dict)
    }

    public func setWhenDone(_ action: PostAction) async {
        struct Req: Encodable, Sendable { let action: PostAction }
        try? await client.invokeVoidEncodable("set_when_done", params: Req(action: action))
        if whenDoneAction != action { whenDoneAction = action }
    }

    public func cancelPostAction() async {
        try? await client.invokeVoid("cancel_post_action")
        postActionCountdown = nil
    }

    /// Imports either an exported JSON list (`Some(count)`) or a plain-text `.txt` link list
    /// (`nil`, which opens the batch picker via `CoreEvent.batchOpened` per upstream v1.4.5 #510/#549).
    @discardableResult
    public func importDownloadList(from path: String) async -> String {
        do {
            let count: Int? = try await client.invoke("import_list", paramsDict: ["path": path])
            if let count {
                return "已成功导入 \(count) 个下载任务。"
            } else {
                onShowMainWindow?()
                return "已解析链接文件，请在主窗口的批量下载面板中勾选下载。"
            }
        } catch {
            return "导入失败：\(error.localizedDescription)"
        }
    }

    @discardableResult
    public func exportDownloadList(to path: String) async -> String {
        do {
            try await client.invokeVoid("export_list", paramsDict: ["path": path])
            return "已导出下载列表至：\(path)"
        } catch {
            return "导出失败：\(error.localizedDescription)"
        }
    }
}
