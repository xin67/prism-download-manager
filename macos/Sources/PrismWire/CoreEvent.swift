import Foundation

public enum CoreEvent: Decodable, Sendable, Equatable {
    case itemsAdded([DownloadItem])
    case itemUpdated(DownloadItem)
    case itemsRemoved([String])
    case progress([ProgressSnapshot])
    case queuesChanged([Queue])
    case categoriesChanged([DownloadCategory])
    case settingsChanged(PrismSettings)
    case captureRequested(CaptureInfo)
    case captureUpdated(CaptureInfo)
    case zipProgress(ZipProgress)
    case batchRequested(BatchInfo)
    case videoRequested(VideoCapture)
    case completed(DownloadItem)
    case failed(DownloadItem)
    case openFile(id: String, path: String)
    case queueFinished(queueId: String, name: String)
    case postActionPending(action: PostAction, seconds: UInt32)
    case whenDoneChanged(PostAction)
    case playSound(kind: String)
    case notify(title: String, body: String)
    case leftToBrowser(host: String)
    case openTorrent(source: String)
    case openModel(source: String)
    case clipboardUrls([String])
    case grabber(projectId: String, event: GrabberEvent)
    case toolsProgress(tool: String, downloaded: UInt64, total: UInt64?)
    case mediaJob(MediaJob)
    case showMain
    case exitRequested
    case unknown(String)

    enum CodingKeys: String, CodingKey {
        case type, payload
    }

    private struct OpenFilePayload: Decodable {
        let id: String
        let path: String
    }

    private struct QueueFinishedPayload: Decodable {
        let queue_id: String
        let name: String
    }

    private struct PostActionPendingPayload: Decodable {
        let action: PostAction
        let seconds: UInt32
    }

    private struct KindPayload: Decodable {
        let kind: String
    }

    private struct NotifyPayload: Decodable {
        let title: String
        let body: String
    }

    private struct HostPayload: Decodable {
        let host: String
    }

    private struct SourcePayload: Decodable {
        let source: String
    }

    private struct GrabberPayload: Decodable {
        let project_id: String
        let event: GrabberEvent
    }

    private struct ToolsProgressPayload: Decodable {
        let tool: String
        let downloaded: UInt64
        let total: UInt64?
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "itemsAdded":
            self = .itemsAdded(try c.decode([DownloadItem].self, forKey: .payload))
        case "itemUpdated":
            self = .itemUpdated(try c.decode(DownloadItem.self, forKey: .payload))
        case "itemsRemoved":
            self = .itemsRemoved(try c.decode([String].self, forKey: .payload))
        case "progress":
            self = .progress(try c.decode([ProgressSnapshot].self, forKey: .payload))
        case "queuesChanged":
            self = .queuesChanged(try c.decode([Queue].self, forKey: .payload))
        case "categoriesChanged":
            self = .categoriesChanged(try c.decode([DownloadCategory].self, forKey: .payload))
        case "settingsChanged":
            self = .settingsChanged(try c.decode(PrismSettings.self, forKey: .payload))
        case "captureRequested":
            self = .captureRequested(try c.decode(CaptureInfo.self, forKey: .payload))
        case "captureUpdated":
            self = .captureUpdated(try c.decode(CaptureInfo.self, forKey: .payload))
        case "zipProgress":
            self = .zipProgress(try c.decode(ZipProgress.self, forKey: .payload))
        case "batchRequested":
            self = .batchRequested(try c.decode(BatchInfo.self, forKey: .payload))
        case "videoRequested":
            self = .videoRequested(try c.decode(VideoCapture.self, forKey: .payload))
        case "completed":
            self = .completed(try c.decode(DownloadItem.self, forKey: .payload))
        case "failed":
            self = .failed(try c.decode(DownloadItem.self, forKey: .payload))
        case "openFile":
            let p = try c.decode(OpenFilePayload.self, forKey: .payload)
            self = .openFile(id: p.id, path: p.path)
        case "queueFinished":
            let p = try c.decode(QueueFinishedPayload.self, forKey: .payload)
            self = .queueFinished(queueId: p.queue_id, name: p.name)
        case "postActionPending":
            let p = try c.decode(PostActionPendingPayload.self, forKey: .payload)
            self = .postActionPending(action: p.action, seconds: p.seconds)
        case "whenDoneChanged":
            self = .whenDoneChanged(try c.decode(PostAction.self, forKey: .payload))
        case "playSound":
            let p = try c.decode(KindPayload.self, forKey: .payload)
            self = .playSound(kind: p.kind)
        case "notify":
            let p = try c.decode(NotifyPayload.self, forKey: .payload)
            self = .notify(title: p.title, body: p.body)
        case "leftToBrowser":
            let p = try c.decode(HostPayload.self, forKey: .payload)
            self = .leftToBrowser(host: p.host)
        case "openTorrent":
            let p = try c.decode(SourcePayload.self, forKey: .payload)
            self = .openTorrent(source: p.source)
        case "openModel":
            let p = try c.decode(SourcePayload.self, forKey: .payload)
            self = .openModel(source: p.source)
        case "clipboardUrls":
            self = .clipboardUrls(try c.decode([String].self, forKey: .payload))
        case "grabber":
            let p = try c.decode(GrabberPayload.self, forKey: .payload)
            self = .grabber(projectId: p.project_id, event: p.event)
        case "toolsProgress":
            let p = try c.decode(ToolsProgressPayload.self, forKey: .payload)
            self = .toolsProgress(tool: p.tool, downloaded: p.downloaded, total: p.total)
        case "mediaJob":
            self = .mediaJob(try c.decode(MediaJob.self, forKey: .payload))
        case "showMain":
            self = .showMain
        case "exitRequested":
            self = .exitRequested
        default:
            self = .unknown(type)
        }
    }
}
