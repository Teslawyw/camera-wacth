import Foundation
import Testing
@testable import CameraWacthCore

final class StubURLProtocol: URLProtocol {
    static var handler: ((URLRequest, Data?) throws -> (Int, [String: String], Data))?
    static var captured: [(URLRequest, Data?)] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let body = Self.bodyData(from: request)
        Self.captured.append((request, body))
        do {
            guard let handler = Self.handler else {
                throw URLError(.badServerResponse)
            }
            let (status, headers, data) = try handler(request, body)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: headers
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private static func bodyData(from request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 4096
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: bufferSize)
            if count > 0 { data.append(buffer, count: count) }
            if count <= 0 { break }
        }
        return data
    }
}

@Suite("DeepSeek client", .serialized)
struct DeepSeekClientTests {
    private let client: DeepSeekClient
    private let credentials = DeepSeekCredentials(
        apiKey: "sk-test-not-real",
        baseURL: "https://api.deepseek.com",
        model: "deepseek-chat"
    )
    private let event = DetectionEvent(
        createdAt: Date(timeIntervalSince1970: 1_800_000_000),
        ruleKind: .fpsChange,
        ruleName: "帧率变动",
        severity: .warning,
        channel: "A",
        title: "A 机帧率变化",
        message: "帧率 24.000 → 23.976 fps。",
        previousValue: "24.000",
        currentValue: "23.976"
    )

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        client = DeepSeekClient(session: URLSession(configuration: configuration))
        StubURLProtocol.handler = nil
        StubURLProtocol.captured = []
    }

    private func successEnvelope(_ content: String) -> Data {
        let escaped = content
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        let json = "{\"choices\":[{\"message\":{\"role\":\"assistant\",\"content\":\"\(escaped)\"}}]}"
        return Data(json.utf8)
    }

    @Test func generateReportSendsStructuredFactsAndDecodesAnalysis() async throws {
        let analysis = """
        {"title":"帧率发生变化","executive_summary":"A 机帧率由 24.000 变为 23.976，其余机位正常。","findings":[{"channel":"A","title":"A 机帧率偏差","detail":"请核对机内项目帧率。","severity":"warning","evidence":"24.000 → 23.976"}],"recommendations":["核对机内帧率并确认时间码同步。"]}
        """
        let success = self.successEnvelope
        StubURLProtocol.handler = { request, body in
            #expect(request.url?.absoluteString == "https://api.deepseek.com/chat/completions")
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test-not-real")
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
            let object = try JSONSerialization.jsonObject(with: body ?? Data()) as! [String: Any]
            #expect(object["model"] as? String == "deepseek-chat")
            #expect(object["stream"] as? Bool == false)
            #expect((object["response_format"] as? [String: Any])?["type"] as? String == "json_object")
            let messages = object["messages"] as! [[String: String]]
            #expect(messages.count == 2)
            #expect(messages[0]["content"]?.contains("只输出一个 JSON 对象") ?? false)
            #expect(messages[1]["content"]?.contains("A 机帧率变化") ?? false)
            #expect(messages[1]["content"]?.contains("23.976") ?? false)
            #expect(!(messages[1]["content"]?.lowercased().contains("screenshot") ?? true))
            return (200, ["Content-Type": "application/json"], success(analysis))
        }
        let snapshots = [CameraSnapshot.sample("A")]
        let result = try await client.generateReport(
            credentials: credentials,
            projectName: "测试项目",
            clientName: "客户",
            granularity: .medium,
            events: [event],
            snapshots: snapshots,
            generatedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        #expect(result.title == "帧率发生变化")
        #expect(result.findings.count == 1)
        #expect(result.findings.first?.channel == "A")
        #expect(result.findings.first?.severity == .warning)
        #expect(result.recommendations == ["核对机内帧率并确认时间码同步。"])
        #expect(StubURLProtocol.captured.count == 1)
    }

    @Test func granularityChangesPromptInstructionAndTokenBudget() async throws {
        let success = self.successEnvelope
        for granularity in Granularity.allCases {
            var capturedBody: Data?
            StubURLProtocol.captured = []
            StubURLProtocol.handler = { _, body in
                capturedBody = body
                return (200, ["Content-Type": "application/json"], success(#"{"title":"T","executive_summary":"摘要","findings":[],"recommendations":[]}"#))
            }
            _ = try await client.generateReport(
                credentials: credentials,
                projectName: "P",
                clientName: "",
                granularity: granularity,
                events: [event],
                snapshots: []
            )
            let body = try #require(capturedBody)
            let object = try JSONSerialization.jsonObject(with: body) as! [String: Any]
            #expect(object["max_tokens"] as? Int == granularity.maxTokens)
            let messages = object["messages"] as! [[String: String]]
            let instruction: String
            switch granularity {
            case .low: instruction = "低精度"
            case .medium: instruction = "中精度"
            case .high: instruction = "高精度"
            }
            #expect(messages[0]["content"]?.contains(instruction) ?? false)
        }
    }

    @Test func serverErrorSurfacesSafeMessage() async {
        StubURLProtocol.handler = { _, _ in
            (401, ["Content-Type": "application/json"], Data(#"{"error":{"message":"Authentication Fails"}}"#.utf8))
        }
        do {
            _ = try await client.generateReport(
                credentials: credentials,
                projectName: "P",
                clientName: "",
                granularity: .low,
                events: [],
                snapshots: []
            )
            Issue.record("Expected HTTP error")
        } catch let error as DeepSeekError {
            #expect(error == .httpError(401, "Authentication Fails"))
            #expect(error.localizedDescription.contains("DeepSeek HTTP 401"))
            #expect(!error.localizedDescription.contains("sk-test-not-real"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func invalidAnalysisReportsPreview() {
        do {
            _ = try DeepSeekClient.decodeAnalysis("这不是 JSON")
            Issue.record("Expected invalidAnalysis")
        } catch let error as DeepSeekError {
            if case .invalidAnalysis = error {} else { Issue.record("Unexpected error: \(error)") }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        do {
            _ = try DeepSeekClient.decodeAnalysis(#"{"title":"T"}"#)
            Issue.record("Expected invalidAnalysis for missing summary")
        } catch let error as DeepSeekError {
            if case .invalidAnalysis = error {} else { Issue.record("Unexpected error: \(error)") }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func decodeAnalysisAcceptsCodeFencesAndMissingOptionals() throws {
        let text = """
        ```json
        {"title":"简报","executive_summary":"摘要","findings":[{"title":"发现","detail":"细节","severity":"critical"}],"recommendations":["动作"]}
        ```
        """
        let result = try DeepSeekClient.decodeAnalysis(text)
        #expect(result.title == "简报")
        #expect(result.findings.first?.severity == .critical)
        #expect(result.findings.first?.channel == nil)
    }

    @Test func missingAPIKeyFailsBeforeAnyNetworkCall() async {
        StubURLProtocol.handler = { _, _ in Issue.record("Network should not be called"); return (500, [:], Data()) }
        do {
            _ = try await client.generateReport(
                credentials: DeepSeekCredentials(apiKey: " ", baseURL: "https://api.deepseek.com", model: "deepseek-chat"),
                projectName: "P",
                clientName: "",
                granularity: .medium,
                events: [],
                snapshots: []
            )
            Issue.record("Expected missing key")
        } catch let error as DeepSeekError {
            #expect(error == .missingAPIKey)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        #expect(StubURLProtocol.captured.isEmpty)
    }

    @Test func connectionCheckUsesModelsEndpoint() async throws {
        StubURLProtocol.handler = { request, _ in
            #expect(request.url?.absoluteString == "https://api.deepseek.com/v1/models")
            #expect(request.httpMethod == "GET")
            return (200, ["Content-Type": "application/json"], Data(#"{"object":"list","data":[{"id":"deepseek-chat"},{"id":"deepseek-reasoner"}]}"#.utf8))
        }
        let models = try await client.testConnection(
            credentials: DeepSeekCredentials(apiKey: "sk-test", baseURL: "https://api.deepseek.com/v1/", model: "deepseek-chat")
        )
        #expect(models == ["deepseek-chat", "deepseek-reasoner"])
    }
}
