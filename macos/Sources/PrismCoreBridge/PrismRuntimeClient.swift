import Foundation
import OSLog
import CPrismFFI
import PrismWire

private let bridgeLogger = Logger(subsystem: "dev.prism.manager", category: "CoreBridge")

public enum PrismBridgeError: LocalizedError, Sendable {
    case startupFailed(String)
    case runtimeNotRunning
    case rpcFailed(method: String, message: String)
    case rpcTimedOut(method: String, seconds: Int)
    case decodingFailed(method: String, underlying: String)

    public var errorDescription: String? {
        switch self {
        case .startupFailed(let msg):
            return "Prism 核心启动失败：\(msg)"
        case .runtimeNotRunning:
            return "Prism 核心尚未运行"
        case .rpcFailed(_, let message):
            return message
        case .rpcTimedOut(let method, let seconds):
            return "核心操作超时 (\(method), >\(seconds)s)"
        case .decodingFailed(let method, let underlying):
            return "数据解析失败 (\(method))：\(underlying)"
        }
    }
}

/// Race-free single-request cancellation coordinator linking Swift Task cancellation and timeout
/// with the `requestID` assigned inside `withCheckedThrowingContinuation`.
private final class RequestSlot: @unchecked Sendable {
    private let lock = NSLock()
    private var requestID: UInt64?
    private var cancelledError: Error?

    /// Stores `id` if not already cancelled; returns the pending cancellation error if cancellation won the race.
    func bind(_ id: UInt64) -> Error? {
        lock.lock()
        defer { lock.unlock() }
        if let err = cancelledError {
            return err
        }
        requestID = id
        return nil
    }

    /// Cancels the request immediately if bound, or records the cancellation error if not yet bound.
    func cancel(error: Error, box: PrismCallbackBox) {
        lock.lock()
        if cancelledError == nil {
            cancelledError = error
        }
        let id = requestID
        lock.unlock()
        if let id {
            box.failRequest(requestID: id, error: error)
        }
    }
}

/// Condition-protected C callback sink & runtime pointer holder shared safely across threads.
/// Serializes `prism_runtime_invoke` against `prism_runtime_shutdown` via `inFlightInvokes` so
/// shutdown can never free `PrismRuntime` while an invoke call holds its raw pointer, nor release
/// `PrismCallbackBox` before Rust's `CallbackGate` has drained all active callbacks.
final class PrismCallbackBox: @unchecked Sendable {
    private let condition = NSCondition()
    private var nextRequestID: UInt64 = 1
    private var pending: [UInt64: (continuation: CheckedContinuation<Data, Error>, method: String)] = [:]
    private let eventContinuation: AsyncStream<CoreEvent>.Continuation
    private let decoder = JSONDecoder()

    private var runtimeAddr: UInt = 0
    private var retainedSelfAddr: UInt = 0
    private var isShuttingDown = false
    private var inFlightInvokes = 0

    init(eventContinuation: AsyncStream<CoreEvent>.Continuation) {
        self.eventContinuation = eventContinuation
    }

    func hasRunningRuntime() -> Bool {
        condition.lock()
        defer { condition.unlock() }
        return runtimeAddr != 0 && !isShuttingDown
    }

    func setPointers(rt: UInt, box: UInt) {
        condition.lock()
        isShuttingDown = false
        runtimeAddr = rt
        retainedSelfAddr = box
        condition.unlock()
    }

    /// Acquires a guarded invocation lease on the live runtime pointer, registering the continuation atomically.
    /// Caller MUST call `endInvoke()` in a `defer` block whenever this returns non-nil.
    func beginInvoke(
        continuation: CheckedContinuation<Data, Error>,
        method: String
    ) -> (rt: OpaquePointer, box: UnsafeMutableRawPointer, requestID: UInt64)? {
        condition.lock()
        guard runtimeAddr != 0,
              retainedSelfAddr != 0,
              !isShuttingDown,
              let rtPtr = OpaquePointer(bitPattern: runtimeAddr),
              let boxPtr = UnsafeMutableRawPointer(bitPattern: retainedSelfAddr)
        else {
            condition.unlock()
            return nil
        }
        let id = nextRequestID
        nextRequestID &+= 1
        pending[id] = (continuation, method)
        inFlightInvokes += 1
        condition.unlock()
        return (rtPtr, boxPtr, id)
    }

    func endInvoke() {
        condition.lock()
        inFlightInvokes = max(0, inFlightInvokes - 1)
        if inFlightInvokes == 0 && isShuttingDown {
            condition.broadcast()
        }
        condition.unlock()
    }

    func failRequest(requestID: UInt64, error: Error) {
        condition.lock()
        let entry = pending.removeValue(forKey: requestID)
        condition.unlock()
        entry?.continuation.resume(throwing: error)
    }

    func complete(requestID: UInt64, ok: Bool, payloadPtr: UnsafePointer<CChar>?) {
        condition.lock()
        let entry = pending.removeValue(forKey: requestID)
        condition.unlock()
        guard let entry else { return }
        if ok {
            if let payloadPtr {
                let len = strlen(payloadPtr)
                entry.continuation.resume(returning: Data(bytes: payloadPtr, count: len))
            } else {
                entry.continuation.resume(returning: Data())
            }
        } else {
            let msg = payloadPtr.map { String(cString: $0) } ?? ""
            entry.continuation.resume(
                throwing: PrismBridgeError.rpcFailed(method: entry.method, message: msg)
            )
        }
    }

    /// Zero-copy decode directly from the Rust `CString` buffer (valid for the synchronous FFI callback duration).
    func handleEventJSONBuffer(_ ptr: UnsafePointer<CChar>) {
        condition.lock()
        let stopping = isShuttingDown
        condition.unlock()
        guard !stopping else { return }

        let len = strlen(ptr)
        let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: ptr), count: len, deallocator: .none)
        do {
            let event = try decoder.decode(CoreEvent.self, from: data)
            eventContinuation.yield(event)
        } catch {
            let previewLen = min(len, 180)
            let preview = String(decoding: data.prefix(previewLen), as: UTF8.self)
            bridgeLogger.error(
                "CoreEvent JSON decode failed: \(error.localizedDescription, privacy: .public) | preview=\(preview, privacy: .public)"
            )
        }
    }

    /// Idempotent synchronous shutdown safe to invoke from `applicationWillTerminate` or background detach task.
    /// Waits for any in-flight `prism_runtime_invoke` FFI call to return before calling `prism_runtime_shutdown`,
    /// then releases `retainedSelfAddr` only after Rust's `CallbackGate` guarantees zero callbacks remain.
    func shutdownSync() {
        condition.lock()
        if runtimeAddr == 0 && retainedSelfAddr == 0 && pending.isEmpty {
            isShuttingDown = true
            condition.unlock()
            return
        }
        isShuttingDown = true
        let rtAddr = runtimeAddr
        let boxAddr = retainedSelfAddr
        let all = Array(pending.values)
        runtimeAddr = 0
        retainedSelfAddr = 0
        pending.removeAll()
        while inFlightInvokes > 0 {
            condition.wait()
        }
        condition.unlock()

        for entry in all {
            entry.continuation.resume(throwing: PrismBridgeError.runtimeNotRunning)
        }
        eventContinuation.finish()

        if let rtPtr = OpaquePointer(bitPattern: rtAddr) {
            prism_runtime_shutdown(rtPtr)
        }
        if let boxPtr = UnsafeRawPointer(bitPattern: boxAddr) {
            Unmanaged<PrismCallbackBox>.fromOpaque(boxPtr).release()
        }
    }
}

private let cEventCallback: PrismEventCallback = { ctx, eventJSONPtr in
    guard let ctx, let eventJSONPtr else { return }
    let box = Unmanaged<PrismCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
    box.handleEventJSONBuffer(eventJSONPtr)
}

private let cRpcCallback: PrismRpcCallback = { ctx, requestID, ok, payloadPtr in
    guard let ctx else { return }
    let box = Unmanaged<PrismCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
    box.complete(requestID: requestID, ok: ok, payloadPtr: payloadPtr)
}

/// Thread-safe Swift 6 Actor wrapping the in-process Rust `PrismRuntime`.
public actor PrismRuntimeClient {
    private nonisolated let callbackBox: PrismCallbackBox
    public nonisolated let events: AsyncStream<CoreEvent>
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    /// Long-running network/probe/media/archive RPC methods that legitimately take >25s.
    private static let longRunningMethods: Set<String> = [
        "probe_video",
        "inspect_torrent",
        "read_torrent",
        "torrent_files",
        "hf_repo",
        "hf_search",
        "hf_present",
        "media_inspect",
        "media_plan",
        "zip_contents",
        "extract_zip_file",
        "ensure_tools",
        "update_ytdlp",
        "add_url",
        "add_urls",
        "expand_pattern",
        "extract_archive",
        "repair_integration",
    ]

    public init() {
        var cont: AsyncStream<CoreEvent>.Continuation!
        self.events = AsyncStream<CoreEvent>(bufferingPolicy: .unbounded) { c in
            cont = c
        }
        self.callbackBox = PrismCallbackBox(eventContinuation: cont)
    }

    public func start(optionsJSON: String? = nil) throws {
        guard !callbackBox.hasRunningRuntime() else { return }
        let unmanaged = Unmanaged.passRetained(callbackBox)
        let boxPtr = unmanaged.toOpaque()

        var errPtr: UnsafeMutablePointer<CChar>? = nil
        let rtPtr: OpaquePointer?
        if let optionsJSON {
            rtPtr = optionsJSON.withCString { cOpts in
                prism_runtime_start(cOpts, cEventCallback, boxPtr, &errPtr)
            }
        } else {
            rtPtr = prism_runtime_start(nil, cEventCallback, boxPtr, &errPtr)
        }

        if let rtPtr {
            callbackBox.setPointers(
                rt: UInt(bitPattern: UnsafeRawPointer(rtPtr)),
                box: UInt(bitPattern: boxPtr)
            )
        } else {
            unmanaged.release()
            let message: String
            if let errPtr {
                message = String(cString: errPtr)
                prism_string_free(errPtr)
            } else {
                message = "未知初始化错误"
            }
            throw PrismBridgeError.startupFailed(message)
        }
    }

    private static func defaultTimeoutSeconds(for method: String) -> Int {
        longRunningMethods.contains(method) ? 120 : 25
    }

    public func invokeRaw(
        method: String,
        paramsJSON: String? = nil,
        timeoutSeconds: Int? = nil
    ) async throws -> Data {
        try Task.checkCancellation()
        let timeoutSec = max(1, timeoutSeconds ?? Self.defaultTimeoutSeconds(for: method))
        let slot = RequestSlot()
        let box = callbackBox

        let timeoutTask = Task {
            try? await Task.sleep(for: .seconds(timeoutSec))
            guard !Task.isCancelled else { return }
            slot.cancel(
                error: PrismBridgeError.rpcTimedOut(method: method, seconds: timeoutSec),
                box: box
            )
        }
        defer { timeoutTask.cancel() }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
                guard let lease = box.beginInvoke(continuation: cont, method: method) else {
                    cont.resume(throwing: PrismBridgeError.runtimeNotRunning)
                    return
                }
                defer { box.endInvoke() }

                if let preCancelErr = slot.bind(lease.requestID) {
                    box.failRequest(requestID: lease.requestID, error: preCancelErr)
                    return
                }

                method.withCString { cMethod in
                    if let paramsJSON {
                        paramsJSON.withCString { cParams in
                            prism_runtime_invoke(
                                lease.rt,
                                lease.requestID,
                                cMethod,
                                cParams,
                                cRpcCallback,
                                lease.box
                            )
                        }
                    } else {
                        prism_runtime_invoke(
                            lease.rt,
                            lease.requestID,
                            cMethod,
                            nil,
                            cRpcCallback,
                            lease.box
                        )
                    }
                }
            }
        } onCancel: {
            slot.cancel(error: CancellationError(), box: box)
        }
    }

    public func invoke<T: Decodable & Sendable>(
        _ method: String,
        paramsDict: [String: Any]? = nil,
        timeoutSeconds: Int? = nil
    ) async throws -> T {
        let jsonStr: String?
        if let paramsDict {
            let data = try JSONSerialization.data(withJSONObject: paramsDict)
            jsonStr = String(data: data, encoding: .utf8)
        } else {
            jsonStr = nil
        }
        let data = try await invokeRaw(method: method, paramsJSON: jsonStr, timeoutSeconds: timeoutSeconds)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw PrismBridgeError.decodingFailed(method: method, underlying: error.localizedDescription)
        }
    }

    public func invokeEncodable<P: Encodable & Sendable, T: Decodable & Sendable>(
        _ method: String,
        params: P,
        timeoutSeconds: Int? = nil
    ) async throws -> T {
        let encoded = try encoder.encode(params)
        let jsonStr = String(data: encoded, encoding: .utf8)
        let data = try await invokeRaw(method: method, paramsJSON: jsonStr, timeoutSeconds: timeoutSeconds)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw PrismBridgeError.decodingFailed(method: method, underlying: error.localizedDescription)
        }
    }

    public func invokeVoid(
        _ method: String,
        paramsDict: [String: Any]? = nil,
        timeoutSeconds: Int? = nil
    ) async throws {
        let jsonStr: String?
        if let paramsDict {
            let data = try JSONSerialization.data(withJSONObject: paramsDict)
            jsonStr = String(data: data, encoding: .utf8)
        } else {
            jsonStr = nil
        }
        _ = try await invokeRaw(method: method, paramsJSON: jsonStr, timeoutSeconds: timeoutSeconds)
    }

    public func invokeVoidEncodable<P: Encodable & Sendable>(
        _ method: String,
        params: P,
        timeoutSeconds: Int? = nil
    ) async throws {
        let encoded = try encoder.encode(params)
        let jsonStr = String(data: encoded, encoding: .utf8)
        _ = try await invokeRaw(method: method, paramsJSON: jsonStr, timeoutSeconds: timeoutSeconds)
    }

    /// Runs graceful download checkpointing & runtime teardown off the MainActor so `⌘Q` never freezes the UI.
    public nonisolated func shutdownAsync() async {
        let box = callbackBox
        await Task.detached(priority: .userInitiated) {
            box.shutdownSync()
        }.value
    }

    public func shutdown() {
        callbackBox.shutdownSync()
    }

    public nonisolated func shutdownSync() {
        callbackBox.shutdownSync()
    }
}
