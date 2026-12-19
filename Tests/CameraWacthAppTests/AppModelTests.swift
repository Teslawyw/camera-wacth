import Foundation
import Testing
@testable import CameraWacth
@testable import CameraWacthCore

final class AppTestURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let (status, data) = try Self.handler?(request) ?? (500, Data())
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@Suite("AppModel integration", .serialized)
@MainActor
struct AppModelTests {
    private func makeModel() -> (AppModel, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CameraWacthAppTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = AppStore(directoryURL: directory)
        let keychain = KeychainStore(
            service: "com.camerawacth.tests.\(UUID().uuidString)",
            account: "deepseek-api-key"
        )
        let model = AppModel(store: store, keychain: keychain, backgroundRuntimeEnabled: false)
        return (model, directory)
    }

    private func sample(for project: Project, mutating: (inout [CameraSnapshot]) -> Void = { _ in }) -> MonitorSample {
        var snapshots = project.sortedSpecs.compactMap { project.snapshots[$0.channel] }
        mutating(&snapshots)
        return MonitorSample(
            projectID: project.id,
            snapshots: snapshots,
            source: .simulator,
            capturedAt: Date(),
            screenshotPNG: nil,
            captureDescription: "test"
        )
    }

    @Test func twoPollConfirmationThenCardDropCreatesLocalReport() throws {
        let (model, directory) = makeModel()
        defer { try? FileManager.default.removeItem(at: directory) }
        var project = try #require(model.activeProject)

        // Seeded panels have never been sampled: first valid reading is the
        // silent baseline.
        model.receiveSample(sample(for: project))
        project = try #require(model.activeProject)
        #expect(project.baselineEstablished)
        #expect(model.activeProject?.reports.isEmpty == true)

        // One poll with A at 0:30 is only a candidate, not a report.
        model.receiveSample(sample(for: project) { snapshots in
            if let index = snapshots.firstIndex(where: { $0.channel == "A" }) {
                snapshots[index].remainingMinutes = 30
            }
        })
        #expect(model.activeProject?.reports.isEmpty == true)
        #expect(model.pendingCandidateText?.contains("1/2") == true)
        #expect(model.activeProject?.snapshots["A"]?.remainingMinutes == 40)

        // The second matching poll commits the reading. With no DeepSeek key,
        // the local deterministic report is immediate and clearly labelled.
        model.receiveSample(sample(for: model.activeProject!) { snapshots in
            if let index = snapshots.firstIndex(where: { $0.channel == "A" }) {
                snapshots[index].remainingMinutes = 30
            }
        })
        let updated = try #require(model.activeProject)
        #expect(updated.snapshots["A"]?.remainingMinutes == 30)
        #expect(updated.baselines["A"]?.lastRemainingNotifiedMin == 30)
        let report = try #require(updated.reports.first)
        #expect(report.provider == .localFallback)
        #expect(report.status == .ready)
        #expect(report.errorMessage?.contains("API Key") == true)
        #expect(report.eventIDs.count == 1)
        #expect(updated.events.last?.ruleKind == .cardDrop)
        #expect(report.evidenceSnapshots.first(where: { $0.channel == "A" })?.remainingMinutes == 30)
        #expect(model.pendingCandidateText == nil)
        #expect(updated.reports.first?.isRead == false)
    }

    @Test func manualReportAndRulesCRUDWorkLocally() throws {
        let (model, directory) = makeModel()
        defer { try? FileManager.default.removeItem(at: directory) }
        model.receiveSample(sample(for: try #require(model.activeProject)))
        model.createManualReport()
        let report = try #require(model.activeProject?.reports.first)
        #expect(report.title.contains("巡检"))
        #expect(report.eventIDs.isEmpty)
        #expect(report.granularity == model.state.settings.reportGranularity)
        #expect(model.selectedReportID == report.id)
        #expect(report.isRead == false)

        let before = model.activeProject?.rules.count ?? 0
        let newID = model.addRule(
            kind: .lowCard,
            name: "自定义低卡",
            threshold: 22,
            severity: .warning,
            scopeChannel: "B",
            cooldownSeconds: 120
        )
        let newRule = try #require(newID.flatMap { model.rule(id: $0) })
        #expect(newRule.isBuiltIn == false)
        #expect(newRule.scopeChannel == "B")
        #expect(model.activeProject?.rules.count == before + 1)

        model.setRuleEnabled(newRule.id, enabled: false)
        #expect(model.rule(id: newRule.id)?.enabled == false)
        model.deleteRule(id: newRule.id)
        #expect(model.rule(id: newRule.id) == nil)
        #expect(model.activeProject?.rules.count == before)

        // Built-in rules are protected from deletion.
        let builtIn = try #require(model.activeProject?.rules.first)
        model.deleteRule(id: builtIn.id)
        #expect(model.rule(id: builtIn.id) != nil)
    }

    @Test func cameraRosterCanBeManuallyChangedAndRestored() throws {
        let (model, directory) = makeModel()
        defer { try? FileManager.default.removeItem(at: directory) }
        model.receiveSample(sample(for: try #require(model.activeProject)))
        let spec = try #require(model.activeProject?.spec(for: "D"))
        model.removeCamera(id: spec.id)
        #expect(model.activeProject?.spec(for: "D") == nil)
        #expect(model.activeProject?.ignoredChannels.contains("D") == true)
        #expect(model.activeProject?.snapshots["D"] == nil)

        let added = model.addCamera(
            channel: "d",
            name: "D 机 · 重新添加",
            model: "Sony VENICE 2",
            expectedFPS: 25,
            expectedFormat: "6K Open Gate",
            notes: "手动登记"
        )
        #expect(added)
        #expect(model.activeProject?.spec(for: "D")?.name == "D 机 · 重新添加")
        #expect(model.activeProject?.ignoredChannels.contains("D") == false)
        #expect(model.activeProject?.spec(for: "D")?.expectedFPS == 25)

        // Duplicate or invalid channels are rejected without altering the roster.
        #expect(model.addCamera(channel: "D", name: "duplicate", model: "", expectedFPS: nil, expectedFormat: nil, notes: "") == false)
        #expect(model.addCamera(channel: "Z", name: "bad", model: "", expectedFPS: nil, expectedFormat: nil, notes: "") == false)
    }

    @Test func projectCreationIsIsolatedAndCanBecomeActive() throws {
        let (model, directory) = makeModel()
        defer { try? FileManager.default.removeItem(at: directory) }
        let firstID = try #require(model.activeProjectID)
        let newID = model.addProject(name: "夜景 · Day 2", client: "客户 B", notes: "", prefillCameras: true)
        #expect(newID != firstID)
        #expect(model.activeProjectID == newID)
        #expect(model.activeProject?.name == "夜景 · Day 2")
        #expect(model.activeProject?.cameraSpecs.count == 4)
        #expect(model.activeProject?.rules.count == 8)
        #expect(model.activeProject?.reports.isEmpty == true)
        #expect(model.state.projects.count == 2)

        model.activateProject(firstID)
        #expect(model.activeProjectID == firstID)
        model.deleteProject(newID)
        #expect(model.state.projects.count == 1)

        // The last project cannot be deleted.
        model.deleteProject(firstID)
        #expect(model.state.projects.count == 1)
    }

    @Test func simulatorSceneProducesConfirmedEventAndLocalReport() async throws {
        let (model, directory) = makeModel()
        defer {
            model.stopMonitoring()
            try? FileManager.default.removeItem(at: directory)
        }
        model.setMonitorSource(.simulator)
        model.startMonitoring()
        try await waitUntil(timeout: 8) { model.activeProject?.baselineEstablished == true }
        #expect(model.isMonitoring)

        model.simulate(.cardDrop)
        try await waitUntil(timeout: 8) { (model.activeProject?.reports.count ?? 0) > 0 }
        let project = try #require(model.activeProject)
        #expect(project.snapshots["A"]?.remainingMinutes == 30)
        #expect(project.events.contains { $0.ruleKind == .cardDrop && $0.channel == "A" })
        let report = try #require(project.reports.first)
        #expect(report.provider == .localFallback)
        #expect(report.status == .ready)
        #expect(model.generatingReportIDs.isEmpty)
    }

    @Test func deepSeekOrchestrationUpdatesReportAndFallsBackOnFailure() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CameraWacthAppTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AppTestURLProtocol.self]
        let client = DeepSeekClient(session: URLSession(configuration: configuration))
        let model = AppModel(
            store: AppStore(directoryURL: directory),
            keychain: KeychainStore(
                service: "com.camerawacth.tests.\(UUID().uuidString)",
                account: "deepseek-api-key"
            ),
            deepSeekClient: client,
            backgroundRuntimeEnabled: false
        )
        defer { model.removeAPIKey() }
        model.saveAPIKey("sk-test-orchestration")
        #expect(model.apiKeyConfigured)

        let analysis = #"{"title":"巡检完成","executive_summary":"四个机位时间码一致，B 机卡余量最低。","findings":[{"channel":"B","title":"卡余量偏低","detail":"建议准备换卡","severity":"warning","evidence":"卡 0:31"}],"recommendations":["通知 B 机准备换卡"]}"#
        let envelope = "{\"choices\":[{\"message\":{\"role\":\"assistant\",\"content\":\"\(analysis.replacingOccurrences(of: "\"", with: "\\\""))\"}}]}"
        AppTestURLProtocol.handler = { request in
            #expect(request.url?.absoluteString.contains("/chat/completions") == true)
            return (200, Data(envelope.utf8))
        }

        model.createManualReport()
        try await waitUntil(timeout: 6) {
            model.generatingReportIDs.isEmpty &&
            (model.activeProject?.reports.first?.status == .ready)
        }
        var report = try #require(model.activeProject?.reports.first)
        #expect(report.provider == .deepSeek)
        #expect(report.title == "巡检完成")
        #expect(report.model == "deepseek-chat")
        #expect(report.recommendations == ["通知 B 机准备换卡"])
        #expect(report.errorMessage == nil)
        #expect(report.latencyMs != nil)

        // A server failure must keep the local report and surface the reason.
        AppTestURLProtocol.handler = { _ in
            (401, Data(#"{"error":{"message":"Authentication Fails"}}"#.utf8))
        }
        model.createManualReport()
        try await waitUntil(timeout: 6) {
            model.generatingReportIDs.isEmpty &&
            (model.activeProject?.reports.count ?? 0) == 2
        }
        report = try #require(model.activeProject?.reports.last)
        #expect(report.provider == .localFallback)
        #expect(report.status == .ready)
        #expect(report.errorMessage?.contains("DeepSeek HTTP 401") == true)
        #expect(!report.executiveSummary.isEmpty)
    }

    private func waitUntil(
        timeout: TimeInterval,
        _ condition: @escaping @MainActor () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        Issue.record("Timed out waiting for condition")
    }
}
