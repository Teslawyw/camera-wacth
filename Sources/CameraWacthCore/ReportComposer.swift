import Foundation

public struct LocalReportDraft: Equatable, Sendable {
    public var title: String
    public var executiveSummary: String
    public var findings: [ReportFinding]
    public var recommendations: [String]

    public init(title: String, executiveSummary: String, findings: [ReportFinding], recommendations: [String]) {
        self.title = title
        self.executiveSummary = executiveSummary
        self.findings = findings
        self.recommendations = recommendations
    }
}

/// Deterministic local fallback so a rule event never disappears when the
/// DeepSeek key is absent or the network is down.
public enum ReportComposer {
    public static func localDraft(
        project: Project,
        events: [DetectionEvent],
        snapshots: [CameraSnapshot],
        granularity: Granularity,
        now: Date = Date()
    ) -> LocalReportDraft {
        let activeCameras = snapshots.filter(\.online).sorted { $0.channel < $1.channel }
        let topEvent = events.max { $0.severity < $1.severity }
        let title: String
        if let topEvent {
            title = events.count > 1 ? "检测到 \(events.count) 项变化 · 最高优先级：\(topEvent.title)" : topEvent.title
        } else {
            title = "全机位巡检摘要 · \(activeCameras.count) 机在线"
        }

        var findings: [ReportFinding] = events.map { event in
            ReportFinding(
                channel: event.channel,
                title: event.title,
                detail: event.message,
                severity: event.severity,
                evidence: event.previousValue.flatMap { previous in
                    event.currentValue.map { "\(previous) → \($0)" }
                }
            )
        }

        if findings.isEmpty || granularity == .high || granularity == .medium {
            let cameraLines = cameraFindings(snapshots: activeCameras, project: project, limit: granularity == .low ? 2 : (granularity == .medium ? 4 : 8))
            for line in cameraLines where !findings.contains(where: { $0.title == line.title && $0.channel == line.channel }) {
                findings.append(line)
            }
        }
        if granularity == .low {
            findings = Array(findings.prefix(2))
        } else if granularity == .medium {
            findings = Array(findings.prefix(6))
        } else {
            findings = Array(findings.prefix(10))
        }

        var recommendations: [String] = []
        for event in events {
            let advice: String
            switch event.ruleKind {
            case .cardDrop, .lowCard:
                advice = "通知对应机位确认剩余卡时，准备换卡并核对新卷号后再继续。"
            case .fpsChange:
                advice = "请摄影助理核对机内项目帧率与 QTAKE OSD 是否一致，并确认时间码同步。"
            case .formatChange:
                advice = "核对摄影机拍摄格式、分辨率与素材命名，避免同一条素材混入不同规格。"
            case .timecodeLoss:
                advice = "立即检查该机位 LTC 输入、线缆与同步盒，并与其他机位对时复核。"
            case .timecodeMismatch:
                advice = "复核该机位时间码偏移与同步连接，确认是否需要重新锁定。"
            case .cameraOffline:
                advice = "检查该机位供电、无线图传与 QTAKE 接收端，确认画面是否仍在录制。"
            case .newCamera:
                advice = "向现场确认新机位身份、机号与文件命名规则，再纳入本轮监看。"
            case .sourceUnavailable:
                advice = "检查 QTAKE Monitor 窗口是否仍在窗口模式、实时流是否在线以及屏幕录制权限是否被撤销。"
            }
            if !recommendations.contains(advice) { recommendations.append(advice) }
        }
        if recommendations.isEmpty {
            if let low = activeCameras.filter({ ($0.remainingMinutes ?? Int.max) < 20 }).min(by: { ($0.remainingMinutes ?? .max) < ($1.remainingMinutes ?? .max) }) {
                recommendations.append("\(low.channel) 机余量仅 \(low.remainingText)，优先准备换卡。")
            } else {
                recommendations.append("当前未命中本地规则；继续保持监听，下一档存储卡递减时会自动汇报。")
            }
        }
        if granularity == .low { recommendations = Array(recommendations.prefix(1)) }
        if granularity == .medium { recommendations = Array(recommendations.prefix(3)) }
        if granularity == .high { recommendations = Array(recommendations.prefix(5)) }

        let summary: String
        if events.isEmpty {
            let cards = activeCameras.prefix(4).map { "\($0.channel) \($0.remainingText)" }.joined(separator: "、")
            summary = "当前 \(activeCameras.count) 个机位在线。存储卡余量：\(cards)。未命中本地检测规则，等待下一次已确认采样。"
        } else {
            let activeCount = activeCameras.count
            let maximum = topEvent?.severity.label ?? "信息"
            let names = events.prefix(3).map(\.title).joined(separator: "；")
            summary = "本轮已有 \(activeCount) 个机位参与本地检测，命中 \(events.count) 项规则，最高级别为\(maximum)。\(names)。这是未调用 DeepSeek 时的本地确定性简报，可配置 API Key 后重新生成。"
        }
        return LocalReportDraft(title: title, executiveSummary: summary, findings: findings, recommendations: recommendations)
    }

    private static func cameraFindings(
        snapshots: [CameraSnapshot],
        project: Project,
        limit: Int
    ) -> [ReportFinding] {
        let sorted = snapshots.sorted { lhs, rhs in
            let left = lhs.remainingMinutes ?? Int.max
            let right = rhs.remainingMinutes ?? Int.max
            if left == right { return lhs.channel < rhs.channel }
            return left < right
        }
        return sorted.prefix(limit).map { camera in
            var title = "\(camera.channel) 机当前读数"
            var severity: Severity = .info
            if let remaining = camera.remainingMinutes, remaining < 20 {
                title = "\(camera.channel) 机存储卡余量偏低"
                severity = remaining < 10 ? .critical : .warning
            } else if camera.timecodeMismatch {
                title = "\(camera.channel) 机时间码与多数派不一致"
                severity = .critical
            }
            return ReportFinding(
                channel: camera.channel,
                title: title,
                detail: "文件 \(camera.fileLabel) · 剩余 \(camera.remainingText) · \(camera.formattedFPS) fps · \(camera.format ?? "格式未能读取") · \(camera.timecodeOrDash) · \(camera.timecodeColorLabel)",
                severity: severity,
                evidence: "存储卡 \(camera.remainingText) / 时间码 \(camera.timecodeOrDash)"
            )
        }
    }

    public static func markdown(
        report: WatchReport,
        project: Project,
        events: [DetectionEvent],
        now: Date = Date()
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var lines: [String] = []
        lines.append("# \(report.title)")
        lines.append("")
        lines.append("- 项目：\(project.name)")
        lines.append("- 生成时间：\(formatter.string(from: report.createdAt))")
        lines.append("- 汇报精度：\(report.granularity.label)")
        lines.append("- 生成方式：\(report.provider.label)\(report.model.map { " · \($0)" } ?? "")")
        lines.append("- 版本：Camera Wacth \(CameraWacthVersion.version)（\(CameraWacthVersion.qtakeBaseline) 衍生）")
        lines.append("")
        lines.append("## 执行摘要")
        lines.append("")
        lines.append(report.executiveSummary)
        lines.append("")
        lines.append("## 关键发现")
        lines.append("")
        for finding in report.findings {
            let prefix = finding.channel.map { "[\($0) 机] " } ?? ""
            lines.append("- **\(prefix)\(finding.title)**（\(finding.severity.label)）— \(finding.detail)")
            if let evidence = finding.evidence, !evidence.isEmpty {
                lines.append("  - 证据：\(evidence)")
            }
        }
        if report.findings.isEmpty { lines.append("- 本次没有结构化发现。") }
        lines.append("")
        lines.append("## 建议动作")
        lines.append("")
        for (index, item) in report.recommendations.enumerated() {
            lines.append("\(index + 1). \(item)")
        }
        lines.append("")
        lines.append("## 触发事件")
        lines.append("")
        if events.isEmpty {
            lines.append("本次为巡检汇报，没有规则事件。")
        } else {
            lines.append("| 时间 | 机位 | 规则 | 级别 | 说明 |")
            lines.append("|---|---|---|---|---|")
            let short = DateFormatter()
            short.locale = Locale(identifier: "zh_CN")
            short.dateFormat = "HH:mm:ss"
            for event in events {
                lines.append("| \(short.string(from: event.createdAt)) | \(cell(event.channel ?? "—")) | \(cell(event.ruleName)) | \(event.severity.label) | \(cell(event.message)) |")
            }
        }
        lines.append("")
        lines.append("## 当时机位快照")
        lines.append("")
        lines.append("| 通道 | 机位 | 文件 | 存储卡 | 时间码 | 帧率 | 格式 | 时间码状态 | 状态 |")
        lines.append("|---|---|---|---|---|---|---|---|---|")
        for camera in report.evidenceSnapshots.sorted(by: { $0.channel < $1.channel }) {
            lines.append("| \(cell(camera.channel)) | \(cell(camera.name)) | \(cell(camera.fileLabel)) | \(cell(camera.remainingText)) | \(cell(camera.timecodeOrDash)) | \(cell(camera.formattedFPS)) | \(cell(camera.format ?? "—")) | \(cell(camera.timecodeColorLabel)) | \(cell(camera.statusLabel)) |")
        }
        lines.append("")
        lines.append("---")
        lines.append("")
        lines.append("本地规则判定发生在 Mac 上；只有检测后的结构化摘要会发送给 DeepSeek API。屏幕截图只保存在本机证据目录，不会上传。")
        lines.append("")
        return lines.joined(separator: "\n")
    }

    private static func cell(_ value: String) -> String {
        value.replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\n", with: " ")
    }
}
