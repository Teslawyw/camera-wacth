import AppKit
import SwiftUI
import CameraWacthCore

struct YueliuView: View {
    @EnvironmentObject private var model: AppModel
    @State private var lastExportPath: String?
    @State private var fieldMessage = ""

    private var project: Project? { model.activeProject }

    private var orderedTimeline: [TimelineEntry] {
        (project?.timeline ?? []).sorted { $0.date > $1.date }
    }

    private var currentReport: WatchReport? {
        guard let project else { return nil }
        if let id = model.selectedReportID, let report = project.reports.first(where: { $0.id == id }) {
            return report
        }
        return project.latestReport
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    eyebrow: "CAMERA WATCH / YUELIU HANDOFF",
                    title: "阅流",
                    subtitle: "把本地证据时间线交接给阅流拍摄协作。0.0.0 生成可独立审阅的交接包，不伪造尚未取得的云端 API 回执。"
                ) {
                    HStack(spacing: 8) {
                        ChipLabel(text: "LOCAL EVIDENCE", color: .cwGreen, icon: "checkmark.shield.fill")
                        Button("打开 Exports 文件夹") {
                            try? FileManager.default.createDirectory(at: model.store.exportDirectoryURL, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(model.store.exportDirectoryURL)
                        }
                        .buttonStyle(GhostCapsuleButtonStyle(compact: true))
                    }
                }

                HStack(alignment: .top, spacing: 14) {
                    timelineCard
                        .frame(width: 356)
                    handoffPreview
                        .frame(maxWidth: .infinity, alignment: .top)
                }
                .frame(maxWidth: .infinity, alignment: .top)

                handoffFields
                nuanceNote
            }
            .padding(.horizontal, CWMetrics.pagePadding)
            .padding(.top, 28)
            .padding(.bottom, 34)
        }
        .onAppear { ensureSelection() }
        .onChange(of: model.activeProjectID) { _, _ in ensureSelection() }
    }

    private func ensureSelection() {
        guard let project else { return }
        if let id = model.selectedReportID, project.reports.contains(where: { $0.id == id }) { return }
        if let latest = project.latestReport { model.selectReport(latest.id) }
    }

    // MARK: - Timeline

    private var timelineCard: some View {
        GlassCard(padding: 14, radius: 21) {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("本地观察时间线")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.cwText)
                        Text("基线、事件与汇报都按发生顺序留在本机")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.cwTextTertiary)
                    }
                    Spacer()
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.cwAmber)
                }

                if orderedTimeline.isEmpty {
                    Text("还没有观察记录。开始监听后会在这里出现基线与事件。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.cwTextSecondary)
                        .padding(.vertical, 26)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(orderedTimeline.prefix(40).enumerated()), id: \.element.id) { index, entry in
                                YueliuTimelineRow(
                                    entry: entry,
                                    selected: entry.reportID != nil && entry.reportID == model.selectedReportID
                                ) {
                                    if let reportID = entry.reportID {
                                        model.selectReport(reportID)
                                    }
                                }
                                if index < min(orderedTimeline.count, 40) - 1 {
                                    Rectangle()
                                        .fill(Color.white.opacity(0.045))
                                        .frame(height: 1)
                                        .padding(.leading, 30)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 440)
                }
            }
        }
    }

    // MARK: - Preview

    private var handoffPreview: some View {
        GlassCard(padding: 16, radius: 21) {
            if let report = currentReport {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            CWEyebrow(text: "HANDOFF PREVIEW", color: .cwAmber.opacity(0.82))
                            Text(report.title)
                                .font(.cwDisplay(18, weight: .semibold))
                                .foregroundStyle(Color.cwText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        ProviderBadge(provider: report.provider, generating: report.status == .generating)
                    }

                    QuadPreview(snapshots: report.evidenceSnapshots)

                    Text(report.executiveSummary)
                        .font(.system(size: 12))
                        .lineSpacing(3)
                        .foregroundStyle(Color.cwTextSecondary)
                        .lineLimit(5)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        Button {
                            if let folder = model.exportYueliuPackage(report.id) {
                                lastExportPath = folder.path
                                withAnimation(.easeInOut(duration: 0.2)) { fieldMessage = "" }
                            }
                        } label: {
                            Label("生成阅流交接包", systemImage: "shippingbox.fill")
                        }
                        .buttonStyle(PrimaryCapsuleButtonStyle(compact: true))

                        Button {
                            model.section = .reports
                        } label: {
                            Label("查看完整汇报", systemImage: "doc.text.magnifyingglass")
                        }
                        .buttonStyle(GhostCapsuleButtonStyle(compact: true))
                        Spacer()
                        Text("\(report.evidenceSnapshots.count) 机 · \(TimeFormat.shortDateTime(report.createdAt))")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.cwTextTertiary)
                    }

                    if let path = lastExportPath, FileManager.default.fileExists(atPath: path) {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.cwGreen)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("交接包已生成")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color.cwText)
                                Text((path as NSString).lastPathComponent)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(Color.cwTextTertiary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button("在 Finder 中显示") {
                                model.reveal(URL(fileURLWithPath: path))
                            }
                            .buttonStyle(GhostCapsuleButtonStyle(color: .cwGreen, compact: true))
                        }
                        .padding(10)
                        .subCard(radius: 12, accent: .cwGreen)
                    }
                }
            } else {
                YueliuEmptyPreview()
            }
        }
    }

    // MARK: - Handoff fields

    private var handoffFields: some View {
        GlassCard(padding: 16, radius: 20) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("阅流拍摄 · 交接信息")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.cwText)
                        Text("这些字段只保存在本项目的 App Settings 中，不包含凭据，也不会自动上传。")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.cwTextTertiary)
                    }
                    Spacer()
                    Text("0.0.0 · HANDOFF BRIDGE")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(Color.cwTextTertiary)
                }
                HStack(alignment: .bottom, spacing: 12) {
                    LabeledField(label: "阅流项目名称（可选）") {
                        TextField("例如：品牌片 · 第一拍摄日", text: Binding(
                            get: { model.state.settings.yueliuProjectName },
                            set: { model.state.settings.yueliuProjectName = $0 }
                        ))
                        .textFieldStyle(CWTextFieldStyle())
                    }
                    LabeledField(label: "阅流项目链接 / 云监看地址（可选）") {
                        TextField("https://…", text: Binding(
                            get: { model.state.settings.yueliuReviewURL },
                            set: { model.state.settings.yueliuReviewURL = $0 }
                        ))
                        .textFieldStyle(CWTextFieldStyle())
                    }
                    Button {
                        openYueliuLink()
                    } label: {
                        Label("打开阅流", systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(GhostCapsuleButtonStyle(color: .cwAmber, compact: true))
                    .disabled(model.state.settings.yueliuReviewURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if !fieldMessage.isEmpty {
                    Text(fieldMessage)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.cwAmber)
                }
            }
        }
    }

    private func openYueliuLink() {
        let trimmed = model.state.settings.yueliuReviewURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else {
            fieldMessage = "请输入以 https:// 开头的阅流项目链接。"
            return
        }
        fieldMessage = ""
        NSWorkspace.shared.open(url)
    }

    private var nuanceNote: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(Color.cwAmber)
                .padding(.top, 1)
            Text("阅流拍摄的公开接口与授权凭据尚未在本次会话中提供。Camera Wacth 0.0.0 因此交付自包含的交接文件夹：manifest.json、handoff.json、report.md 与本机证据图；可在阅流工作台归档或审阅，不宣称已写入阅流云端。")
                .font(.system(size: 10.5))
                .lineSpacing(2)
                .foregroundStyle(Color.cwTextTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 3)
    }
}

// MARK: - Timeline row

private struct YueliuTimelineRow: View {
    let entry: TimelineEntry
    let selected: Bool
    let onSelect: () -> Void

    private var tint: Color {
        switch entry.severity {
        case .critical: return .cwRed
        case .warning: return .cwAmber
        case .info: return .cwCyan
        case nil:
            switch entry.type {
            case .report: return .cwViolet
            case .event: return .cwAmber
            case .sample: return .cwCyan
            case .system: return .cwTextTertiary
            }
        }
    }

    private var icon: String {
        switch entry.type {
        case .report: return "doc.text.image.fill"
        case .event: return "exclamationmark.triangle.fill"
        case .sample: return "viewfinder"
        case .system: return "gearshape.fill"
        }
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    Circle().fill(tint.opacity(0.14)).frame(width: 27, height: 27)
                    Image(systemName: icon)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(tint)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(entry.reportID == nil ? Color.cwTextSecondary : Color.cwText)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    Text(entry.subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(Color.cwTextTertiary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 5) {
                        Text(TimeFormat.clock(entry.date))
                        Text("·")
                        Text(TimeFormat.relative(entry.date))
                        if entry.reportID != nil {
                            Spacer()
                            Text("查看汇报")
                                .foregroundStyle(Color.cwAmber.opacity(0.85))
                        }
                    }
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.cwTextTertiary)
                }
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 5)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? Color.cwAmber.opacity(0.075) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(entry.reportID == nil)
    }
}

// MARK: - Quad preview

struct QuadPreview: View {
    let snapshots: [CameraSnapshot]
    var maxCount: Int = 4

    private var sorted: [CameraSnapshot] {
        snapshots.sorted { $0.channel < $1.channel }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)],
                spacing: 5
            ) {
                ForEach(sorted.prefix(maxCount)) { snapshot in
                    quadCell(snapshot)
                }
            }
            if sorted.count > maxCount {
                Text("+ \(sorted.count - maxCount) 个机位在快照中")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.cwTextTertiary)
                    .padding(.leading, 4)
            }
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.33))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.8)
        )
    }

    private func quadCell(_ snapshot: CameraSnapshot) -> some View {
        let accent = Color(hex: CameraSpec.paletteColor(for: snapshot.channel))
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Text(snapshot.channel)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(accent)
                    .frame(width: 20, height: 20)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(accent.opacity(0.16)))
                Text(snapshot.name)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.cwTextSecondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(snapshot.statusLabel)
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(snapshot.online ? (snapshot.isRecording ? Color.cwRed : Color.cwTextTertiary) : Color.cwRed)
            }
            Text(snapshot.timecodeOrDash)
                .font(.cwMono(15, weight: .semibold))
                .foregroundStyle(snapshot.online ? Color.cwText : Color.cwTextTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(spacing: 5) {
                Text("卡 \(snapshot.remainingText)")
                Text("·")
                Text("\(snapshot.formattedFPS) fps")
                Spacer(minLength: 1)
                if snapshot.timecodeInk.isAbnormal || snapshot.timecodeLabelInk.isAbnormal {
                    Circle().fill(Color.cwRed).frame(width: 4.5, height: 4.5)
                }
            }
            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
            .foregroundStyle(Color.cwTextTertiary)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 73, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(LinearGradient(colors: [accent.opacity(0.09), Color.white.opacity(0.015)], startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(accent.opacity(0.19), lineWidth: 0.7)
        )
        .opacity(snapshot.online ? 1 : 0.62)
    }
}

private struct YueliuEmptyPreview: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "shippingbox")
                .font(.system(size: 25, weight: .light))
                .foregroundStyle(Color.cwAmber)
            Text("先有一份汇报，再交接给阅流")
                .font(.cwDisplay(17, weight: .semibold))
                .foregroundStyle(Color.cwText)
            Text("监听事件或主动巡检都会生成汇报。阅流交接包会把报告、机位快照和本机证据图一起打包。")
                .font(.system(size: 11.5))
                .foregroundStyle(Color.cwTextSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 390)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 280)
    }
}
