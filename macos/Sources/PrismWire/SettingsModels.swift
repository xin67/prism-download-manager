import Foundation

public struct PrismSettings: Codable, Sendable, Equatable {
    public var general: GeneralSettings
    public var appearance: AppearanceSettings
    public var downloads: DownloadsSettings
    public var archives: ArchiveSettings
    public var connection: ConnectionSettings
    public var proxy: ProxySettings
    public var capture: CaptureSettings
    public var sounds: SoundSettings
    public var clipboard: ClipboardSettings
    public var automation: AutomationSettings
    public var grabber: GrabberDefaults
    public var video: VideoSettings
    public var huggingFace: HuggingFaceSettings

    public init(
        general: GeneralSettings = GeneralSettings(),
        appearance: AppearanceSettings = AppearanceSettings(),
        downloads: DownloadsSettings = DownloadsSettings(),
        archives: ArchiveSettings = ArchiveSettings(),
        connection: ConnectionSettings = ConnectionSettings(),
        proxy: ProxySettings = ProxySettings(),
        capture: CaptureSettings = CaptureSettings(),
        sounds: SoundSettings = SoundSettings(),
        clipboard: ClipboardSettings = ClipboardSettings(),
        automation: AutomationSettings = AutomationSettings(),
        grabber: GrabberDefaults = GrabberDefaults(),
        video: VideoSettings = VideoSettings(),
        huggingFace: HuggingFaceSettings = HuggingFaceSettings()
    ) {
        self.general = general
        self.appearance = appearance
        self.downloads = downloads
        self.archives = archives
        self.connection = connection
        self.proxy = proxy
        self.capture = capture
        self.sounds = sounds
        self.clipboard = clipboard
        self.automation = automation
        self.grabber = grabber
        self.video = video
        self.huggingFace = huggingFace
    }

    enum CodingKeys: String, CodingKey {
        case general, appearance, downloads, archives, connection, proxy
        case capture, sounds, clipboard, automation, grabber, video, huggingFace
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        general = (try? c.decode(GeneralSettings.self, forKey: .general)) ?? GeneralSettings()
        appearance = (try? c.decode(AppearanceSettings.self, forKey: .appearance)) ?? AppearanceSettings()
        downloads = (try? c.decode(DownloadsSettings.self, forKey: .downloads)) ?? DownloadsSettings()
        archives = (try? c.decode(ArchiveSettings.self, forKey: .archives)) ?? ArchiveSettings()
        connection = (try? c.decode(ConnectionSettings.self, forKey: .connection)) ?? ConnectionSettings()
        proxy = (try? c.decode(ProxySettings.self, forKey: .proxy)) ?? ProxySettings()
        capture = (try? c.decode(CaptureSettings.self, forKey: .capture)) ?? CaptureSettings()
        sounds = (try? c.decode(SoundSettings.self, forKey: .sounds)) ?? SoundSettings()
        clipboard = (try? c.decode(ClipboardSettings.self, forKey: .clipboard)) ?? ClipboardSettings()
        automation = (try? c.decode(AutomationSettings.self, forKey: .automation)) ?? AutomationSettings()
        grabber = (try? c.decode(GrabberDefaults.self, forKey: .grabber)) ?? GrabberDefaults()
        video = (try? c.decode(VideoSettings.self, forKey: .video)) ?? VideoSettings()
        huggingFace = (try? c.decode(HuggingFaceSettings.self, forKey: .huggingFace)) ?? HuggingFaceSettings()
    }
}

public struct GeneralSettings: Codable, Sendable, Equatable {
    public var launchAtStartup: Bool = false
    public var startMinimized: Bool = false
    public var closeToTray: Bool = true
    public var hideTrayIcon: Bool = false
    public var showCaptureDialog: Bool = true
    public var skipDialogForCategorized: Bool = false
    public var showCompletionDialog: Bool = false
    public var notifications: Bool = true
    public var confirmDelete: Bool = true
    public var useTrash: Bool = true
    public var language: String = ""
    public var removeDeletedFiles: Bool = false
    public var removeFinishedAfterDays: UInt32 = 0
    public var removeFinishedAtOnce: Bool = false
    public var hideDockIcon: Bool = false

    public init() {}

    enum CodingKeys: String, CodingKey {
        case launchAtStartup, startMinimized, closeToTray, hideTrayIcon
        case showCaptureDialog, skipDialogForCategorized, showCompletionDialog
        case notifications, confirmDelete, useTrash, language
        case removeDeletedFiles, removeFinishedAfterDays, removeFinishedAtOnce, hideDockIcon
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        launchAtStartup = try c.decodeIfPresent(Bool.self, forKey: .launchAtStartup) ?? false
        startMinimized = try c.decodeIfPresent(Bool.self, forKey: .startMinimized) ?? false
        closeToTray = try c.decodeIfPresent(Bool.self, forKey: .closeToTray) ?? true
        hideTrayIcon = try c.decodeIfPresent(Bool.self, forKey: .hideTrayIcon) ?? false
        showCaptureDialog = try c.decodeIfPresent(Bool.self, forKey: .showCaptureDialog) ?? true
        skipDialogForCategorized = try c.decodeIfPresent(Bool.self, forKey: .skipDialogForCategorized) ?? false
        showCompletionDialog = try c.decodeIfPresent(Bool.self, forKey: .showCompletionDialog) ?? false
        notifications = try c.decodeIfPresent(Bool.self, forKey: .notifications) ?? true
        confirmDelete = try c.decodeIfPresent(Bool.self, forKey: .confirmDelete) ?? true
        useTrash = try c.decodeIfPresent(Bool.self, forKey: .useTrash) ?? true
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? ""
        removeDeletedFiles = try c.decodeIfPresent(Bool.self, forKey: .removeDeletedFiles) ?? false
        removeFinishedAfterDays = try c.decodeIfPresent(UInt32.self, forKey: .removeFinishedAfterDays) ?? 0
        removeFinishedAtOnce = try c.decodeIfPresent(Bool.self, forKey: .removeFinishedAtOnce) ?? false
        hideDockIcon = try c.decodeIfPresent(Bool.self, forKey: .hideDockIcon) ?? false
    }
}

public struct AppearanceSettings: Codable, Sendable, Equatable {
    public var theme: String = "system" // "system" | "dark" | "light"
    public var accent: String = "system"
    public var customAccent: String = ""
    public var density: String = "comfortable" // "comfortable" | "compact"
    public var lightweight: Bool = false
    public var reduceTransparency: Bool = false
    public var showCategories: Bool = true

    public init() {}

    enum CodingKeys: String, CodingKey {
        case theme, accent, customAccent, density, lightweight, reduceTransparency, showCategories
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? "system"
        accent = try c.decodeIfPresent(String.self, forKey: .accent) ?? "system"
        customAccent = try c.decodeIfPresent(String.self, forKey: .customAccent) ?? ""
        density = try c.decodeIfPresent(String.self, forKey: .density) ?? "comfortable"
        lightweight = try c.decodeIfPresent(Bool.self, forKey: .lightweight) ?? false
        reduceTransparency = try c.decodeIfPresent(Bool.self, forKey: .reduceTransparency) ?? false
        showCategories = try c.decodeIfPresent(Bool.self, forKey: .showCategories) ?? true
    }
}

public struct DownloadsSettings: Codable, Sendable, Equatable {
    public var defaultDir: String = ""
    public var useCategoryFolders: Bool = true
    public var defaultConnections: UInt8 = 8
    public var maxConnections: UInt8 = 32
    public var conflict: String = "rename" // "ask" | "rename" | "overwrite"
    public var maxRetries: UInt32 = 10
    public var maxSimultaneous: UInt32 = 5
    public var speedLimit: UInt64 = 0
    public var speedLimiterEnabled: Bool = false
    public var limiterOffOnStart: Bool = true
    public var continueOnStart: Bool = true
    public var recentDirs: [String] = []
    public var verifyChecksums: Bool = true
    public var autoStart: Bool = true
    public var useServerTimestamp: Bool = false
    public var openWhenFinished: Bool = false

    public init() {}

    enum CodingKeys: String, CodingKey {
        case defaultDir, useCategoryFolders, defaultConnections, maxConnections
        case conflict, maxRetries, maxSimultaneous, speedLimit, speedLimiterEnabled
        case limiterOffOnStart, continueOnStart, recentDirs, verifyChecksums
        case autoStart, useServerTimestamp, openWhenFinished
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        defaultDir = try c.decodeIfPresent(String.self, forKey: .defaultDir) ?? ""
        useCategoryFolders = try c.decodeIfPresent(Bool.self, forKey: .useCategoryFolders) ?? true
        defaultConnections = try c.decodeIfPresent(UInt8.self, forKey: .defaultConnections) ?? 8
        maxConnections = try c.decodeIfPresent(UInt8.self, forKey: .maxConnections) ?? 32
        conflict = try c.decodeIfPresent(String.self, forKey: .conflict) ?? "rename"
        maxRetries = try c.decodeIfPresent(UInt32.self, forKey: .maxRetries) ?? 10
        maxSimultaneous = try c.decodeIfPresent(UInt32.self, forKey: .maxSimultaneous) ?? 5
        speedLimit = try c.decodeIfPresent(UInt64.self, forKey: .speedLimit) ?? 0
        speedLimiterEnabled = try c.decodeIfPresent(Bool.self, forKey: .speedLimiterEnabled) ?? false
        limiterOffOnStart = try c.decodeIfPresent(Bool.self, forKey: .limiterOffOnStart) ?? true
        continueOnStart = try c.decodeIfPresent(Bool.self, forKey: .continueOnStart) ?? true
        recentDirs = try c.decodeIfPresent([String].self, forKey: .recentDirs) ?? []
        verifyChecksums = try c.decodeIfPresent(Bool.self, forKey: .verifyChecksums) ?? true
        autoStart = try c.decodeIfPresent(Bool.self, forKey: .autoStart) ?? true
        useServerTimestamp = try c.decodeIfPresent(Bool.self, forKey: .useServerTimestamp) ?? false
        openWhenFinished = try c.decodeIfPresent(Bool.self, forKey: .openWhenFinished) ?? false
    }
}

public struct ArchiveSettings: Codable, Sendable, Equatable {
    public var autoExtract: Bool = false
    public var deleteAfter: Bool = false
    public var passwords: [String] = []
    public init() {}
}

public struct ConnectionSettings: Codable, Sendable, Equatable {
    public var userAgent: String = ""
    public var connectTimeoutSecs: UInt32 = 20
    public var readTimeoutSecs: UInt32 = 30
    public var httpVersion: String = "http1"
    public var maxConnectionsPerHost: UInt32 = 16
    public var torrentTrackers: [String] = []
    public var torrentNoFolder: Bool = false

    public init() {}

    enum CodingKeys: String, CodingKey {
        case userAgent, connectTimeoutSecs, readTimeoutSecs, httpVersion
        case maxConnectionsPerHost, torrentTrackers, torrentNoFolder
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userAgent = try c.decodeIfPresent(String.self, forKey: .userAgent) ?? ""
        connectTimeoutSecs = try c.decodeIfPresent(UInt32.self, forKey: .connectTimeoutSecs) ?? 20
        readTimeoutSecs = try c.decodeIfPresent(UInt32.self, forKey: .readTimeoutSecs) ?? 30
        httpVersion = try c.decodeIfPresent(String.self, forKey: .httpVersion) ?? "http1"
        maxConnectionsPerHost = try c.decodeIfPresent(UInt32.self, forKey: .maxConnectionsPerHost) ?? 16
        torrentTrackers = try c.decodeIfPresent([String].self, forKey: .torrentTrackers) ?? []
        torrentNoFolder = try c.decodeIfPresent(Bool.self, forKey: .torrentNoFolder) ?? false
    }
}

public struct ProxySettings: Codable, Sendable, Equatable {
    public var mode: String = "system" // "none" | "system" | "http" | "socks5"
    public var address: String = ""
    public var username: String = ""
    public var password: String = ""
    public var bypass: [String] = []
    public var torrents: Bool = false

    public init() {}

    enum CodingKeys: String, CodingKey {
        case mode, address, username, password, bypass, torrents
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? "system"
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? ""
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        password = try c.decodeIfPresent(String.self, forKey: .password) ?? ""
        bypass = try c.decodeIfPresent([String].self, forKey: .bypass) ?? []
        torrents = try c.decodeIfPresent(Bool.self, forKey: .torrents) ?? false
    }
}

public struct CaptureSettings: Codable, Sendable, Equatable {
    public var enabled: Bool = true
    public var extensions: [String] = []
    public var excludedSites: [String] = []
    public var minSizeKb: UInt64 = 128
    public var bypassKey: String = "alt"
    public var holdToCapture: Bool = false
    public var videoButton: Bool = true
    public var videoMinDurationSecs: UInt32 = 10

    public init() {}

    enum CodingKeys: String, CodingKey {
        case enabled, extensions, excludedSites, minSizeKb, bypassKey, holdToCapture, videoButton, videoMinDurationSecs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        extensions = try c.decodeIfPresent([String].self, forKey: .extensions) ?? []
        excludedSites = try c.decodeIfPresent([String].self, forKey: .excludedSites) ?? []
        minSizeKb = try c.decodeIfPresent(UInt64.self, forKey: .minSizeKb) ?? 128
        bypassKey = try c.decodeIfPresent(String.self, forKey: .bypassKey) ?? "alt"
        holdToCapture = try c.decodeIfPresent(Bool.self, forKey: .holdToCapture) ?? false
        videoButton = try c.decodeIfPresent(Bool.self, forKey: .videoButton) ?? true
        videoMinDurationSecs = try c.decodeIfPresent(UInt32.self, forKey: .videoMinDurationSecs) ?? 10
    }
}

public struct SoundSettings: Codable, Sendable, Equatable {
    public var enabled: Bool = true
    public var onComplete: Bool = true
    public var onFailed: Bool = true
    public var onQueueDone: Bool = true
    public var volume: Double = 0.8
    public var completeSound: String = "prism"

    public init() {}

    enum CodingKeys: String, CodingKey {
        case enabled, onComplete, onFailed, onQueueDone, volume, completeSound
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        onComplete = try c.decodeIfPresent(Bool.self, forKey: .onComplete) ?? true
        onFailed = try c.decodeIfPresent(Bool.self, forKey: .onFailed) ?? true
        onQueueDone = try c.decodeIfPresent(Bool.self, forKey: .onQueueDone) ?? true
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? 0.8
        completeSound = try c.decodeIfPresent(String.self, forKey: .completeSound) ?? "prism"
    }
}

public struct ClipboardSettings: Codable, Sendable, Equatable {
    public var monitor: Bool = true
    public var ask: Bool = true
    public init() {}
}

public struct AutomationSettings: Codable, Sendable, Equatable {
    public var enabled: Bool = true
    public init() {}
}

public struct GrabberDefaults: Codable, Sendable, Equatable {
    public var defaultDepth: UInt32 = 2
    public var maxPages: UInt32 = 1000
    public var concurrentRequests: UInt32 = 6
    public var respectRobots: Bool = true
    public init() {}
}

public struct VideoSettings: Codable, Sendable, Equatable {
    public var ytdlpPath: String = ""
    public var ffmpegPath: String = ""
    public var autoUpdate: Bool = true
    public var preferredHeight: UInt32 = 1080
    public var container: String = "mp4"
    public var remuxToMp4: Bool = true
    public var audioFormat: String = "m4a"
    public var embedSubtitles: Bool = true
    public var subtitleLangs: String = "zh,en"
    public var embedThumbnail: Bool = true
    public var embedMetadata: Bool = true
    public var embedChapters: Bool = true
    public var sponsorblock: String = "off"
    public var accelerate: Bool = true
    public var cookiesFromBrowser: String = ""
    public var numberPlaylistVideos: Bool = true

    public init() {}

    enum CodingKeys: String, CodingKey {
        case ytdlpPath, ffmpegPath, autoUpdate, preferredHeight, container, remuxToMp4
        case audioFormat, embedSubtitles, subtitleLangs, embedThumbnail, embedMetadata
        case embedChapters, sponsorblock, accelerate, cookiesFromBrowser, numberPlaylistVideos
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ytdlpPath = try c.decodeIfPresent(String.self, forKey: .ytdlpPath) ?? ""
        ffmpegPath = try c.decodeIfPresent(String.self, forKey: .ffmpegPath) ?? ""
        autoUpdate = try c.decodeIfPresent(Bool.self, forKey: .autoUpdate) ?? true
        preferredHeight = try c.decodeIfPresent(UInt32.self, forKey: .preferredHeight) ?? 1080
        container = try c.decodeIfPresent(String.self, forKey: .container) ?? "mp4"
        remuxToMp4 = try c.decodeIfPresent(Bool.self, forKey: .remuxToMp4) ?? true
        audioFormat = try c.decodeIfPresent(String.self, forKey: .audioFormat) ?? "m4a"
        embedSubtitles = try c.decodeIfPresent(Bool.self, forKey: .embedSubtitles) ?? true
        subtitleLangs = try c.decodeIfPresent(String.self, forKey: .subtitleLangs) ?? "zh,en"
        embedThumbnail = try c.decodeIfPresent(Bool.self, forKey: .embedThumbnail) ?? true
        embedMetadata = try c.decodeIfPresent(Bool.self, forKey: .embedMetadata) ?? true
        embedChapters = try c.decodeIfPresent(Bool.self, forKey: .embedChapters) ?? true
        sponsorblock = try c.decodeIfPresent(String.self, forKey: .sponsorblock) ?? "off"
        accelerate = try c.decodeIfPresent(Bool.self, forKey: .accelerate) ?? true
        cookiesFromBrowser = try c.decodeIfPresent(String.self, forKey: .cookiesFromBrowser) ?? ""
        numberPlaylistVideos = try c.decodeIfPresent(Bool.self, forKey: .numberPlaylistVideos) ?? true
    }
}

public struct HuggingFaceSettings: Codable, Sendable, Equatable {
    public var endpoint: String = ""
    public var token: String = ""
    public var folder: String = ""
    public init() {}
}
