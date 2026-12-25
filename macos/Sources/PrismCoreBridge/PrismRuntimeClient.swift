import Foundation
import CPrismFFI
import PrismWire

public enum PrismBridgeError: LocalizedError, Sendable {
    case startupFailed(String)
    case runtimeNotRunning
    case rpcFailed(method: String, message: String)
    case decodingFailed(method: String, underlying: String)

    public var errorDescription: String? {
        switch self {
        case .startupFailed(let msg):
            return "Prism 核心启动失败：\(msg)"
        case .runtimeNotRunning:
            return "Prism 核心尚未运行"
        case .rpcFailed(_, let message):
            return message
        case .decodingFailed(let method, let underlying):
            return "数据解析失败 (\(method))：\(underlying)"
        }
    }
}

/// Lock-protected C callback sink & runtime pointer holder shared safely across threads,
/// enabling both async Swift calls and synchronous `applicationWillTerminate` shutdown.
final class PrismCallbackBox: @unchecked Sendable {
    private let lock = NSLock()
    private var nextRequestID: UInt64 = 1
    private var pending: [UInt64: CheckedContinuation<Data, Error>] = [:]
    private let eventContinuation: AsyncStream<CoreEvent>.Continuation
    private let decoder = JSONDecoder()

    var runtimeAddr: UInt = 0
    var retainedSelfAddr: UInt = 0

    init(eventContinuation: AsyncStream<CoreEvent>.Continuation) {
        self.eventContinuation = eventContinuation
    }

    func registerContinuation(_ cont: CheckedContinuation<Data, Error>) -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        let id = nextRequestID
        nextRequestID &+= 1
        pending[id] = cont
        return id
    }

    func complete(requestID: UInt64, ok: Bool, payloadPtr: UnsafePointer<CChar>?, method: String = "") {
        lock.lock()
        let cont = pending.removeValue(forKey: requestID)
        lock.unlock()
        guard let cont else { return }
        if ok {
            if let payloadPtr {
                let len = strlen(payloadPtr)
                cont.resume(returning: Data(bytes: payloadPtr, count: len))
            } else {
                cont.resume(returning: Data())
            }
        } else {
            let msg = payloadPtr.map { String(cString: $0) } ?? ""
            cont.resume(throwing: PrismBridgeError.rpcFailed(method: method, message: msg))
        }
    }

    /// Zero-copy decode directly from the Rust `CString` buffer (valid for the synchronous FFI callback duration).
    func handleEventJSONBuffer(_ ptr: UnsafePointer<CChar>) {
        let len = strlen(ptr)
        let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: ptr), count: len, deallocator: .none)
        if let event = try? decoder.decode(CoreEvent.self, from: data) {
            eventContinuation.yield(event)
        }
    }

    func currentPointers() -> (rt: UInt, box: UInt) {
        lock.lock()
        defer { lock.unlock() }
        return (runtimeAddr, retainedSelfAddr)
    }

    func setPointers(rt: UInt, box: UInt) {
        lock.lock()
        runtimeAddr = rt
        retainedSelfAddr = box
        lock.unlock()
    }

    /// Idempotent synchronous shutdown safe to invoke from `applicationWillTerminate` (`⌘Q`).
    func shutdownSync() {
        lock.lock()
        let rtAddr = runtimeAddr
        let boxAddr = retainedSelfAddr
        let all = pending.values
        runtimeAddr = 0
        retainedSelfAddr = 0
        pending.removeAll()
        lock.unlock()

        for cont in all {
            cont.resume(throwing: PrismBridgeError.runtimeNotRunning)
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

    public init() {
        var cont: AsyncStream<CoreEvent>.Continuation!
        self.events = AsyncStream<CoreEvent>(bufferingPolicy: .unbounded) { c in
            cont = c
        }
        self.callbackBox = PrismCallbackBox(eventContinuation: cont)
    }

    public func start(optionsJSON: String? = nil) throws {
        guard callbackBox.currentPointers().rt == 0 else { return }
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

    public func invokeRaw(method: String, paramsJSON: String? = nil) async throws -> Data {
        let (rtAddr, boxAddr) = callbackBox.currentPointers()
        guard rtAddr != 0, boxAddr != 0 else {
            throw PrismBridgeError.runtimeNotRunning
        }
        let rtPtr = OpaquePointer(bitPattern: rtAddr)!
        let boxPtr = UnsafeMutableRawPointer(bitPattern: boxAddr)!

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            let reqID = callbackBox.registerContinuation(cont)
            method.withCString { cMethod in
                if let paramsJSON {
                    paramsJSON.withCString { cParams in
                        prism_runtime_invoke(rtPtr, reqID, cMethod, cParams, cRpcCallback, boxPtr)
                    }
                } else {
                    prism_runtime_invoke(rtPtr, reqID, cMethod, nil, cRpcCallback, boxPtr)
                }
            }
        }
    }

    public func invoke<T: Decodable & Sendable>(_ method: String, paramsDict: [String: Any]? = nil) async throws -> T {
        let jsonStr: String?
        if let paramsDict {
            let data = try JSONSerialization.data(withJSONObject: paramsDict)
            jsonStr = String(data: data, encoding: .utf8)
        } else {
            jsonStr = nil
        }
        let data = try await invokeRaw(method: method, paramsJSON: jsonStr)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw PrismBridgeError.decodingFailed(method: method, underlying: error.localizedDescription)
        }
    }

    public func invokeEncodable<P: Encodable & Sendable, T: Decodable & Sendable>(
        _ method: String,
        params: P
    ) async throws -> T {
        let encoded = try encoder.encode(params)
        let jsonStr = String(data: encoded, encoding: .utf8)
        let data = try await invokeRaw(method: method, paramsJSON: jsonStr)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw PrismBridgeError.decodingFailed(method: method, underlying: error.localizedDescription)
        }
    }

    public func invokeVoid(_ method: String, paramsDict: [String: Any]? = nil) async throws {
        let jsonStr: String?
        if let paramsDict {
            let data = try JSONSerialization.data(withJSONObject: paramsDict)
            jsonStr = String(data: data, encoding: .utf8)
        } else {
            jsonStr = nil
        }
        _ = try await invokeRaw(method: method, paramsJSON: jsonStr)
    }

    public func invokeVoidEncodable<P: Encodable & Sendable>(_ method: String, params: P) async throws {
        let encoded = try encoder.encode(params)
        let jsonStr = String(data: encoded, encoding: .utf8)
        _ = try await invokeRaw(method: method, paramsJSON: jsonStr)
    }

    public func shutdown() {
        callbackBox.shutdownSync()
    }

    public nonisolated func shutdownSync() {
        callbackBox.shutdownSync()
    }
}
