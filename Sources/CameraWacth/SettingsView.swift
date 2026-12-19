import SwiftUI
import CameraWacthCore

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 15) {
                PageHeader(
                    eyebrow: "CAMERA WATCH / SETTINGS & CHARTER",
                    title: "设置",
                    subtitle: "调整采样与确认节奏，查看本地数据，以及始终优先的产品纲领。"
                ) {
                    ChipLabel(text: "VERSION \(CameraWacthVersion.version) · \(CameraWacthVersion.qtakeBaseline)", color: .cwAmber, icon: "flag.fill")
                }

                samplingCard
                behaviorCard
                charterCard
                dataCard
                footer
            }
            .padding(.horizontal, CWMetrics.pagePadding)
            .padding(.top, 28)
            .padding(.bottom, 34)
        }
    }

    // MARK: - Sampling

    private var samplingCard: some View {
        GlassCard(padding: 17, radius: 21) {
            VStack(alignment: .leading, spacing: 13) {
                sectionHeader(
                    icon: "timer",
                    tint: .cwAmber,
                    title: "监听与确认",
                    subtitle: "默认 5 秒抓帧、连续 2 次一致确认。QTAKE 宽版 2×2 Quad 与竖排单列使用同一套几何无关解析。"
                )
                HStack(alignment: .top, spacing: 10) {
                    settingDoubleStepper(
                        label: "轮询间隔",
                        valueText: "\(Int(model.state.settings.pollInterval.rounded())) 秒",
                        caption: "每轮一次抓帧 + 本地 OCR，不调用模型。",
                        binding: settingBinding(\.pollInterval),
                        range: 1...60,
                        step: 1
                    )
                    settingIntStepper(
                        label: "一致确认",
                        valueText: "\(model.state.settings.confirmations) 次",
                        caption: "新读数必须连续一致才会提交给规则引擎。",
                        binding: settingBinding(\.confirmations),
                        range: 1...5,
                        step: 1
                    )
                    settingIntStepper(
                        label: "健康失败上限",
                        valueText: "\(model.state.settings.maxConsecutiveFailures) 次",
                        caption: "达到上限后生成「监看源中断」系统汇报，并继续重试。",
                        binding: settingBinding(\.maxConsecutiveFailures),
                        range: 3...30,
                        step: 1
                    )
                }
            }
        }
    }

    private func settingIntStepper(
        label: String,
        valueText: String,
        caption: String,
        binding: Binding<Int>,
        range: ClosedRange<Int>,
        step: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            CWEyebrow(text: label)
            Text(valueText)
                .font(.cwMono(18, weight: .semibold))
                .foregroundStyle(Color.cwText)
            HStack(spacing: 7) {
                Text("调整")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.cwTextSecondary)
                Spacer()
                stepButton("minus") { binding.wrappedValue = max(range.lowerBound, binding.wrappedValue - step) }
                stepButton("plus") { binding.wrappedValue = min(range.upperBound, binding.wrappedValue + step) }
            }
            Text(caption)
                .font(.system(size: 10.5))
                .lineSpacing(2)
                .foregroundStyle(Color.cwTextTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .subCard(radius: 14)
    }

    private func settingDoubleStepper(
        label: String,
        valueText: String,
        caption: String,
        binding: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            CWEyebrow(text: label)
            Text(valueText)
                .font(.cwMono(18, weight: .semibold))
                .foregroundStyle(Color.cwText)
            HStack(spacing: 7) {
                Text("调整")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.cwTextSecondary)
                Spacer()
                stepButton("minus") { binding.wrappedValue = max(range.lowerBound, binding.wrappedValue - step) }
                stepButton("plus") { binding.wrappedValue = min(range.upperBound, binding.wrappedValue + step) }
            }
            Text(caption)
                .font(.system(size: 10.5))
                .lineSpacing(2)
                .foregroundStyle(Color.cwTextTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .subCard(radius: 14)
    }

    private func stepButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(Color.cwTextSecondary)
                .frame(width: 25, height: 25)
                .background(Circle().fill(Color.white.opacity(0.06)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Behavior

    private var behaviorCard: some View {
        GlassCard(padding: 17, radius: 21) {
            VStack(alignment: .leading, spacing: 13) {
                sectionHeader(
                    icon: "switch.2",
                    tint: .cwCyan,
                    title: "行为与提醒",
                    subtitle: "通知、自动收录与汇报精度。DeepSeek API Key 与连接测试在「集成」页。"
                )
                VStack(spacing: 0) {
                    toggleRow(
                        icon: "bell.badge.fill",
                        tint: .cwAmber,
                        title: "本地通知与提示音",
                        subtitle: "检测事件生成汇报时提醒；通知权限由 macOS 控制。",
                        binding: settingBinding(\.notificationsEnabled)
                    )
                    rowDivider
                    toggleRow(
                        icon: "eye.fill",
                        tint: .cwCyan,
                        title: "自动收录新机位",
                        subtitle: "当前项目出现未知通道时自动加入机位表；关闭后只发一次新机位事件。",
                        binding: Binding(
                            get: { model.activeProject?.autoDiscoverNewCameras ?? true },
                            set: { newValue in
                                guard let index = model.activeProjectIndex else { return }
                                model.state.projects[index].autoDiscoverNewCameras = newValue
                            }
                        )
                    )
                    rowDivider
                    HStack(spacing: 11) {
                        Image(systemName: "dial.high.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.cwViolet)
                            .frame(width: 28, height: 28)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.cwViolet.opacity(0.11)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("当前汇报精度")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.cwText)
                            Text("影响下一次 / 重新生成的 DeepSeek 汇报字数、发现数与建议数。")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.cwTextTertiary)
                        }
                        Spacer()
                        PrecisionPicker()
                    }
                    .padding(.vertical, 9)
                    rowDivider
                    HStack(spacing: 11) {
                        Image(systemName: "hand.raised.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.cwGreen)
                            .frame(width: 28, height: 28)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.cwGreen.opacity(0.11)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("数据最小化 · 始终开启")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.cwText)
                            Text("DeepSeek 只收到结构化文本摘要，不接收画面截图；截图仅保存在本机证据目录。")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.cwTextTertiary)
                        }
                        Spacer()
                        ChipLabel(text: "仅结构化", color: .cwGreen, icon: "lock.fill")
                    }
                    .padding(.vertical, 9)
                }
            }
        }
    }

    private var rowDivider: some View {
        Rectangle().fill(Color.white.opacity(0.055)).frame(height: 1)
    }

    private func toggleRow(icon: String, tint: Color, title: String, subtitle: String, binding: Binding<Bool>) -> some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.11)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.cwText)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.cwTextTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            Toggle("", isOn: binding)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Color.cwAmber)
        }
        .padding(.vertical, 9)
    }

    // MARK: - Charter

    private var charterCard: some View {
        GlassCard(padding: 18, radius: 22, highlighted: true, glow: .cwAmber) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .top, spacing: 11) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.cwAmber.opacity(0.13))
                        Image(systemName: "flag.checkered")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.cwAmber)
                    }
                    .frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Camera Wacth 立项目标 · 始终优先")
                            .font(.cwDisplay(16, weight: .semibold))
                            .foregroundStyle(Color.cwText)
                        Text("从 QTAKE Monitor Watch 1209 出发 · 版本从 0.0.0 迭代 · 任何新迭代都不得遗忘这份纲领")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.cwTextSecondary)
                    }
                    Spacer()
                    Text("CHARTER v1")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(Color.cwAmber.opacity(0.85))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.cwAmber.opacity(0.09)))
                }

                VStack(alignment: .leading, spacing: 0) {
                    charterRow(number: "01", title: "做成独立 APP", detail: "macOS 是首要目标，iOS 是配套；macOS UI 参考 Stats / State 状态监看，iOS UI 参考 Sidus Audio。先交付可运行的 macOS 0.0.0。")
                    charterDivider
                    charterRow(number: "02", title: "监听规则本地运行、可增删改", detail: "可手动添加或减少摄影机；依据存储卡时长、拍摄格式、帧率、时间码颜色与多机位时间码交叉对比。抓帧与 OCR 都在本机。")
                    charterDivider
                    charterRow(number: "03", title: "每次检测汇报调用 DeepSeek API", detail: "汇报精细度支持高 / 中 / 低。没有 Key 或接口失败时，状态必须明确标出并保留本地确定性简报，不伪装成 AI 生成。")
                    charterDivider
                    charterRow(number: "04", title: "项目、阅流、OBS 与硬件", detail: "项目创立、本地阅流交接包与 OBS WebSocket 只读状态已落地；硬件支持按优先级排入后续，不阻塞核心闭环。")
                }

                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.cwAmber)
                        .padding(.top, 1)
                    Text("如果后续迭代的目标超出这份纲领，必须先向用户汇报并请求批准，不允许悄然改变范围。纲领同时保存在仓库的 docs/PROJECT_CHARTER.md。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.cwTextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .subCard(radius: 12, accent: .cwAmber)
            }
        }
    }

    private var charterDivider: some View {
        Rectangle().fill(Color.white.opacity(0.05)).frame(height: 1).padding(.leading, 39)
    }

    private func charterRow(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Text(number)
                .font(.cwMono(10.5, weight: .bold))
                .foregroundStyle(Color.cwAmber)
                .frame(width: 28, height: 22)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.cwAmber.opacity(0.09)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.cwText)
                Text(detail)
                    .font(.system(size: 11))
                    .lineSpacing(2)
                    .foregroundStyle(Color.cwTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 9)
    }

    // MARK: - Data

    private var dataCard: some View {
        let projects = model.state.projects
        let reports = projects.reduce(0) { $0 + $1.reports.count }
        let events = projects.reduce(0) { $0 + $1.events.count }
        let cameras = projects.reduce(0) { $0 + $1.cameraSpecs.count }
        return GlassCard(padding: 17, radius: 21) {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeader(
                    icon: "internaldrive.fill",
                    tint: .cwViolet,
                    title: "本机数据",
                    subtitle: "状态、基线与证据只写入本机 Application Support；导出需要你主动点击。"
                )
                HStack(spacing: 8) {
                    dataMetric("项目", "\(projects.count)")
                    dataMetric("机位", "\(cameras)")
                    dataMetric("事件", "\(events)")
                    dataMetric("汇报", "\(reports)")
                }
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        CWEyebrow(text: "数据目录")
                        Text(model.store.directoryURL.path)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.cwTextSecondary)
                            .lineLimit(2)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Button("打开数据目录") { model.openDataDirectory() }
                        .buttonStyle(GhostCapsuleButtonStyle(compact: true))
                    Button("打开 Exports") {
                        try? FileManager.default.createDirectory(at: model.store.exportDirectoryURL, withIntermediateDirectories: true)
                        model.reveal(model.store.exportDirectoryURL)
                    }
                    .buttonStyle(GhostCapsuleButtonStyle(compact: true))
                }
                .padding(11)
                .subCard(radius: 13)
            }
        }
    }

    private func dataMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color.cwTextTertiary)
            Text(value)
                .font(.cwMono(16, weight: .semibold))
                .foregroundStyle(Color.cwText)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .subCard(radius: 12)
    }

    private var footer: some View {
        HStack {
            Text("Camera Wacth \(CameraWacthVersion.version) · 基于 \(CameraWacthVersion.qtakeBaseline) 的本地解析与基线逻辑")
                .font(.system(size: 10))
                .foregroundStyle(Color.cwTextTertiary)
            Spacer()
            Text("本地优先 · 可审计 · 不自作主张上传")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.cwTextTertiary)
        }
        .padding(.horizontal, 3)
    }

    private func sectionHeader(icon: String, tint: Color, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(tint.opacity(0.12))
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.cwText)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.cwTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func settingBinding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { model.state.settings[keyPath: keyPath] },
            set: { model.state.settings[keyPath: keyPath] = $0 }
        )
    }
}
