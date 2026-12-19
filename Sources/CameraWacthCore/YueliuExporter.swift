import Foundation

public struct YueliuManifest: Codable, Equatable, Sendable {
    public var schema: String
    public var app: String
    public var version: String
    public var exportedAt: Date
    public var projectName: String
    public var projectClient: String
    public var reportID: UUID
    public var reportTitle: String
    public var reportMarkdownFile: String
    public var evidenceImageFile: String?
    public var cameraCount: Int
    public var eventCount: Int
    public var note: String

    public init(
        schema: String = "camera-wacth.yueliu-handoff.v1",
        app: String = "Camera Wacth",
        version: String = CameraWacthVersion.version,
        exportedAt: Date,
        projectName: String,
        projectClient: String,
        reportID: UUID,
        reportTitle: String,
        reportMarkdownFile: String,
        evidenceImageFile: String?,
        cameraCount: Int,
        eventCount: Int,
        note: String
    ) {
        self.schema = schema
        self.app = app
        self.version = version
        self.exportedAt = exportedAt
        self.projectName = projectName
        self.projectClient = projectClient
        self.reportID = reportID
        self.reportTitle = reportTitle
        self.reportMarkdownFile = reportMarkdownFile
        self.evidenceImageFile = evidenceImageFile
        self.cameraCount = cameraCount
        self.eventCount = eventCount
        self.note = note
    }
}

/// Builds a self-contained folder for handing a Camera Wacth report to a
/// 阅流拍摄 workflow. v0.0.0 deliberately does not pretend to use a private
/// Yueliu API: it exports markdown + structured JSON + local evidence image.
public enum YueliuExporter {
    public static func export(
        report: WatchReport,
        project: Project,
        events: [DetectionEvent],
        imageData: Data?,
        to parentDirectory: URL,
        now: Date = Date()
    ) throws -> URL {
        let fileManager = FileManager.default
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let safeProject = sanitize(project.name.isEmpty ? "project" : project.name)
        let folder = parentDirectory.appendingPathComponent("阅流交接-\(safeProject)-\(formatter.string(from: now))", isDirectory: true)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)

        let markdown = ReportComposer.markdown(report: report, project: project, events: events, now: now)
        let markdownFile = "report.md"
        try markdown.write(to: folder.appendingPathComponent(markdownFile), atomically: true, encoding: .utf8)

        var evidenceImageFile: String?
        if let imageData {
            let name = "evidence.png"
            try imageData.write(to: folder.appendingPathComponent(name), options: .atomic)
            evidenceImageFile = name
        }
        let manifest = YueliuManifest(
            exportedAt: now,
            projectName: project.name,
            projectClient: project.client,
            reportID: report.id,
            reportTitle: report.title,
            reportMarkdownFile: markdownFile,
            evidenceImageFile: evidenceImageFile,
            cameraCount: report.evidenceSnapshots.count,
            eventCount: events.count,
            note: "阅流拍摄外部接口凭据未在本次会话中提供；此交接包提供可审阅的事实与证据，可在阅流工作台手动归档。"
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let manifestData = try encoder.encode(manifest)
        try manifestData.write(to: folder.appendingPathComponent("manifest.json"), options: .atomic)
        let payload: [String: Any] = [
            "manifest": (try? JSONSerialization.jsonObject(with: manifestData)) ?? [:],
            "project": [
                "name": project.name,
                "client": project.client,
                "notes": project.notes
            ],
            "report": [
                "id": report.id.uuidString,
                "title": report.title,
                "executive_summary": report.executiveSummary,
                "granularity": report.granularity.rawValue,
                "provider": report.provider.rawValue
            ],
            "events": events.map { event in
                [
                    "title": event.title,
                    "message": event.message,
                    "severity": event.severity.rawValue,
                    "channel": event.channel ?? "",
                    "rule": event.ruleKind.rawValue
                ]
            }
        ]
        let payloadData = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try payloadData.write(to: folder.appendingPathComponent("handoff.json"), options: .atomic)
        return folder
    }

    private static func sanitize(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let scalars = value.unicodeScalars.map { scalar -> Character in
            allowed.contains(scalar) ? Character(String(scalar)) : "-"
        }
        let result = String(scalars).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return result.isEmpty ? "project" : String(result.prefix(40))
    }
}
