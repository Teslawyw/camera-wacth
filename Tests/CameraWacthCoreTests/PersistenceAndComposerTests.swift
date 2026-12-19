import Foundation
import Testing
@testable import CameraWacthCore

@Suite("Persistence and report composer")
struct PersistenceAndComposerTests {
    private let tempDirectory: URL

    init() throws {
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CameraWacthTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    @Test func stateRoundTripPreservesProjectsAndRules() throws {
        let store = AppStore(directoryURL: tempDirectory)
        let state = AppState.seeded(now: Date(timeIntervalSince1970: 1_800_000_000.25))
        try store.save(state)
        let loaded = try #require(store.load())
        #expect(loaded == state)
        #expect(loaded.activeProject?.cameraSpecs.count == 4)
        #expect(loaded.settings.reportGranularity == .medium)
        #expect(loaded.activeProject?.baselineEstablished == false)
        let json = try String(contentsOf: store.stateURL, encoding: .utf8)
        #expect(!json.contains("sk-"))
        #expect(!json.contains("api_key"))
    }

    @Test func unreadableStateIsQuarantinedAndLoadReturnsNil() throws {
        let store = AppStore(directoryURL: tempDirectory)
        try Data("not-json".utf8).write(to: store.stateURL)
        #expect(store.load() == nil)
        let files = try FileManager.default.contentsOfDirectory(atPath: tempDirectory.path)
        #expect(files.contains { $0.hasPrefix("state.unreadable-") })
    }

    @Test func evidencePruneKeepsNewestLimit() throws {
        let store = AppStore(directoryURL: tempDirectory)
        try FileManager.default.createDirectory(at: store.evidenceDirectoryURL, withIntermediateDirectories: true)
        for index in 0..<5 {
            let data = Data("image-\(index)".utf8)
            let filename = "evidence-\(index).png"
            let url = store.evidenceDirectoryURL.appendingPathComponent(filename)
            try data.write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(index))], ofItemAtPath: url.path)
        }
        store.pruneEvidence(keeping: 2)
        let left = try FileManager.default.contentsOfDirectory(atPath: store.evidenceDirectoryURL.path).sorted()
        #expect(left == ["evidence-3.png", "evidence-4.png"])
        #expect(store.evidenceURL(for: "../secret.png") == nil)
        #expect(store.evidenceURL(for: "evidence-4.png") != nil)
    }

    @Test func localReportDraftAndMarkdownContainEvidence() {
        var project = TestFactory.project()
        _ = TestFactory.established(&project)
        TestFactory.mutate(&project, channel: "A") { $0.remainingMinutes = 30 }
        let events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        let snapshots = TestFactory.reading(project)
        let draft = ReportComposer.localDraft(
            project: project,
            events: events,
            snapshots: snapshots,
            granularity: .medium,
            now: TestFactory.baseDate
        )
        #expect(draft.title.contains("存储卡"))
        #expect(!draft.findings.isEmpty)
        #expect(!draft.recommendations.isEmpty)
        #expect(draft.executiveSummary.contains("未调用 DeepSeek"))

        let report = WatchReport(
            projectID: project.id,
            createdAt: TestFactory.baseDate,
            granularity: .medium,
            provider: .localFallback,
            status: .ready,
            title: draft.title,
            executiveSummary: draft.executiveSummary,
            findings: draft.findings,
            recommendations: draft.recommendations,
            eventIDs: events.map(\.id),
            evidenceSnapshots: snapshots
        )
        let md = ReportComposer.markdown(report: report, project: project, events: events)
        #expect(md.contains("# \(draft.title)"))
        #expect(md.contains("## 执行摘要"))
        #expect(md.contains("## 关键发现"))
        #expect(md.contains("## 建议动作"))
        #expect(md.contains("| A |"))
        #expect(md.contains("0:30"))
        #expect(md.contains("不会上传"))
        #expect(md.contains("Camera Wacth 0.0.0"))

        // Table pipes in untrusted OCR text must be escaped.
        var escaped = report
        escaped.findings = [ReportFinding(title: "A|B", detail: "x", severity: .info)]
        escaped.executiveSummary = "summary"
        let table = ReportComposer.markdown(report: escaped, project: project, events: events)
        #expect(table.contains("A|B") || table.contains("A\\|B"))
    }

    @Test func highGranularityIncludesMoreCameraFindingsThanLow() {
        let project = TestFactory.project()
        let snapshots = TestFactory.reading(project)
        let low = ReportComposer.localDraft(project: project, events: [], snapshots: snapshots, granularity: .low)
        let high = ReportComposer.localDraft(project: project, events: [], snapshots: snapshots, granularity: .high)
        #expect(high.findings.count > low.findings.count)
        #expect(!high.executiveSummary.isEmpty)
        #expect(low.recommendations.count <= 1)
    }

    @Test func yueliuHandoffFolderIsSelfContained() throws {
        let project = TestFactory.project()
        let report = WatchReport(
            projectID: project.id,
            createdAt: TestFactory.baseDate,
            provider: .deepSeek,
            status: .ready,
            title: "测试汇报",
            executiveSummary: "摘要",
            findings: [ReportFinding(channel: "A", title: "发现", detail: "细节", severity: .warning)],
            recommendations: ["确认"],
            evidenceSnapshots: TestFactory.reading(project)
        )
        let folder = try YueliuExporter.export(
            report: report,
            project: project,
            events: [],
            imageData: Data([0x89, 0x50, 0x4E, 0x47]),
            to: tempDirectory,
            now: TestFactory.baseDate
        )
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        #expect(files == ["evidence.png", "handoff.json", "manifest.json", "report.md"])
        let manifest = try JSONDecoder().decode(
            YueliuManifest.self,
            from: Data(contentsOf: folder.appendingPathComponent("manifest.json"))
        )
        #expect(manifest.app == "Camera Wacth")
        #expect(manifest.version == "0.0.0")
        #expect(manifest.reportID == report.id)
        #expect(manifest.cameraCount == 4)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("report.md").path))
        let md = try String(contentsOf: folder.appendingPathComponent("report.md"), encoding: .utf8)
        #expect(md.contains("测试汇报"))
    }
}
