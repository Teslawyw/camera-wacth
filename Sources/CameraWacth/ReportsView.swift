import AppKit
import SwiftUI
import CameraWacthCore

struct ReportsView: View {
    @EnvironmentObject private var model: AppModel

    private var project: Project? { model.activeProject }

    private var selectedReport: WatchReport? {
        guard let id = model.selectedReportID else { return nil }
        return project?.reports.first { $0.id == id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(
                eyebrow: "CAMERA WATCH / DETECTION REPORTS",
                title: "汇报",
                subtitle: "每次本地规则命中都会生成一份汇报；已配置 Key 时调用 DeepSeek，未配置或失败时保留本地确定性简报。"
            ) {
                HStack(spacing: 9) {
                    PrecisionPicker()
                    Button {
                        model.createManualReport()
                    } label: {
                        Label("生成巡检汇报", systemImage: "square.and.pencil")
                    }
                    .buttonStyle(PrimaryCapsuleButtonStyle())
                }
            }

            HStack(alignment: .top, spacing: 0) {
                reportList
                    .frame(width: 312)
                Rectangle()
                    .fill(Color.white.opacity(0.055))
                    .frame(width: 1)
                    .padding(.horizontal, 15)
                reportDetail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, CWMetrics.pagePadding)
        .padding(.top, 28)
        .padding(.bottom, 22)
        .onAppear { ensureSelection() }
        .onChange(of: model.activeProjectID) { _, _ in ensureSelection() }
        .onChange(of: project?.reports.count) { _, _ in ensureSelection() }
    }

    private func ensureSelection() {
        guard let project else {
            model.selectedReportID = nil
            return
        }
        if let id = model.selectedReportID, project.reports.contains(where: { $0.id == id }) {
            model.selectReport(id)
            return
        }
        if let latest = project.latestReport {
            model.selectReport(latest.id)
        } else {
            model.selectedReportID = nil
        }
    }

    // MARK: - Report list

    private var reportList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    CWEyebrow(text: "汇报记录")
                    Spacer()
                    Text("\(project?.reports.count ?? 0) 份")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.cwTextTertiary)
                }
                .padding(.horizontal, 3)
                .padding(.bottom, 2)

                if let reports = project?.reports.sorted(by: { $0.createdAt > $1.createdAt }), !reports.isEmpty {
                    ForEach(reports) { report in
                        Button {
                            model.selectReport(report.id)
                        } label: {
                            ReportListRow(report: report, selected: model.selectedReportID == report.id)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "tray")
                            .font(.system(size: 20, weight: .light))
                            .foregroundStyle(Color.cwTextTertiary)
                        Text("还没有汇报")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.cwTextSecondary)
                        Text("检测命中时自动创建，也可点右上角生成巡检。")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.cwTextTertiary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 28)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 16)
        }
    }

    // MARK: - Detail

    @ViewBuilder
    private var reportDetail: some View {
        if let report = selectedReport, let project {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 13) {
                    ReportDetailHeader(project: project, report: report)
                    ReportDetailBody(project: project, report: report)
                }
                .padding(.bottom, 20)
            }
        } else {
            ReportEmptyState()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Precision selector

struct PrecisionPicker: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Granularity.allCases) { level in
                Button {
                    model.state.settings.reportGranularity = level
                } label: {
                    Text("\(level.label)精度")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(model.state.settings.reportGranularity == level ? Color.cwInk : Color.cwTextSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(model.state.settings.reportGranularity == level ? Color.cwAmber : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .help(level.detail)
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.045)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.075), lineWidth: 0.8))
    }
}

// MARK: - List row

private struct ReportListRow: View {
    let report: WatchReport
    let selected: Bool

    private var severity: Severity {
        report.findings.map(\.severity).max() ?? .info
    }

    private var tint: Color {
        switch severity {
        case .info: return .cwCyan
        case .warning: return .cwAmber
        case .critical: return .cwRed
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Circle().fill(tint).frame(width: 5, height: 5)
                Text(TimeFormat.shortDateTime(report.createdAt))
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color.cwTextTertiary)
                Spacer()
                if !report.isRead {
                    Circle().fill(Color.cwAmber).frame(width: 5, height: 5)
                }
                ProviderBadge(provider: report.provider, generating: report.status == .generating)
            }
            Text(report.title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(selected ? Color.cwText : Color.cwText.opacity(0.88))
                .multilineTextAlignment(.leading)
                .lineLimit(2)
            HStack(spacing: 5) {
                Text("\(report.granularity.label)精度")
                Text("·")
                Text("\(report.evidenceSnapshots.filter(\.online).count) 机快照")
                Spacer()
                Text(TimeFormat.relative(report.createdAt))
            }
            .font(.system(size: 9.5))
            .foregroundStyle(Color.cwTextTertiary)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(selected ? Color.cwAmber.opacity(0.085) : Color.white.opacity(0.026))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? Color.cwAmber.opacity(0.26) : Color.white.opacity(0.045), lineWidth: 0.8)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct ProviderBadge: View {
    let provider: ReportProvider
    var generating: Bool = false

    private var tint: Color {
        switch provider {
        case .pending: return .cwAmber
        case .deepSeek: return .cwViolet
        case .localFallback: return .cwTextSecondary
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            if generating {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.65)
                    .frame(width: 10, height: 10)
            } else {
                Image(systemName: provider == .deepSeek ? "sparkles" : (provider == .pending ? "hourglass" : "bolt.slash"))
                    .font(.system(size: 8, weight: .bold))
            }
            Text(generating ? "生成中" : provider.label)
                .font(.system(size: 8.8, weight: .bold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(tint.opacity(0.1)))
    }
}

// MARK: - Detail header + body

private struct ReportDetailHeader: View {
    @EnvironmentObject private var model: AppModel
    let project: Project
    let report: WatchReport

    private var isGenerating: Bool {
        report.status == .generating || model.generatingReportIDs.contains(report.id)
    }

    private var tint: Color {
        let severity = report.findings.map(\.severity).max() ?? .info
        switch severity {
        case .info: return .cwCyan
        case .warning: return .cwAmber
        case .critical: return .cwRed
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                CWEyebrow(text: "REPORT / \(TimeFormat.shortDateTime(report.createdAt))")
                Text("·")
                    .foregroundStyle(Color.cwTextTertiary)
                Text(report.granularity.label + "精度")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.cwTextSecondary)
                Spacer()
                ProviderBadge(provider: report.provider, generating: isGenerating)
            }
            Text(report.title)
                .font(.cwDisplay(22, weight: .semibold))
                .foregroundStyle(Color.cwText)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            HStack(spacing: 7) {
                Button {
                    model.regenerateReport(report.id)
                } label: {
                    Label(isGenerating ? "生成中…" : "重新生成", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(GhostCapsuleButtonStyle(color: .cwAmber, compact: true))
                .disabled(isGenerating)
                Button {
                    model.copyMarkdown(report.id)
                } label: {
                    Label("复制 Markdown", systemImage: "doc.on.doc")
                }
                .buttonStyle(GhostCapsuleButtonStyle(compact: true))
                Button {
                    if let url = model.exportMarkdown(report.id) {
                        model.reveal(url)
                    }
                } label: {
                    Label("导出 .md", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(GhostCapsuleButtonStyle(compact: true))
                Button {
                    if let folder = model.exportYueliuPackage(report.id) {
                        model.reveal(folder)
                    }
                } label: {
                    Label("阅流交接包", systemImage: "shippingbox")
                }
                .buttonStyle(GhostCapsuleButtonStyle(compact: true))
                Spacer(minLength: 0)
            }
        }
    }
}

private struct ReportDetailBody: View {
    @EnvironmentObject private var model: AppModel
    let project: Project
    let report: WatchReport

    private var events: [DetectionEvent] {
        let ids = Set(report.eventIDs)
        return project.events.filter { ids.contains($0.id) }
    }

    private var isGenerating: Bool {
        report.status == .generating || model.generatingReportIDs.contains(report.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if isGenerating {
                HStack(spacing: 9) {
                    ProgressView().controlSize(.small).tint(Color.cwAmber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("DeepSeek 正在生成汇报")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.cwText)
                        Text("本地规则已经完成判定；生成期间先展示本地简报，返回后会更新。")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.cwTextTertiary)
                    }
                    Spacer()
                }
                .padding(11)
                .subCard(radius: 13, accent: .cwAmber)
            }

            if let error = report.errorMessage, !isGenerating {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.cwAmber)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前为本地确定性简报")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.cwText)
                        Text(error)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.cwTextSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if error.contains("API Key") {
                        Button("去集成配置") { model.section = .integrations }
                            .buttonStyle(GhostCapsuleButtonStyle(color: .cwAmber, compact: true))
                    } else {
                        Button("重试") { model.regenerateReport(report.id) }
                            .buttonStyle(GhostCapsuleButtonStyle(color: .cwAmber, compact: true))
                    }
                }
                .padding(11)
                .subCard(radius: 13, accent: .cwAmber)
            }

            summaryCard
            if !report.findings.isEmpty { findingsCard }
            if !report.recommendations.isEmpty { recommendationsCard }
            eventsCard
            snapshotsCard
            if let image = evidenceImage { evidenceCard(image) }
            reportFooter
        }
    }

    private var summaryCard: some View {
        GlassCard(padding: 16, radius: 19) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    CWEyebrow(text: "EXECUTIVE SUMMARY")
                    Spacer()
                    if let model = report.model {
                        Text(model)
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.cwTextTertiary)
                    }
                    if let latency = report.latencyMs {
                        Text("· \(latency) ms")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.cwTextTertiary)
                    }
                }
                Text(report.executiveSummary)
                    .font(.system(size: 14, weight: .regular))
                    .lineSpacing(4)
                    .foregroundStyle(Color.cwText.opacity(0.95))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    private var findingsCard: some View {
        GlassCard(padding: 16, radius: 19) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    CWEyebrow(text: "KEY FINDINGS")
                    Spacer()
                    Text("\(report.findings.count) 项")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.cwTextTertiary)
                }
                .padding(.bottom, 6)
                ForEach(Array(report.findings.enumerated()), id: \.element.id) { index, finding in
                    ReportFindingRow(
                        finding: finding,
                        accent: finding.channel.flatMap { project.spec(for: $0)?.accentHex }.map { Color(hex: $0) }
                    )
                    if index < report.findings.count - 1 {
                        Rectangle().fill(Color.white.opacity(0.055)).frame(height: 1).padding(.vertical, 10)
                    }
                }
            }
        }
    }

    private var recommendationsCard: some View {
        GlassCard(padding: 16, radius: 19) {
            VStack(alignment: .leading, spacing: 10) {
                CWEyebrow(text: "NEXT ACTIONS")
                ForEach(Array(report.recommendations.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .top, spacing: 9) {
                        Text("\(index + 1)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color.cwInk)
                            .frame(width: 19, height: 19)
                            .background(Circle().fill(Color.cwAmber.opacity(0.86)))
                        Text(item)
                            .font(.system(size: 12))
                            .lineSpacing(2)
                            .foregroundStyle(Color.cwText.opacity(0.92))
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    private var eventsCard: some View {
        GlassCard(padding: 16, radius: 19) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    CWEyebrow(text: "TRIGGERED EVENTS")
                    Spacer()
                    Text(events.isEmpty ? "手动巡检" : "\(events.count) 个本地事件")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color.cwTextTertiary)
                }
                if events.isEmpty {
                    Text("这份汇报来自当前机位快照的主动巡检，没有规则事件。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.cwTextSecondary)
                } else {
                    ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: event.ruleKind.symbol)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(severityColor(event.severity))
                                .frame(width: 28, height: 28)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(severityColor(event.severity).opacity(0.11)))
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(event.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Color.cwText)
                                    if let channel = event.channel {
                                        Text(channel)
                                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                                            .foregroundStyle(Color.cwTextSecondary)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(Color.white.opacity(0.05)))
                                    }
                                }
                                Text(event.message)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Color.cwTextSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 4)
                            Text(TimeFormat.clock(event.createdAt))
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color.cwTextTertiary)
                        }
                        if index < events.count - 1 {
                            Rectangle().fill(Color.white.opacity(0.055)).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    private var snapshotsCard: some View {
        GlassCard(padding: 16, radius: 19) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    CWEyebrow(text: "CAMERA SNAPSHOT AT REPORT TIME")
                    Spacer()
                    Text("\(report.evidenceSnapshots.count) 机")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.cwTextTertiary)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        snapshotHeader
                        Rectangle().fill(Color.white.opacity(0.075)).frame(height: 1).padding(.vertical, 4)
                        ForEach(report.evidenceSnapshots.sorted { $0.channel < $1.channel }) { snapshot in
                            snapshotRow(snapshot)
                        }
                    }
                }
            }
        }
    }

    private var snapshotHeader: some View {
        HStack(spacing: 12) {
            snapshotHeaderCell("通道", width: 30)
            snapshotHeaderCell("文件", width: 88)
            snapshotHeaderCell("存储卡", width: 52)
            snapshotHeaderCell("时间码", width: 102)
            snapshotHeaderCell("帧率", width: 50)
            snapshotHeaderCell("拍摄格式", width: 118)
            snapshotHeaderCell("时间码状态", width: 112)
            snapshotHeaderCell("状态", width: 46)
        }
    }

    private func snapshotHeaderCell(_ text: String, width: CGFloat) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(Color.cwTextTertiary)
            .frame(width: width, alignment: .leading)
    }

    private func snapshotRow(_ snapshot: CameraSnapshot) -> some View {
        let specColor = project.spec(for: snapshot.channel).flatMap { Color(hex: $0.accentHex) } ?? .cwTextSecondary
        let tcColor = snapshot.timecodeInk.isAbnormal || snapshot.timecodeLabelInk.isAbnormal || snapshot.timecodeMismatch ? Color.cwRed : Color.cwTextSecondary
        return HStack(spacing: 12) {
            Text(snapshot.channel)
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(specColor)
                .frame(width: 30, alignment: .leading)
            snapshotText(snapshot.fileLabel, width: 88)
            snapshotText(snapshot.remainingText, width: 52, mono: true)
            snapshotText(snapshot.timecodeOrDash, width: 102, mono: true, tint: tcColor)
            snapshotText(snapshot.formattedFPS, width: 50, mono: true)
            snapshotText(snapshot.format ?? "—", width: 118, mono: true)
            snapshotText(snapshot.timecodeColorLabel, width: 112, tint: tcColor)
            snapshotText(snapshot.statusLabel, width: 46, tint: snapshot.online ? .cwTextSecondary : .cwRed)
        }
        .padding(.vertical, 6)
        .opacity(snapshot.online ? 1 : 0.72)
    }

    private func snapshotText(_ text: String, width: CGFloat, mono: Bool = false, tint: Color = .cwTextSecondary) -> some View {
        Text(text)
            .font(mono ? .cwMono(9.5, weight: .medium) : .system(size: 10.5, weight: .medium))
            .foregroundStyle(tint)
            .lineLimit(1)
            .frame(width: width, alignment: .leading)
    }

    private var evidenceImage: NSImage? {
        guard let url = model.store.evidenceURL(for: report.imageFilename) else { return nil }
        return NSImage(contentsOf: url)
    }

    private func evidenceCard(_ image: NSImage) -> some View {
        GlassCard(padding: 12, radius: 19) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    CWEyebrow(text: "LOCAL EVIDENCE FRAME")
                    Spacer()
                    Text("仅本机 · 不上传")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color.cwTextTertiary)
                }
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8))
            }
        }
    }

    private var reportFooter: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.shield")
                .font(.system(size: 10))
            Text("本地规则在 Mac 判定；DeepSeek 只收到事件与机位结构化摘要，未收到截图。版本 \(CameraWacthVersion.version)。")
                .font(.system(size: 10))
            Spacer()
        }
        .foregroundStyle(Color.cwTextTertiary)
        .padding(.horizontal, 3)
    }

    private func severityColor(_ severity: Severity) -> Color {
        switch severity {
        case .info: return .cwCyan
        case .warning: return .cwAmber
        case .critical: return .cwRed
        }
    }
}

private struct ReportFindingRow: View {
    let finding: ReportFinding
    let accent: Color?

    private var tint: Color {
        switch finding.severity {
        case .info: return .cwCyan
        case .warning: return .cwAmber
        case .critical: return .cwRed
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(tint)
                .frame(width: 3)
                .padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let channel = finding.channel {
                        Text(channel)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(accent ?? .cwTextSecondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill((accent ?? .cwTextSecondary).opacity(0.12)))
                    }
                    Text(finding.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.cwText)
                    Spacer(minLength: 6)
                    SeverityBadge(severity: finding.severity, compact: true)
                }
                if !finding.detail.isEmpty {
                    Text(finding.detail)
                        .font(.system(size: 12))
                        .lineSpacing(2)
                        .foregroundStyle(Color.cwTextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                if let evidence = finding.evidence, !evidence.isEmpty {
                    Text("证据 · \(evidence)")
                        .font(.cwMono(9.5, weight: .medium))
                        .foregroundStyle(tint.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct ReportEmptyState: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        GlassCard(padding: 28, radius: 22) {
            VStack(spacing: 11) {
                ZStack {
                    Circle().fill(Color.cwAmber.opacity(0.1)).frame(width: 70, height: 70)
                    Circle().strokeBorder(Color.cwAmber.opacity(0.22), lineWidth: 1).frame(width: 70, height: 70)
                    Image(systemName: "doc.text.image")
                        .font(.system(size: 25, weight: .light))
                        .foregroundStyle(Color.cwAmber)
                }
                Text("还没有检测汇报")
                    .font(.cwDisplay(20, weight: .semibold))
                    .foregroundStyle(Color.cwText)
                Text("监听开始后，每次本地规则命中都会在这里生成汇报；DeepSeek 会按当前选择的精度生成摘要。也可以先用当前快照生成一份巡检。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.cwTextSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 430)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    model.createManualReport()
                } label: {
                    Label("用当前快照生成巡检", systemImage: "square.and.pencil")
                }
                .buttonStyle(PrimaryCapsuleButtonStyle())
                .padding(.top, 3)
                if !model.apiKeyConfigured {
                    Text("DeepSeek 尚未配置，会先保存本地确定性简报；在「集成」填写 API Key 后可重新生成。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.cwTextTertiary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 400)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, 38)
        }
        .padding(.top, 30)
    }
}
