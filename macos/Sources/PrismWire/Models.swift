import Foundation

public enum ItemKind: String, Codable, Sendable, Equatable, CaseIterable {
    case http
    case ftp
    case hls
    case dash
    case video
    case torrent
    case received

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ItemKind(rawValue: raw) ?? .http
    }
}

public enum DownloadStatus: String, Codable, Sendable, Equatable, CaseIterable {
    case idle
    case queued
    case connecting
    case downloading
    case retrying
    case paused
    case processing
    case completed
    case failed

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = DownloadStatus(rawValue: raw) ?? .idle
    }

    public var isActive: Bool {
        switch self {
        case .connecting, .downloading, .retrying, .processing:
            return true
        default:
            return false
        }
    }

    public var isFinished: Bool {
        self == .completed
    }

    public var localizedTitle: String {
        switch self {
        case .idle: return "待开始"
        case .queued: return "排队中"
        case .connecting: return "连接中"
        case .downloading: return "下载中"
        case .retrying: return "重试中"
        case .paused: return "已暂停"
        case .processing: return "后处理"
        case .completed: return "已完成"
        case .failed: return "失败"
        }
    }
}

public struct VideoSection: Codable, Sendable, Equatable, Hashable {
    public var start: Double
    public var end: Double

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }
}

public struct ItemMediaInfo: Codable, Sendable, Equatable, Hashable {
    public var title: String?
    public var thumbnail: String?
    public var duration: Double?
    public var quality: String?
    public var site: String?
    public var pageUrl: String?
    public var playlistIndex: UInt32?
    public var section: VideoSection?

    public init(
        title: String? = nil,
        thumbnail: String? = nil,
        duration: Double? = nil,
        quality: String? = nil,
        site: String? = nil,
        pageUrl: String? = nil,
        playlistIndex: UInt32? = nil,
        section: VideoSection? = nil
    ) {
        self.title = title
        self.thumbnail = thumbnail
        self.duration = duration
        self.quality = quality
        self.site = site
        self.pageUrl = pageUrl
        self.playlistIndex = playlistIndex
        self.section = section
    }
}

public struct ArchiveNote: Codable, Sendable, Equatable, Hashable {
    public var state: String
    public var folder: String?
    public var reason: String?
    public var detail: String?
    public var skipped: Int?
    public var deleted: Bool?
}

public struct ItemRequestMeta: Codable, Sendable, Equatable, Hashable {
    public var archive: ArchiveNote?
    public var openWhenFinished: Bool?
}

public struct DownloadItem: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var kind: ItemKind
    public var url: String
    public var finalUrl: String?
    public var fileName: String
    public var saveDir: String
    public var size: UInt64?
    public var downloaded: UInt64
    public var status: DownloadStatus
    public var error: String?
    public var category: String
    public var queueId: String?
    public var description: String
    public var referer: String?
    public var addedAt: Int64
    public var lastTryAt: Int64?
    public var finishedAt: Int64?
    public var resumable: Bool?
    public var connections: UInt8
    public var speedLimit: UInt64
    public var checksum: String?
    public var trashed: Bool
    public var pinned: Bool
    public var position: Int64
    public var mirrors: [String]
    public var grabberProject: String?
    public var media: ItemMediaInfo?
    public var request: ItemRequestMeta?

    enum CodingKeys: String, CodingKey {
        case id, kind, url, finalUrl, fileName, saveDir, size, downloaded, status, error
        case category, queueId, description, referer, addedAt, lastTryAt, finishedAt
        case resumable, connections, speedLimit, checksum, trashed, pinned, position
        case mirrors, grabberProject, media, request
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decodeIfPresent(ItemKind.self, forKey: .kind) ?? .http
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        finalUrl = try c.decodeIfPresent(String.self, forKey: .finalUrl)
        fileName = try c.decodeIfPresent(String.self, forKey: .fileName) ?? ""
        saveDir = try c.decodeIfPresent(String.self, forKey: .saveDir) ?? ""
        size = try c.decodeIfPresent(UInt64.self, forKey: .size)
        downloaded = try c.decodeIfPresent(UInt64.self, forKey: .downloaded) ?? 0
        status = try c.decodeIfPresent(DownloadStatus.self, forKey: .status) ?? .idle
        error = try c.decodeIfPresent(String.self, forKey: .error)
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? "other"
        queueId = try c.decodeIfPresent(String.self, forKey: .queueId)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        referer = try c.decodeIfPresent(String.self, forKey: .referer)
        addedAt = try c.decodeIfPresent(Int64.self, forKey: .addedAt) ?? 0
        lastTryAt = try c.decodeIfPresent(Int64.self, forKey: .lastTryAt)
        finishedAt = try c.decodeIfPresent(Int64.self, forKey: .finishedAt)
        resumable = try c.decodeIfPresent(Bool.self, forKey: .resumable)
        connections = try c.decodeIfPresent(UInt8.self, forKey: .connections) ?? 8
        speedLimit = try c.decodeIfPresent(UInt64.self, forKey: .speedLimit) ?? 0
        checksum = try c.decodeIfPresent(String.self, forKey: .checksum)
        trashed = try c.decodeIfPresent(Bool.self, forKey: .trashed) ?? false
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        position = try c.decodeIfPresent(Int64.self, forKey: .position) ?? 0
        mirrors = try c.decodeIfPresent([String].self, forKey: .mirrors) ?? []
        grabberProject = try c.decodeIfPresent(String.self, forKey: .grabberProject)
        media = try c.decodeIfPresent(ItemMediaInfo.self, forKey: .media)
        request = try? c.decodeIfPresent(ItemRequestMeta.self, forKey: .request)
    }

    public var fullPath: URL {
        URL(fileURLWithPath: saveDir).appendingPathComponent(fileName)
    }

    public var displayTitle: String {
        if let mediaTitle = media?.title?.trimmingCharacters(in: .whitespacesAndNewlines), !mediaTitle.isEmpty {
            return mediaTitle
        }
        return fileName.isEmpty ? url : fileName
    }

    public var isExtractableArchive: Bool {
        let lower = fileName.lowercased()
        let exts = [".zip", ".7z", ".rar", ".tar", ".tar.gz", ".tgz", ".tar.bz2", ".tbz2", ".tar.xz", ".txz", ".tar.zst"]
        return exts.contains(where: { lower.hasSuffix($0) })
    }
}

public struct ProgressSnapshot: Codable, Sendable, Equatable, Hashable {
    public var id: String
    public var status: DownloadStatus
    public var downloaded: UInt64
    public var size: UInt64?
    public var speed: UInt64
    public var etaSecs: UInt64?
    public var connections: UInt32
    public var detail: String?
    public var fraction: Double?

    public init(
        id: String,
        status: DownloadStatus,
        downloaded: UInt64,
        size: UInt64? = nil,
        speed: UInt64 = 0,
        etaSecs: UInt64? = nil,
        connections: UInt32 = 0,
        detail: String? = nil,
        fraction: Double? = nil
    ) {
        self.id = id
        self.status = status
        self.downloaded = downloaded
        self.size = size
        self.speed = speed
        self.etaSecs = etaSecs
        self.connections = connections
        self.detail = detail
        self.fraction = fraction
    }
}

public struct SegmentInfo: Codable, Sendable, Equatable, Hashable {
    public var start: UInt64
    public var pos: UInt64
    public var end: UInt64
    public var speed: UInt64
    public var state: String
}

public struct TorrentPieces: Codable, Sendable, Equatable {
    public var total: Int
    public var done: Int
    public var map: [Double]
}

public struct PeerInfo: Codable, Sendable, Equatable, Identifiable {
    public var address: String
    public var client: String?
    public var downloaded: UInt64
    public var speed: UInt64
    public var id: String { address }
}

public struct TorrentDetails: Codable, Sendable, Equatable {
    public var pieces: TorrentPieces?
    public var peers: [PeerInfo]
    public var known: Int?
}

public struct ItemDetails: Codable, Sendable, Equatable {
    public var item: DownloadItem
    public var segments: [SegmentInfo]
    public var progress: ProgressSnapshot?
    public var speedHistory: [UInt64]
    public var torrent: TorrentDetails?
}

public struct ExtractOutcome: Codable, Sendable, Equatable {
    public var folder: String?
    public var reason: String?
    public var detail: String?
    public var skipped: Int
}

public struct ItemPatch: Codable, Sendable, Equatable {
    public var fileName: String?
    public var saveDir: String?
    public var description: String?
    public var category: String?
    public var url: String?
    public var connections: UInt8?
    public var speedLimit: UInt64?
    public var checksum: String?
    public var username: String?
    public var password: String?

    public init(
        fileName: String? = nil,
        saveDir: String? = nil,
        description: String? = nil,
        category: String? = nil,
        url: String? = nil,
        connections: UInt8? = nil,
        speedLimit: UInt64? = nil,
        checksum: String? = nil,
        username: String? = nil,
        password: String? = nil
    ) {
        self.fileName = fileName
        self.saveDir = saveDir
        self.description = description
        self.category = category
        self.url = url
        self.connections = connections
        self.speedLimit = speedLimit
        self.checksum = checksum
        self.username = username
        self.password = password
    }
}

public struct DownloadCategory: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var icon: String
    public var extensions: [String]
    public var saveDir: String?
    public var builtin: Bool
    public var position: Int64

    public init(
        id: String,
        name: String,
        icon: String = "folder",
        extensions: [String] = [],
        saveDir: String? = nil,
        builtin: Bool = false,
        position: Int64 = 0
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.extensions = extensions
        self.saveDir = saveDir
        self.builtin = builtin
        self.position = position
    }

    public var localizedName: String {
        switch id {
        case "video": return "视频"
        case "music", "audio": return "音频"
        case "compressed", "archive": return "压缩包"
        case "documents": return "文档"
        case "programs": return "程序与镜像"
        case "images": return "图片"
        case "other": return "其他"
        default: return name
        }
    }
}

public enum PostAction: Codable, Sendable, Equatable, Hashable {
    case none
    case exit
    case sleep
    case hibernate
    case shutdown
    case lock
    case sound
    case command(String)

    enum CodingKeys: String, CodingKey {
        case type, value
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "exit": self = .exit
        case "sleep": self = .sleep
        case "hibernate": self = .hibernate
        case "shutdown": self = .shutdown
        case "lock": self = .lock
        case "sound": self = .sound
        case "command":
            let cmd = try c.decodeIfPresent(String.self, forKey: .value) ?? ""
            self = .command(cmd)
        default: self = .none
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .none: try c.encode("none", forKey: .type)
        case .exit: try c.encode("exit", forKey: .type)
        case .sleep: try c.encode("sleep", forKey: .type)
        case .hibernate: try c.encode("hibernate", forKey: .type)
        case .shutdown: try c.encode("shutdown", forKey: .type)
        case .lock: try c.encode("lock", forKey: .type)
        case .sound: try c.encode("sound", forKey: .type)
        case .command(let val):
            try c.encode("command", forKey: .type)
            try c.encode(val, forKey: .value)
        }
    }

    public var localizedTitle: String {
        switch self {
        case .none: return "无动作"
        case .exit: return "退出 Prism"
        case .sleep: return "使 Mac 睡眠"
        case .hibernate: return "深度休眠"
        case .shutdown: return "关机"
        case .lock: return "锁定屏幕"
        case .sound: return "播放提示音"
        case .command(let c): return c.isEmpty ? "执行自定义命令" : "命令: \(c)"
        }
    }
}

public struct Schedule: Codable, Sendable, Equatable, Hashable {
    public var enabled: Bool
    public var startTime: String?
    public var stopTime: String?
    public var days: [UInt8]
    public var onceDate: String?
    public var retryFailed: Bool
    public var onComplete: PostAction
    public var wake: Bool

    public init(
        enabled: Bool = false,
        startTime: String? = nil,
        stopTime: String? = nil,
        days: [UInt8] = [],
        onceDate: String? = nil,
        retryFailed: Bool = false,
        onComplete: PostAction = .none,
        wake: Bool = false
    ) {
        self.enabled = enabled
        self.startTime = startTime
        self.stopTime = stopTime
        self.days = days
        self.onceDate = onceDate
        self.retryFailed = retryFailed
        self.onComplete = onComplete
        self.wake = wake
    }
}

public struct Queue: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var maxConcurrent: UInt32
    public var speedLimit: UInt64
    public var position: Int64
    public var builtin: Bool
    public var schedule: Schedule
    public var running: Bool

    public init(
        id: String,
        name: String,
        maxConcurrent: UInt32 = 3,
        speedLimit: UInt64 = 0,
        position: Int64 = 0,
        builtin: Bool = false,
        schedule: Schedule = Schedule(),
        running: Bool = false
    ) {
        self.id = id
        self.name = name
        self.maxConcurrent = maxConcurrent
        self.speedLimit = speedLimit
        self.position = position
        self.builtin = builtin
        self.schedule = schedule
        self.running = running
    }

    public var localizedName: String {
        switch id {
        case "main": return "主下载队列"
        case "one-at-a-time": return "逐个串行队列"
        case "huggingface": return "Hugging Face 队列"
        default: return name
        }
    }
}

public struct StatTotal: Codable, Sendable, Equatable, Identifiable {
    public var key: String
    public var files: UInt64
    public var bytes: UInt64
    public var id: String { key }
}

public struct Statistics: Codable, Sendable, Equatable {
    public var days: [StatTotal]
    public var hosts: [StatTotal]
    public var categories: [StatTotal]
    public var total: StatTotal
}

public struct BootstrapPayload: Codable, Sendable, Equatable {
    public var version: String
    public var items: [DownloadItem]
    public var categories: [DownloadCategory]
    public var queues: [Queue]
    public var settings: PrismSettings
    public var grabberProjects: [GrabberProject]
    public var dataDir: String
    public var captures: [CaptureInfo]
}
