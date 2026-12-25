import Foundation

public enum CaptureSource: String, Codable, Sendable, Equatable {
    case manual
    case browser
    case clipboard
    case batch
    case grabber

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = CaptureSource(rawValue: raw) ?? .manual
    }
}

public enum StartMode: Codable, Sendable, Equatable, Hashable {
    case now
    case later
    case queue(String)

    enum CodingKeys: String, CodingKey {
        case type, queueId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "later": self = .later
        case "queue":
            let q = try c.decode(String.self, forKey: .queueId)
            self = .queue(q)
        default: self = .now
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .now:
            try c.encode("now", forKey: .type)
        case .later:
            try c.encode("later", forKey: .type)
        case .queue(let queueId):
            try c.encode("queue", forKey: .type)
            try c.encode(queueId, forKey: .queueId)
        }
    }
}

public struct CaptureInfo: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var source: CaptureSource
    public var kind: ItemKind
    public var url: String
    public var finalUrl: String?
    public var fileName: String
    public var size: UInt64?
    public var mime: String?
    public var resumable: Bool?
    public var category: String
    public var saveDir: String
    public var referer: String?
    public var pageUrl: String?
    public var description: String
    public var probing: Bool
    public var probeError: String?
    public var exists: Bool
    public var needsAuth: Bool
    public var already: String?
}

public struct CaptureDecision: Codable, Sendable, Equatable {
    public var id: String
    public var fileName: String?
    public var saveDir: String?
    public var category: String?
    public var description: String?
    public var mode: StartMode
    public var username: String?
    public var password: String?
    public var rememberDir: Bool?
    public var conflict: String?
    public var openWhenFinished: Bool?

    public init(
        id: String,
        fileName: String? = nil,
        saveDir: String? = nil,
        category: String? = nil,
        description: String? = nil,
        mode: StartMode = .now,
        username: String? = nil,
        password: String? = nil,
        rememberDir: Bool? = true,
        conflict: String? = nil,
        openWhenFinished: Bool? = nil
    ) {
        self.id = id
        self.fileName = fileName
        self.saveDir = saveDir
        self.category = category
        self.description = description
        self.mode = mode
        self.username = username
        self.password = password
        self.rememberDir = rememberDir
        self.conflict = conflict
        self.openWhenFinished = openWhenFinished
    }
}

public struct ZipFile: Codable, Sendable, Equatable, Identifiable {
    public var index: UInt32
    public var path: String
    public var size: UInt64
    public var encrypted: Bool
    public var extractable: Bool
    public var id: UInt32 { index }
}

public struct ZipProgress: Codable, Sendable, Equatable {
    public var captureId: String
    public var index: UInt32
    public var done: UInt64
    public var total: UInt64
}

public struct BatchEntry: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var url: String
    public var fileName: String
    public var size: UInt64?
    public var mime: String?
    public var category: String
    public var referer: String?
    public var text: String?
    public var id: String { url }
}

public struct BatchInfo: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var pageUrl: String?
    public var entries: [BatchEntry]
}

public struct BatchDecision: Codable, Sendable, Equatable {
    public var id: String
    public var urls: [String]
    public var saveDir: String?
    public var mode: StartMode
    public var names: [String: String]?

    public init(
        id: String,
        urls: [String],
        saveDir: String? = nil,
        mode: StartMode = .now,
        names: [String: String]? = nil
    ) {
        self.id = id
        self.urls = urls
        self.saveDir = saveDir
        self.mode = mode
        self.names = names
    }
}

public struct SniffedStream: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var url: String
    public var kind: String
    public var mime: String?
    public var size: UInt64?
    public var label: String?
    public var id: String { url }
}

public struct VideoCapture: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var pageUrl: String
    public var title: String?
    public var streams: [SniffedStream]
    public var preselected: String?
}

public struct VideoChoice: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var kind: String // "video" | "audio"
    public var audioLang: String?
    public var label: String
    public var subLabel: String
    public var height: UInt32?
    public var width: UInt32?
    public var fps: Double?
    public var hdr: Bool
    public var dynamicRange: String?
    public var vcodec: String?
    public var acodec: String?
    public var estSize: UInt64?
    public var videoFormatId: String?
    public var audioFormatId: String?
    public var formatId: String?
    public var container: String
    public var audioFormat: String?
    public var audioBitrateKbps: UInt32?
    public var accelerable: Bool

    public init(
        id: String,
        kind: String,
        audioLang: String? = nil,
        label: String,
        subLabel: String,
        height: UInt32? = nil,
        width: UInt32? = nil,
        fps: Double? = nil,
        hdr: Bool = false,
        dynamicRange: String? = nil,
        vcodec: String? = nil,
        acodec: String? = nil,
        estSize: UInt64? = nil,
        videoFormatId: String? = nil,
        audioFormatId: String? = nil,
        formatId: String? = nil,
        container: String = "mp4",
        audioFormat: String? = nil,
        audioBitrateKbps: UInt32? = nil,
        accelerable: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.audioLang = audioLang
        self.label = label
        self.subLabel = subLabel
        self.height = height
        self.width = width
        self.fps = fps
        self.hdr = hdr
        self.dynamicRange = dynamicRange
        self.vcodec = vcodec
        self.acodec = acodec
        self.estSize = estSize
        self.videoFormatId = videoFormatId
        self.audioFormatId = audioFormatId
        self.formatId = formatId
        self.container = container
        self.audioFormat = audioFormat
        self.audioBitrateKbps = audioBitrateKbps
        self.accelerable = accelerable
    }
}

public struct VideoChapter: Codable, Sendable, Equatable, Hashable {
    public var title: String?
    public var startTime: Double
    public var endTime: Double
}

public struct PlaylistEntry: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var url: String
    public var title: String?
    public var duration: Double?
    public var thumbnail: String?
    public var uploader: String?
}

public enum VideoProbe: Codable, Sendable, Equatable {
    case video(VideoInfoPayload)
    case playlist(PlaylistInfoPayload)

    enum CodingKeys: String, CodingKey {
        case kind
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(String.self, forKey: .kind)
        if kind == "playlist" {
            self = .playlist(try PlaylistInfoPayload(from: decoder))
        } else {
            self = .video(try VideoInfoPayload(from: decoder))
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .video(let v): try v.encode(to: encoder)
        case .playlist(let p): try p.encode(to: encoder)
        }
    }
}

public struct VideoInfoPayload: Codable, Sendable, Equatable {
    public var kind: String
    public var id: String
    public var title: String
    public var audioLanguages: [String]?
    public var uploader: String?
    public var channel: String?
    public var duration: Double?
    public var thumbnail: String?
    public var webpageUrl: String?
    public var extractor: String?
    public var isLive: Bool
    public var chapters: [VideoChapter]?
    public var choices: [VideoChoice]
    public var hasDrm: Bool
}

public struct PlaylistInfoPayload: Codable, Sendable, Equatable {
    public var kind: String
    public var id: String?
    public var title: String?
    public var uploader: String?
    public var webpageUrl: String?
    public var extractor: String?
    public var entries: [PlaylistEntry]
}

public struct SponsorBlockOption: Codable, Sendable, Equatable {
    public var mode: String
    public var categories: [String]

    public init(mode: String = "off", categories: [String] = ["sponsor"]) {
        self.mode = mode
        self.categories = categories
    }
}

public struct VideoOutputOptions: Codable, Sendable, Equatable {
    public var container: String?
    public var audioFormat: String?
    public var embedSubtitles: Bool?
    public var subLangs: [String]?
    public var autoSubtitles: Bool?
    public var writeSubtitles: Bool?
    public var subtitleFormat: String?
    public var embedThumbnail: Bool?
    public var embedMetadata: Bool?
    public var embedChapters: Bool?
    public var sponsorblock: SponsorBlockOption?

    public init(
        container: String? = nil,
        audioFormat: String? = nil,
        embedSubtitles: Bool? = nil,
        subLangs: [String]? = nil,
        autoSubtitles: Bool? = nil,
        writeSubtitles: Bool? = nil,
        subtitleFormat: String? = nil,
        embedThumbnail: Bool? = nil,
        embedMetadata: Bool? = nil,
        embedChapters: Bool? = nil,
        sponsorblock: SponsorBlockOption? = nil
    ) {
        self.container = container
        self.audioFormat = audioFormat
        self.embedSubtitles = embedSubtitles
        self.subLangs = subLangs
        self.autoSubtitles = autoSubtitles
        self.writeSubtitles = writeSubtitles
        self.subtitleFormat = subtitleFormat
        self.embedThumbnail = embedThumbnail
        self.embedMetadata = embedMetadata
        self.embedChapters = embedChapters
        self.sponsorblock = sponsorblock
    }
}

public struct VideoDecisionEntry: Codable, Sendable, Equatable {
    public var url: String
    public var title: String?
    public var index: UInt32?

    public init(url: String, title: String? = nil, index: UInt32? = nil) {
        self.url = url
        self.title = title
        self.index = index
    }
}

public struct VideoDecision: Codable, Sendable, Equatable {
    public var captureId: String
    public var pageUrl: String
    public var choice: VideoChoice
    public var options: VideoOutputOptions
    public var saveDir: String?
    public var title: String?
    public var thumbnail: String?
    public var duration: Double?
    public var entries: [VideoDecisionEntry]
    public var mode: StartMode
    public var oneAtATime: Bool?
    public var playlistFolder: Bool?
    public var section: VideoSection?
    public var fileName: String?
    public var conflict: String?
    public var openWhenFinished: Bool?

    public init(
        captureId: String,
        pageUrl: String,
        choice: VideoChoice,
        options: VideoOutputOptions = VideoOutputOptions(),
        saveDir: String? = nil,
        title: String? = nil,
        thumbnail: String? = nil,
        duration: Double? = nil,
        entries: [VideoDecisionEntry],
        mode: StartMode = .now,
        oneAtATime: Bool? = nil,
        playlistFolder: Bool? = nil,
        section: VideoSection? = nil,
        fileName: String? = nil,
        conflict: String? = nil,
        openWhenFinished: Bool? = nil
    ) {
        self.captureId = captureId
        self.pageUrl = pageUrl
        self.choice = choice
        self.options = options
        self.saveDir = saveDir
        self.title = title
        self.thumbnail = thumbnail
        self.duration = duration
        self.entries = entries
        self.mode = mode
        self.oneAtATime = oneAtATime
        self.playlistFolder = playlistFolder
        self.section = section
        self.fileName = fileName
        self.conflict = conflict
        self.openWhenFinished = openWhenFinished
    }
}

public struct TorrentFileEntry: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var index: Int
    public var path: String
    public var size: UInt64
    public var id: Int { index }
}

public struct TorrentMeta: Codable, Sendable, Equatable {
    public var infoHash: String
    public var name: String
    public var totalSize: UInt64
    public var files: [TorrentFileEntry]
}

/// Matches `prism_torrent::TorrentSource`: `{"type": "url", "value": "magnet:..."}` or `{"type": "file", "value": "<base64>"}` / byte array.
public enum TorrentSource: Codable, Sendable, Equatable {
    case url(String)
    case rawJSON(Data)

    enum CodingKeys: String, CodingKey {
        case type, value
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        if type == "url", let val = try? c.decode(String.self, forKey: .value) {
            self = .url(val)
        } else if let strVal = try? c.decode(String.self, forKey: .value) {
            let obj: [String: String] = ["type": type, "value": strVal]
            self = .rawJSON((try? JSONSerialization.data(withJSONObject: obj)) ?? Data())
        } else if let bytesVal = try? c.decode([UInt8].self, forKey: .value) {
            let obj: [String: Any] = ["type": type, "value": bytesVal]
            self = .rawJSON((try? JSONSerialization.data(withJSONObject: obj)) ?? Data())
        } else {
            self = .url("")
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .url(let val):
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode("url", forKey: .type)
            try c.encode(val, forKey: .value)
        case .rawJSON(let data):
            if let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let type = dict["type"] as? String
            {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(type, forKey: .type)
                if let s = dict["value"] as? String {
                    try c.encode(s, forKey: .value)
                } else if let arr = dict["value"] as? [Int] {
                    try c.encode(arr.map { UInt8(clamping: $0) }, forKey: .value)
                }
            }
        }
    }
}

public struct TorrentFilesResponse: Codable, Sendable, Equatable {
    public var meta: TorrentMeta
    public var selected: [Int]
}
