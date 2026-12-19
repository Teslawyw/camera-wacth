import SwiftUI
import CameraWacthCore

struct DashboardView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingAddCamera = false

    private var project: Project? { model.activeProject }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                header
                if let error = model.monitorError ?? model.engine.lastError {
                    errorBanner(error)
                }
                sourceBar
                heroRow
                camerasSection
                telemetrySection
                footer
            }
            .padding(.horizontal, CWMetrics.pagePadding)
            .padding(.top, 28)
            .padding(.bottom, 34)
        }
        .sheet(isPresented: $showingAddCamera) {
            CameraEditorSheet(camera: nil)
                .environmentObject(model)
        }
    }

    // MARK: Header

    private var header: some View {
        PageHeader(
            eyebrow: "CAMERA WATCH / FIELD OVERVIEW",
            title: "片场总览",
            subtitle: headerSubtitle
        ) {
            HStack(spacing: 9) {
                SourceMenuButton()
                if model.state.settings.monitorSource == .simulator {
                    SimulatorMenuButton()
                }
                Button {
                    if model.isMonitoring { model.stopMonitoring() } else { model.startMonitoring() }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: model.isMonitoring ? "stop.fill" : "play.fill")
                            .font(.system(size: 10, weight: .bold))
                        Text(model.isMonitoring ? "停止监听" : "开始监听")
                    }
                }
                .buttonStyle(
                    PrimaryCapsuleButtonStyle(
                        color: model.isMonitoring ? Color(hex: "2A302B") : .cwAmber
                    )
                )
                .help(model.isMonitoring ? "停止本地监听" : "开始本地监听")
            }
        }
    }

    private var headerSubtitle: String {
        guard let project else { return "先创建一个项目，开始本地监看。" }
        let client = project.client.nonEmpty.map { " · \($0)" } ?? ""
        return "\(project.name)\(client)  ·  \(project.onlineCameraCount)/\(project.cameraSpecs.count) 机在线  ·  \(model.state.settings.monitorSource.title)"
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.cwAmber)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.failureCount > 0 ? "监听需要处理 · 连续失败 \(model.failureCount) 次" : "监听需要处理")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.cwText)
                Text(message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.cwTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if model.state.settings.monitorSource == .qtake && !model.screenCaptureAllowed {
                Button("请求屏幕录制权限") {
                    model.requestScreenPermission()
                }
                .buttonStyle(GhostCapsuleButtonStyle(color: .cwAmber, compact: true))
                Button {
                    model.openScreenRecordingPreferences()
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(IconCapsuleButtonStyle(color: .cwAmber))
                .help("打开系统设置 › 屏幕录制")
            }
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.cwAmber.opacity(0.075))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.cwAmber.opacity(0.23), lineWidth: 0.8)
        )
    }

    // MARK: Source bar

    private var sourceBar: some View {
        GlassCard(padding: 12, radius: 17) {
            HStack(spacing: 14) {
                HStack(spacing: 8) {
                    StatusDot(
                        color: model.isMonitoring ? (model.monitorError == nil ? .cwGreen : .cwAmber) : .cwTextTertiary,
                        pulsing: model.isMonitoring && model.monitorError == nil
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.isMonitoring ? "本地监听运行中" : "尚未开始监听")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.cwText)
                        Text(engineDetail)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.cwTextTertiary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 10)
                barMetric("上次采样", lastPollText)
                barDivider
                barMetric("轮询", "\(Int(model.state.settings.pollInterval.rounded())) 秒")
                barDivider
                barMetric("稳定确认", "\(model.state.settings.confirmations) 次")
                barDivider
                barMetric("本地规则", "\(project?.enabledRules.count ?? 0) 条")
                Spacer(minLength: 8)
                if let pending = model.pendingCandidateText {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.mini).tint(Color.cwAmber)
                        Text(pending)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.cwAmber)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.cwAmber.opacity(0.1)))
                }
                Button {
                    model.sampleNow()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(IconCapsuleButtonStyle(color: .cwTextSecondary))
                .disabled(!model.isMonitoring)
                .help("立即采样一次")
            }
        }
    }

    private var engineDetail: String {
        if let text = model.engine.captureDescription, model.isMonitoring { return text }
        return model.state.settings.monitorSource.detail
    }

    private var lastPollText: String {
        guard let date = model.engine.lastPollAt else { return "—" }
        return TimeFormat.clock(date)
    }

    private var barDivider: some View {
        Rectangle().fill(Color.white.opacity(0.06)).frame(width: 1, height: 25)
    }

    private func barMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color.cwTextTertiary)
            Text(value)
                .font(.cwMono(10.5, weight: .semibold))
                .foregroundStyle(Color.cwTextSecondary)
                .lineLimit(1)
        }
        .fixedSize()
    }

    // MARK: Hero

    private var heroRow: some View {
        HStack(alignment: .top, spacing: 14) {
            TimecodeHeroCard(
                channel: focusedChannel,
                spec: focusedSpec,
                snapshot: focusedSnapshot
            )
            SignalSummaryPanel()
                .frame(width: 322)
        }
    }

    private var focusedChannel: String {
        if let selected = model.selectedChannel, project?.spec(for: selected) != nil { return selected }
        return project?.masterChannel ?? project?.sortedSpecs.first?.channel ?? "A"
    }

    private var focusedSpec: CameraSpec? {
        project?.spec(for: focusedChannel)
    }

    private var focusedSnapshot: CameraSnapshot? {
        project?.snapshots[focusedChannel]
    }

    // MARK: Cameras

    private var camerasSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("机位实时读数")
                        .font(.cwDisplay(17.5, weight: .semibold))
                        .foregroundStyle(Color.cwText)
                    Text("点击卡片，将它设为总览主时间码机位  ·  \(project?.onlineCameraCount ?? 0) 在线")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.cwTextTertiary)
                }
                Spacer()
                Button {
                    showingAddCamera = true
                } label: {
                    Label("添加机位", systemImage: "plus")
                }
                .buttonStyle(GhostCapsuleButtonStyle(color: .cwAmber, compact: true))
                Button {
                    model.section = .cameras
                } label: {
                    Label("管理机位", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(GhostCapsuleButtonStyle(compact: true))
            }

            if let project, !project.sortedSpecs.isEmpty {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(minimum: 320), spacing: 14, alignment: .top),
                        GridItem(.flexible(minimum: 320), spacing: 14, alignment: .top)
                    ],
                    alignment: .leading,
                    spacing: 14
                ) {
                    ForEach(project.sortedSpecs) { spec in
                        Button {
                            model.setMasterChannel(spec.channel)
                        } label: {
                            CameraLiveCard(
                                spec: spec,
                                snapshot: project.snapshots[spec.channel],
                                selected: model.selectedChannel == spec.channel
                            )
                        }
                        .buttonStyle(.plain)
                        .help("将 \(spec.channel) 机设为主时间码机位")
                    }
                }
            } else {
                GlassCard(padding: 24) {
                    VStack(spacing: 10) {
                        Image(systemName: "video.badge.plus")
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(Color.cwAmber)
                        Text("还没有机位")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.cwText)
                        Text("手动添加一个机位，或切到 QTAKE Monitor 让本地解析自动建立机位表。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.cwTextSecondary)
                        Button("添加第一个机位") { showingAddCamera = true }
                            .buttonStyle(PrimaryCapsuleButtonStyle(compact: true))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    // MARK: Telemetry

    private var telemetrySection: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("本机状态")
                        .font(.cwDisplay(17.5, weight: .semibold))
                        .foregroundStyle(Color.cwText)
                    Text("每 3 秒从本机读取一次 · 只在本机显示")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.cwTextTertiary)
                }
                Spacer()
                Text("HOST TELEMETRY")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(Color.cwTextTertiary.opacity(0.75))
            }
            TelemetryStrip()
        }
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 10))
            Text("本地规则先判定，仅检测后的结构化摘要发送给 DeepSeek。画面截图只留在本机。")
                .font(.system(size: 10.5))
            Spacer()
            Text("基准 · \(CameraWacthVersion.qtakeBaseline)")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
        }
        .foregroundStyle(Color.cwTextTertiary)
        .padding(.top, 2)
    }
}

// MARK: - Header controls

private struct SourceMenuButton: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Menu {
            ForEach(MonitorSource.allCases) { source in
                Button {
                    model.setMonitorSource(source)
                } label: {
                    if source == model.state.settings.monitorSource {
                        Label(source.title, systemImage: "checkmark.circle.fill")
                    } else {
                        Label(source.title, systemImage: source.symbol)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: model.state.settings.monitorSource.symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.cwAmber)
                Text(model.state.settings.monitorSource.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.cwTextSecondary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.cwTextTertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.white.opacity(0.045)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.075), lineWidth: 0.8))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("切换本地监听源")
    }
}

private struct SimulatorMenuButton: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Menu {
            Section("注入一次已确认变化") {
                ForEach(SimulatorScenario.allCases) { scenario in
                    Button {
                        model.simulate(scenario)
                    } label: {
                        Label(scenario.title, systemImage: scenario.symbol)
                    }
                }
            }
            Divider()
            Button("重置模拟数据") {
                model.resetSimulatorData()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.cwAmber)
                Text("注入变化")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.cwTextSecondary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.cwTextTertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.white.opacity(0.045)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.075), lineWidth: 0.8))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("在模拟机位模式下注入一次变化，验证本地规则与 DeepSeek 汇报链路")
    }
}

// MARK: - Timecode hero

private struct TimecodeHeroCard: View {
    var channel: String
    var spec: CameraSpec?
    var snapshot: CameraSnapshot?

    private var accent: Color {
        Color(hex: spec?.accentHex ?? CameraSpec.paletteColor(for: channel))
    }

    private var timecodeStatus: (text: String, color: Color, icon: String) {
        guard let snapshot, snapshot.online else {
            return ("无读数", .cwTextTertiary, "minus.circle")
        }
        let colorAbnormal = snapshot.timecodeInk.isAbnormal || snapshot.timecodeLabelInk.isAbnormal
        if colorAbnormal {
            return ("LTC 橙色 · 需交叉验证", .cwRed, "waveform.badge.exclamationmark")
        }
        if snapshot.timecodeMismatch {
            return ("时间码偏离多数派", .cwRed, "arrow.left.arrow.right.circle")
        }
        if snapshot.timecode == nil {
            return ("时间码未读", .cwTextTertiary, "minus.circle")
        }
        return ("时间码正常", .cwGreen, "checkmark.seal.fill")
    }

    private var playbackState: (text: String, color: Color) {
        guard let snapshot, snapshot.online else { return ("离线", .cwTextTertiary) }
        if snapshot.isRecording { return ("录制中", .cwRed) }
        return ("待机", .cwTextSecondary)
    }

    var body: some View {
        GlassCard(
            padding: 20,
            radius: 22,
            highlighted: snapshot?.timecodeMismatch == true || snapshot?.timecodeInk.isAbnormal == true,
            glow: accent
        ) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 10) {
                    ChannelBadge(letter: channel, color: accent, size: 33)
                    VStack(alignment: .leading, spacing: 2) {
                        CWEyebrow(text: "MASTER TIMECODE", color: accent.opacity(0.85))
                        Text(spec?.name ?? "\(channel) 机")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.cwText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 5) {
                        Circle().fill(playbackState.color).frame(width: 5, height: 5)
                        Text(playbackState.text)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(playbackState.color)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.045)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.07), lineWidth: 0.7))
                    HStack(spacing: 5) {
                        Image(systemName: timecodeStatus.icon).font(.system(size: 9, weight: .bold))
                        Text(timecodeStatus.text).font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(timecodeStatus.color)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(timecodeStatus.color.opacity(0.1)))
                    .overlay(Capsule().strokeBorder(timecodeStatus.color.opacity(0.18), lineWidth: 0.7))
                }

                HStack(alignment: .lastTextBaseline, spacing: 12) {
                    Text(snapshot?.timecodeOrDash ?? "—:—:—:—")
                        .font(.system(size: 55, weight: .medium, design: .monospaced))
                        .tracking(0.2)
                        .foregroundStyle(snapshot?.online == false ? Color.cwTextTertiary : Color.cwText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.56)
                        .contentTransition(.numericText())
                    Spacer(minLength: 0)
                    WaveformMini(color: accent)
                        .frame(width: 72, height: 30)
                        .padding(.bottom, 6)
                }

                HStack(spacing: 0) {
                    heroMetric("FRAME RATE", snapshot?.formattedFPS ?? "—", suffix: "fps")
                    heroSeparator
                    heroMetric("SHOOTING FORMAT", snapshot?.format ?? "—", suffix: nil)
                    heroSeparator
                    heroMetric("CARD LEFT", snapshot?.remainingText ?? "—", suffix: "h")
                    heroSeparator
                    heroMetric("FILE", snapshot?.fileLabel ?? "—", suffix: nil)
                }
            }
        }
    }

    private var heroSeparator: some View {
        Rectangle().fill(Color.white.opacity(0.06)).frame(width: 1, height: 26).padding(.horizontal, 13)
    }

    private func heroMetric(_ label: String, _ value: String, suffix: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            CWEyebrow(text: label)
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value)
                    .font(.cwMono(12.5, weight: .semibold))
                    .foregroundStyle(Color.cwText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let suffix {
                    Text(suffix)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Color.cwTextTertiary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WaveformMini: View {
    var color: Color
    private let heights: [CGFloat] = [0.25, 0.5, 0.32, 0.82, 0.55, 0.95, 0.6, 0.38, 0.72, 0.48, 0.9, 0.33, 0.68, 0.42, 0.76, 0.27]

    var body: some View {
        GeometryReader { geometry in
            HStack(alignment: .center, spacing: 3) {
                ForEach(heights.indices, id: \.self) { index in
                    Capsule()
                        .fill(color.opacity(0.28 + Double(heights[index]) * 0.55))
                        .frame(width: 2.2, height: max(3, geometry.size.height * heights[index]))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        }
    }
}

// MARK: - Signal summary panel

private struct SignalSummaryPanel: View {
    @EnvironmentObject private var model: AppModel

    private var project: Project? { model.activeProject }

    var body: some View {
        let total = project?.cameraSpecs.count ?? 0
        let online = project?.onlineCameraCount ?? 0
        let enabled = project?.enabledRules.count ?? 0
        let latest = project?.latestReport
        let latestSeverity = latest?.findings.map(\.severity).max()

        return GlassCard(padding: 12, radius: 22) {
            VStack(spacing: 10) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                    SignalTile(
                        icon: "video.fill",
                        label: "在线机位",
                        value: "\(online)",
                        suffix: "/ \(total)",
                        meta: total == 0 ? "还没添加机位" : "本地实时读数",
                        tint: .cwCyan
                    )
                    SignalTile(
                        icon: "shield.lefthalf.filled",
                        label: "本地规则",
                        value: "\(enabled)",
                        suffix: "条",
                        meta: "全部在 Mac 判定",
                        tint: .cwAmber
                    )
                    SignalTile(
                        icon: "sparkles",
                        label: "DeepSeek",
                        value: model.apiKeyConfigured ? "就绪" : "待配置",
                        suffix: nil,
                        meta: model.apiKeyConfigured
                            ? "\(model.state.settings.reportGranularity.label)精度 · 检测后调用"
                            : "在「集成」保存 API Key",
                        tint: model.apiKeyConfigured ? .cwGreen : .cwAmber
                    )
                    Button {
                        if latest != nil { model.section = .reports } else { model.createManualReport() }
                    } label: {
                        SignalTile(
                            icon: "doc.text.image",
                            label: "最近汇报",
                            value: latest == nil ? "尚无" : "已生成",
                            suffix: nil,
                            meta: latest == nil ? "点击生成巡检" : "\(TimeFormat.relative(latest?.createdAt ?? Date())) · \(latest?.provider.label ?? "")",
                            tint: latestSeverity == .critical ? .cwRed : .cwViolet
                        )
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    model.createManualReport()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill").font(.system(size: 10))
                        Text("生成一次巡检汇报")
                            .font(.system(size: 11.5, weight: .semibold))
                        Spacer()
                        Text("DeepSeek")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color.cwTextTertiary)
                    }
                    .foregroundStyle(Color.cwTextSecondary)
                    .padding(.horizontal, 10)
                    .frame(height: 31)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.04)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.06), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .help("用当前机位快照生成一次巡检汇报；检测事件会自动创建汇报")
            }
        }
    }
}

private struct SignalTile: View {
    var icon: String
    var label: String
    var value: String
    var suffix: String?
    var meta: String
    var tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(tint)
                CWEyebrow(text: label)
                Spacer(minLength: 0)
            }
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value)
                    .font(.cwDisplay(19, weight: .semibold))
                    .foregroundStyle(Color.cwText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                if let suffix {
                    Text(suffix)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.cwTextTertiary)
                }
            }
            Text(meta)
                .font(.system(size: 9.5))
                .foregroundStyle(Color.cwTextTertiary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
        .subCard(radius: 14)
    }
}

// MARK: - Live camera card

struct ChannelBadge: View {
    var letter: String
    var color: Color
    var size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [color.opacity(0.28), color.opacity(0.1)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                .strokeBorder(color.opacity(0.38), lineWidth: 0.8)
            Text(letter)
                .font(.system(size: size * 0.4, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
        }
        .frame(width: size, height: size)
    }
}

struct CameraLiveCard: View {
    var spec: CameraSpec
    var snapshot: CameraSnapshot?
    var selected: Bool

    private var accent: Color { Color(hex: spec.accentHex) }

    private var status: (label: String, color: Color) {
        guard let snapshot, snapshot.online else {
            return snapshot == nil ? ("等待采样", .cwTextTertiary) : ("离线", .cwRed)
        }
        if snapshot.isRecording { return ("录制中", .cwRed) }
        return ("待机", .cwTextSecondary)
    }

    private var timecodeColor: Color {
        guard let snapshot, snapshot.online else { return .cwTextTertiary }
        if snapshot.timecodeInk.isAbnormal || snapshot.timecodeLabelInk.isAbnormal || snapshot.timecodeMismatch {
            return .cwRed
        }
        return .cwGreen
    }

    private var timecodeLabel: String {
        guard let snapshot, snapshot.online else { return "无时间码读数" }
        let colorAbnormal = snapshot.timecodeInk.isAbnormal || snapshot.timecodeLabelInk.isAbnormal
        if colorAbnormal { return "LTC 橙色 · 需交叉验证" }
        if snapshot.timecodeMismatch { return "时间码偏离多数派" }
        if snapshot.timecode == nil { return "时间码未读" }
        return "时间码正常（白）"
    }

    var body: some View {
        GlassCard(padding: 15, radius: 20, highlighted: selected, glow: selected ? accent : nil) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 9) {
                    ChannelBadge(letter: spec.channel, color: accent, size: 33)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(spec.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.cwText)
                                .lineLimit(1)
                            if selected {
                                Text("MASTER")
                                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                    .tracking(0.7)
                                    .foregroundStyle(accent)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(accent.opacity(0.12)))
                            }
                        }
                        Text(spec.cameraModel.nonEmpty ?? "机型待设置")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.cwTextTertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 5) {
                        Circle().fill(status.color).frame(width: 5, height: 5)
                        Text(status.label)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(status.color)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.04)))
                }

                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        CWEyebrow(text: "卡余量")
                        HStack(alignment: .lastTextBaseline, spacing: 3) {
                            Text(snapshot?.remainingText ?? "—")
                                .font(.cwMono(31, weight: .semibold))
                                .foregroundStyle(snapshot?.online == false ? Color.cwTextTertiary : Color.cwText)
                            Text("h")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color.cwTextTertiary)
                        }
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 3) {
                        CWEyebrow(text: "TIMECODE")
                        Text(snapshot?.timecodeOrDash ?? "—:—:—:—")
                            .font(.cwMono(17, weight: .semibold))
                            .foregroundStyle(snapshot?.online == false ? Color.cwTextTertiary : Color.cwText)
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            Circle().fill(timecodeColor).frame(width: 4.5, height: 4.5)
                            Text(timecodeLabel)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(timecodeColor.opacity(0.95))
                                .lineLimit(1)
                        }
                    }
                }

                let fraction = min(1, Double(snapshot?.remainingMinutes ?? 0) / 60.0)
                ThinProgressBar(fraction: fraction, color: accent, height: 4)

                HStack(spacing: 6) {
                    miniTag(snapshot?.formattedFPS ?? "—", icon: "speedometer")
                    miniTag(snapshot?.format ?? "格式未读", icon: "camera.aperture")
                    Spacer(minLength: 4)
                    Text(snapshot?.fileLabel ?? "—")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.cwTextTertiary)
                        .lineLimit(1)
                }
            }
        }
        .opacity(snapshot?.online == false ? 0.72 : 1)
    }

    private func miniTag(_ text: String, icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(Color.cwTextTertiary)
            Text(text)
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Color.cwTextSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.045)))
    }
}

// MARK: - Host telemetry strip

private struct TelemetryStrip: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        GlassCard(padding: 14, radius: 18) {
            HStack(spacing: 16) {
                telemetryCell(
                    icon: "cpu",
                    label: "CPU",
                    value: String(format: "%.0f%%", model.telemetry.cpuPercent),
                    detail: "实时占用",
                    tint: .cwCyan
                ) {
                    Sparkline(values: model.cpuHistory.isEmpty ? [0, 0, 0] : model.cpuHistory, color: .cwCyan, lineWidth: 1.4)
                        .frame(height: 24)
                }
                telemetryDivider
                telemetryCell(
                    icon: "memorychip",
                    label: "内存",
                    value: String(format: "%.1f / %.0f GB", model.telemetry.memoryUsedGB, model.telemetry.memoryTotalGB),
                    detail: "\(Int(model.telemetry.memoryFraction * 100))% 已使用",
                    tint: .cwAmber
                ) {
                    ThinProgressBar(fraction: model.telemetry.memoryFraction, color: .cwAmber, height: 4)
                }
                telemetryDivider
                telemetryCell(
                    icon: "internaldrive",
                    label: "磁盘",
                    value: String(format: "%.0f / %.0f GB", model.telemetry.diskUsedGB, model.telemetry.diskTotalGB),
                    detail: "\(Int(model.telemetry.diskFraction * 100))% 已使用",
                    tint: .cwViolet
                ) {
                    ThinProgressBar(fraction: model.telemetry.diskFraction, color: .cwViolet, height: 4)
                }
                telemetryDivider
                telemetryCell(
                    icon: "power",
                    label: "运行时间",
                    value: model.telemetry.uptimeText,
                    detail: "自 Mac 启动以来",
                    tint: .cwGreen
                ) {
                    HStack(spacing: 4) {
                        ForEach(0..<10, id: \.self) { index in
                            Capsule()
                                .fill(index < 8 ? Color.cwGreen.opacity(0.55 + Double(index) * 0.03) : Color.white.opacity(0.07))
                                .frame(height: 4)
                        }
                    }
                }
            }
        }
    }

    private var telemetryDivider: some View {
        Rectangle().fill(Color.white.opacity(0.055)).frame(width: 1, height: 48)
    }

    private func telemetryCell<Graphic: View>(
        icon: String,
        label: String,
        value: String,
        detail: String,
        tint: Color,
        @ViewBuilder graphic: () -> Graphic
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(tint)
                CWEyebrow(text: label)
                Spacer(minLength: 2)
                Text(detail)
                    .font(.system(size: 9))
                    .foregroundStyle(Color.cwTextTertiary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.cwMono(14, weight: .semibold))
                .foregroundStyle(Color.cwText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            graphic()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
