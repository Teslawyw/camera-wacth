import Foundation
import CryptoKit

public struct OBSStatus: Equatable, Sendable {
    public var obsVersion: String
    public var websocketVersion: String
    public var rpcVersion: Int
    public var isRecording: Bool
    public var isStreaming: Bool
    public var recordTimecode: String?
    public var streamTimecode: String?

    public init(
        obsVersion: String,
        websocketVersion: String,
        rpcVersion: Int,
        isRecording: Bool,
        isStreaming: Bool,
        recordTimecode: String? = nil,
        streamTimecode: String? = nil
    ) {
        self.obsVersion = obsVersion
        self.websocketVersion = websocketVersion
        self.rpcVersion = rpcVersion
        self.isRecording = isRecording
        self.isStreaming = isStreaming
        self.recordTimecode = recordTimecode
        self.streamTimecode = streamTimecode
    }

    public var summary: String {
        var pieces = ["OBS \(obsVersion)", "obs-websocket \(websocketVersion)"]
        pieces.append(isRecording ? "录制中" : "未录制")
        pieces.append(isStreaming ? "直播中" : "未直播")
        return pieces.joined(separator: " · ")
    }
}

public enum OBSError: Error, LocalizedError {
    case invalidHost
    case connectionFailed(String)
    case protocolError(String)
    case authenticationRequired
    case authenticationFailed
    case requestFailed(code: Int, comment: String?)
    case timeout

    public var errorDescription: String? {
        switch self {
        case .invalidHost:
            return "OBS 主机或端口无效。例如主机 127.0.0.1、端口 4455。"
        case .connectionFailed(let detail):
            return "无法连接 OBS：\(detail)"
        case .protocolError(let detail):
            return "OBS WebSocket 协议异常：\(detail)"
        case .authenticationRequired:
            return "OBS WebSocket 需要密码认证，请在「集成」中填写 OBS WebSocket 密码。"
        case .authenticationFailed:
            return "OBS WebSocket 认证失败，请检查密码。"
        case .requestFailed(let code, let comment):
            return "OBS 请求失败（\(code)）\(comment.map { "：\($0)" } ?? "")"
        case .timeout:
            return "OBS 连接超时。请确认 OBS 正在运行，并在「工具 › WebSocket 服务器设置」启用了 obs-websocket。"
        }
    }
}

/// Minimal obs-websocket v5 client used by the 0.0.0 integration diagnostic.
/// It reads OBS version plus record/stream active state over local WebSocket.
/// It never changes OBS scenes, recording or streaming state.
public final class OBSWebSocketClient {
    private let url: URL
    private let password: String
    private let timeoutSeconds: TimeInterval
    private let session: URLSession

    public init(
        host: String,
        port: Int,
        password: String = "",
        timeoutSeconds: TimeInterval = 6,
        session: URLSession? = nil
    ) throws {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else {
            throw OBSError.invalidHost
        }
        let hostForURL: String
        if trimmed.contains(":") && !trimmed.hasPrefix("[") {
            hostForURL = "[\(trimmed)]"
        } else {
            hostForURL = trimmed
        }
        guard (1...65535).contains(port),
              let candidate = URL(string: "ws://\(hostForURL):\(port)")
        else { throw OBSError.invalidHost }
        self.url = candidate
        self.password = password
        self.timeoutSeconds = timeoutSeconds
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = timeoutSeconds
            configuration.timeoutIntervalForResource = timeoutSeconds + 2
            self.session = URLSession(configuration: configuration)
        }
    }

    deinit {
        session.invalidateAndCancel()
    }

    /// Performs the v5 Hello / Identify / Identified handshake, then reads
    /// GetVersion, GetRecordStatus and GetStreamStatus. All requests are
    /// read-only.
    public func fetchStatus() async throws -> OBSStatus {
        let task = session.webSocketTask(with: url)
        task.resume()
        defer { task.cancel(with: .goingAway, reason: nil) }

        let hello = try await receiveJSON(task)
        guard int(hello["op"]) == 0, let helloData = hello["d"] as? [String: Any] else {
            throw OBSError.protocolError("未收到 Hello")
        }
        let rpcVersion = int(helloData["rpcVersion"]) ?? 1
        var identify: [String: Any] = ["rpcVersion": rpcVersion, "eventSubscriptions": 0]
        if let authentication = helloData["authentication"] as? [String: Any] {
            let challenge = authentication["challenge"] as? String ?? ""
            let salt = authentication["salt"] as? String ?? ""
            guard !password.isEmpty else { throw OBSError.authenticationRequired }
            identify["authentication"] = Self.authenticationString(
                password: password,
                salt: salt,
                challenge: challenge
            )
        }
        try await sendJSON(task, ["op": 1, "d": identify])

        var identified = false
        for _ in 0..<8 {
            let message = try await receiveJSON(task)
            switch int(message["op"]) {
            case 2:
                identified = true
            case 5:
                continue // Event; not needed for this diagnostic.
            default:
                break
            }
            if identified { break }
        }
        guard identified else { throw OBSError.authenticationFailed }

        let version = try await request(task, type: "GetVersion")
        let record = try await request(task, type: "GetRecordStatus")
        let stream = try await request(task, type: "GetStreamStatus")

        return OBSStatus(
            obsVersion: version["obsVersion"] as? String ?? "未知版本",
            websocketVersion: version["obsWebSocketVersion"] as? String ?? "未知版本",
            rpcVersion: int(version["rpcVersion"]) ?? rpcVersion,
            isRecording: bool(record["outputActive"]),
            isStreaming: bool(stream["outputActive"]),
            recordTimecode: record["outputTimecode"] as? String,
            streamTimecode: stream["outputTimecode"] as? String
        )
    }

    // MARK: - Handshake helper (public for deterministic tests)

    public static func authenticationString(password: String, salt: String, challenge: String) -> String {
        let secretSeed = Data((password + salt).utf8)
        let secret = Data(SHA256.hash(data: secretSeed)).base64EncodedString()
        let authSeed = Data((secret + challenge).utf8)
        return Data(SHA256.hash(data: authSeed)).base64EncodedString()
    }

    // MARK: - Transport

    private func request(_ task: URLSessionWebSocketTask, type: String) async throws -> [String: Any] {
        let requestID = UUID().uuidString
        try await sendJSON(task, [
            "op": 6,
            "d": ["requestType": type, "requestId": requestID]
        ])

        for _ in 0..<24 {
            let message = try await receiveJSON(task)
            guard int(message["op"]) == 7, let data = message["d"] as? [String: Any] else { continue }
            let id = data["requestId"] as? String ?? ""
            guard id == requestID else { continue }
            if let status = data["requestStatus"] as? [String: Any], !bool(status["result"]) {
                throw OBSError.requestFailed(
                    code: int(status["code"]) ?? 0,
                    comment: status["comment"] as? String
                )
            }
            return data["responseData"] as? [String: Any] ?? [:]
        }
        throw OBSError.protocolError("\(type) 没有收到匹配的响应")
    }

    private func sendJSON(_ task: URLSessionWebSocketTask, _ object: [String: Any]) async throws {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8)
        else { throw OBSError.protocolError("无法编码请求") }
        do {
            try await task.send(.string(text))
        } catch {
            throw OBSError.connectionFailed(error.localizedDescription)
        }
    }

    private func receiveJSON(_ task: URLSessionWebSocketTask) async throws -> [String: Any] {
        let message: URLSessionWebSocketTask.Message
        do {
            message = try await withTimeout {
                try await task.receive()
            }
        } catch let error as OBSError {
            throw error
        } catch {
            throw OBSError.connectionFailed(error.localizedDescription)
        }
        let data: Data
        switch message {
        case .string(let text): data = Data(text.utf8)
        case .data(let payload): data = payload
        @unknown default: throw OBSError.protocolError("未知 WebSocket 消息类型")
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OBSError.protocolError("WebSocket 消息不是 JSON 对象")
        }
        return object
    }

    private func withTimeout<T: Sendable>(
        _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        let timeout = UInt64(max(1, timeoutSeconds) * 1_000_000_000)
        return try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(nanoseconds: timeout)
                throw OBSError.timeout
            }
            guard let first = try await group.next() else { throw OBSError.timeout }
            group.cancelAll()
            return first
        }
    }

    private func int(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let value = value as? NSNumber { return value.intValue }
        if let value = value as? Double { return Int(value) }
        return nil
    }

    private func bool(_ value: Any?) -> Bool {
        if let value = value as? Bool { return value }
        if let value = value as? NSNumber { return value.boolValue }
        return false
    }
}
