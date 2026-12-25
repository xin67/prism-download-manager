import Foundation

// MARK: - Site Grabber

public enum GrabberScope: String, Codable, Sendable, Equatable, CaseIterable {
    case sameHost
    case sameDomain
    case subPath
    case any

    public var localizedTitle: String {
        switch self {
        case .sameHost: return "仅同主机 (Host)"
        case .sameDomain: return "同主域名 (含子域)"
        case .subPath: return "仅起始子路径下"
        case .any: return "任意站点 (限深度)"
        }
    }
}

public struct GrabberConfig: Codable, Sendable, Equatable {
    public var startUrl: String
    public var depth: UInt32
    public var scope: GrabberScope
    public var extensions: [String]
    public var includeEmbedded: Bool
    public var filesAnyHost: Bool
    public var maxPages: UInt32
    public var concurrency: UInt32
    public var exclude: [String]
    public var fetchSizes: Bool
    public var userAgent: String
    public var cookies: String

    public init(
        startUrl: String = "",
        depth: UInt32 = 2,
        scope: GrabberScope = .sameHost,
        extensions: [String] = [],
        includeEmbedded: Bool = true,
        filesAnyHost: Bool = true,
        maxPages: UInt32 = 500,
        concurrency: UInt32 = 6,
        exclude: [String] = ["logout", "signout"],
        fetchSizes: Bool = true,
        userAgent: String = "",
        cookies: String = ""
    ) {
        self.startUrl = startUrl
        self.depth = depth
        self.scope = scope
        self.extensions = extensions
        self.includeEmbedded = includeEmbedded
        self.filesAnyHost = filesAnyHost
        self.maxPages = maxPages
        self.concurrency = concurrency
        self.exclude = exclude
        self.fetchSizes = fetchSizes
        self.userAgent = userAgent
        self.cookies = cookies
    }
}

public struct FoundFile: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var url: String
    public var fileName: String
    public var size: UInt64?
    public var mime: String?
    public var referer: String
    public var depth: UInt32
    public var id: String { url }
}

public struct GrabberResultsSnapshot: Codable, Sendable, Equatable {
    public var files: [FoundFile]?
    public var pages: UInt32?
    public var running: Bool?
}

public struct GrabberProject: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var config: GrabberConfig
    public var results: GrabberResultsSnapshot?
    public var createdAt: Int64
    public var updatedAt: Int64

    enum CodingKeys: String, CodingKey {
        case id, name, config, results, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "未命名站点"
        config = (try? c.decode(GrabberConfig.self, forKey: .config)) ?? GrabberConfig()
        results = try? c.decode(GrabberResultsSnapshot.self, forKey: .results)
        createdAt = try c.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

public enum GrabberEvent: Codable, Sendable, Equatable {
    case pageVisited(url: String, depth: UInt32, pages: UInt32, queued: UInt32)
    case fileFound(FoundFile)
    case pageError(url: String, error: String)
    case finished(pages: UInt32, files: UInt32, cancelled: Bool)

    enum CodingKeys: String, CodingKey {
        case type, url, depth, pages, queued, file, error, files, cancelled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "pageVisited":
            self = .pageVisited(
                url: try c.decodeIfPresent(String.self, forKey: .url) ?? "",
                depth: try c.decodeIfPresent(UInt32.self, forKey: .depth) ?? 0,
                pages: try c.decodeIfPresent(UInt32.self, forKey: .pages) ?? 0,
                queued: try c.decodeIfPresent(UInt32.self, forKey: .queued) ?? 0
            )
        case "fileFound":
            self = .fileFound(try c.decode(FoundFile.self, forKey: .file))
        case "pageError":
            self = .pageError(
                url: try c.decodeIfPresent(String.self, forKey: .url) ?? "",
                error: try c.decodeIfPresent(String.self, forKey: .error) ?? ""
            )
        default:
            self = .finished(
                pages: try c.decodeIfPresent(UInt32.self, forKey: .pages) ?? 0,
                files: try c.decodeIfPresent(UInt32.self, forKey: .files) ?? 0,
                cancelled: try c.decodeIfPresent(Bool.self, forKey: .cancelled) ?? false
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .pageVisited(let url, let depth, let pages, let queued):
            try c.encode("pageVisited", forKey: .type)
            try c.encode(url, forKey: .url)
            try c.encode(depth, forKey: .depth)
            try c.encode(pages, forKey: .pages)
            try c.encode(queued, forKey: .queued)
        case .fileFound(let file):
            try c.encode("fileFound", forKey: .type)
            try c.encode(file, forKey: .file)
        case .pageError(let url, let error):
            try c.encode("pageError", forKey: .type)
            try c.encode(url, forKey: .url)
            try c.encode(error, forKey: .error)
        case .finished(let pages, let files, let cancelled):
            try c.encode("finished", forKey: .type)
            try c.encode(pages, forKey: .pages)
            try c.encode(files, forKey: .files)
            try c.encode(cancelled, forKey: .cancelled)
        }
    }
}

// MARK: - Hugging Face

public enum HfKind: String, Codable, Sendable, Equatable {
    case model
    case dataset
}

public struct HfFile: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var path: String
    public var size: UInt64
    public var sha256: String?
    public var id: String { path }

    public init(path: String, size: UInt64, sha256: String? = nil) {
        self.path = path
        self.size = size
        self.sha256 = sha256
    }
}

public struct HfVariant: Codable, Sendable, Equatable, Identifiable {
    public var label: String
    public var files: [String]
    public var size: UInt64
    public var id: String { label }
}

public struct HfSuggestion: Codable, Sendable, Equatable {
    public var variants: [HfVariant]
    public var variant: String?
    public var extras: [String]
    public var files: [String]
}

public struct HfRepo: Codable, Sendable, Equatable {
    public var kind: HfKind
    public var id: String
    public var sha: String
    public var revision: String
    public var gated: Bool
    public var `private`: Bool
    public var downloads: UInt64?
    public var likes: UInt64?
    public var pipelineTag: String?
    public var library: String?
    public var gguf: Bool
    public var files: [HfFile]
    public var path: String?
    public var pageUrl: String
    public var folder: String
    public var suggestion: HfSuggestion
}

public struct HfHit: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var downloads: UInt64?
    public var likes: UInt64?
    public var pipelineTag: String?
    public var gguf: Bool
    public var gated: Bool
}

public struct HfContext: Codable, Sendable, Equatable {
    public var endpoint: String
    public var token: String?
    public var folder: String
    public var lmStudio: String?
}

public struct HfPresent: Codable, Sendable, Equatable {
    public var onDisk: [String]
    public var listed: [String]
}

public struct HfAddRequest: Codable, Sendable, Equatable {
    public var kind: HfKind
    public var id: String
    public var sha: String
    public var files: [HfFile]
    public var folder: String
    public var mode: StartMode?

    public init(
        kind: HfKind,
        id: String,
        sha: String,
        files: [HfFile],
        folder: String,
        mode: StartMode? = nil
    ) {
        self.kind = kind
        self.id = id
        self.sha = sha
        self.files = files
        self.folder = folder
        self.mode = mode
    }
}

// MARK: - Media Tools (FFmpeg Convert / Make Smaller / Pack ZIP)

public enum MediaKind: String, Codable, Sendable, Equatable {
    case image, audio, video, other
}

public enum MediaTarget: String, Codable, Sendable, Equatable, CaseIterable, Identifiable {
    case mp3, m4a, wav, flac, ogg
    case jpg, png, webp
    case mp4, webm, gif

    public var id: String { rawValue }
    public var upperLabel: String { rawValue.uppercased() }
}

public enum MediaQuality: String, Codable, Sendable, Equatable, CaseIterable {
    case standard
    case high

    public var localizedTitle: String {
        switch self {
        case .standard: return "标准均衡"
        case .high: return "高画质 / 高码率"
        }
    }
}

public struct MediaFileInfo: Codable, Sendable, Equatable, Identifiable {
    public var path: String
    public var name: String
    public var size: UInt64
    public var kind: MediaKind
    public var ext: String
    public var width: UInt32?
    public var height: UInt32?
    public var duration: Double?
    public var fps: Double?
    public var videoCodec: String?
    public var audioCodec: String?
    public var videoKbps: UInt32?
    public var audioKbps: UInt32?
    public var hasAudio: Bool
    public var hasAlpha: Bool
    public var hasCover: Bool
    public var pixFmt: String?
    public var tiled: Bool
    public var folder: Bool?
    public var targets: [MediaTarget]
    public var problem: String?
    public var id: String { path }
}

public struct ShrinkPlan: Codable, Sendable, Equatable {
    public var verdict: String
    public var grade: String?
    public var ext: String
    public var estSize: UInt64?
    public var width: UInt32?
    public var height: UInt32?
    public var fps: Double?
    public var videoKbps: UInt32?
    public var audioKbps: UInt32?
}

public enum MediaOp: Codable, Sendable, Equatable {
    case convert(target: MediaTarget, quality: MediaQuality)
    case shrink(targetBytes: UInt64, label: String)
    case zip

    enum CodingKeys: String, CodingKey {
        case type, target, quality, targetBytes, label
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "convert":
            self = .convert(
                target: try c.decode(MediaTarget.self, forKey: .target),
                quality: try c.decodeIfPresent(MediaQuality.self, forKey: .quality) ?? .standard
            )
        case "shrink":
            self = .shrink(
                targetBytes: try c.decode(UInt64.self, forKey: .targetBytes),
                label: try c.decodeIfPresent(String.self, forKey: .label) ?? "smaller"
            )
        default:
            self = .zip
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .convert(let target, let quality):
            try c.encode("convert", forKey: .type)
            try c.encode(target, forKey: .target)
            try c.encode(quality, forKey: .quality)
        case .shrink(let targetBytes, let label):
            try c.encode("shrink", forKey: .type)
            try c.encode(targetBytes, forKey: .targetBytes)
            try c.encode(label, forKey: .label)
        case .zip:
            try c.encode("zip", forKey: .type)
        }
    }
}

public enum MediaJobState: String, Codable, Sendable, Equatable {
    case queued, preparing, running, done, failed, cancelled
}

public struct MediaJob: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var op: MediaOp
    public var inputs: [String]
    public var name: String
    public var output: String?
    public var state: MediaJobState
    public var progress: Double?
    public var retrying: Bool
    public var problem: String?
    public var detail: String?
    public var before: UInt64
    public var after: UInt64?
    public var createdAt: Int64
    public var startedAt: Int64?
    public var finishedAt: Int64?
}

public enum MediaRequest: Codable, Sendable, Equatable {
    case convert(paths: [String], target: MediaTarget, quality: MediaQuality)
    case shrink(paths: [String], targetBytes: UInt64, label: String)
    case zip(paths: [String])

    enum CodingKeys: String, CodingKey {
        case op, paths, target, quality, targetBytes, label
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let op = try c.decode(String.self, forKey: .op)
        let paths = try c.decode([String].self, forKey: .paths)
        switch op {
        case "convert":
            self = .convert(
                paths: paths,
                target: try c.decode(MediaTarget.self, forKey: .target),
                quality: try c.decodeIfPresent(MediaQuality.self, forKey: .quality) ?? .standard
            )
        case "shrink":
            self = .shrink(
                paths: paths,
                targetBytes: try c.decode(UInt64.self, forKey: .targetBytes),
                label: try c.decode(String.self, forKey: .label)
            )
        default:
            self = .zip(paths: paths)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .convert(let paths, let target, let quality):
            try c.encode("convert", forKey: .op)
            try c.encode(paths, forKey: .paths)
            try c.encode(target, forKey: .target)
            try c.encode(quality, forKey: .quality)
        case .shrink(let paths, let targetBytes, let label):
            try c.encode("shrink", forKey: .op)
            try c.encode(paths, forKey: .paths)
            try c.encode(targetBytes, forKey: .targetBytes)
            try c.encode(label, forKey: .label)
        case .zip(let paths):
            try c.encode("zip", forKey: .op)
            try c.encode(paths, forKey: .paths)
        }
    }
}

// MARK: - Integration & External Tools Status

public struct ToolInfo: Codable, Sendable, Equatable {
    public var tool: String?
    public var path: String?
    public var version: String?
    public var source: String
    public var message: String?
}

public struct ToolStatus: Codable, Sendable, Equatable {
    public var ytDlp: ToolInfo?
    public var ffmpeg: ToolInfo?
    public var ffprobe: ToolInfo?
    public var deno: ToolInfo?
}

public struct BrowserIntegrationEntry: Codable, Sendable, Equatable, Identifiable {
    public var browser: String
    public var name: String?
    public var supported: Bool?
    public var note: String?
    public var installed: Bool
    public var registered: Bool
    public var manifestPath: String?
    public var pointsToThisHost: Bool
    public var id: String { browser }
}

public struct IntegrationStatus: Codable, Sendable, Equatable {
    public var hostPath: String?
    public var hostExists: Bool?
    public var extensionId: String?
    public var firefoxExtensionId: String?
    public var browsers: [BrowserIntegrationEntry]
    public var extensionConnected: Bool?
    public var lastSeen: Int64?
    public var extensionVersion: String?
    public var extensionInstallType: String?
    public var extensionOutdated: Bool?
    public var appVersion: String?
}
