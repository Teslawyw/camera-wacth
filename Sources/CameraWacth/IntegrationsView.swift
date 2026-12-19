import AppKit
import SwiftUI
import CameraWacthCore

struct IntegrationsView: View {
    @EnvironmentObject private var model: AppModel

    @State private var apiKeyDraft = ""
    @State private var revealKey = false
    @State private var obsPasswordDraft = ""

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 15) {
                PageHeader(
                    eyebrow: "CAMERA WATCH / INTEGRATIONS",
                    title: "集成",
                    subtitle: "连接 QTAKE 本地抓帧、DeepSeek 检测后汇报，以及后续工作流。凭据与画面都留在这台 Mac。"
                ) {
                    ChipLabel(text: "LOCAL FIRST · SECRETS IN KEYCHAIN", color: .cwGreen, icon: "lock.fill")
                }

                qtakeCard
                deepSeekCard

                HStack(alignment: .top, spacing: 14) {
                    yueliuCard
                    obsCard
                }

                hardwareCard
                footer
            }
            .padding(.horizontal, CWMetrics.pagePadding)
            .padding(.top, 28)
            .padding(.bottom, 34)
        }
        .onAppear {
            model.refreshScreenPermission()
        }
    }

    // MARK: - QTAKE source

    private var qtakeCard: some View {
        GlassCard(padding: 17, radius: 21) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .top, spacing: 11) {
                    integrationIcon("rectangle.inset.filled.and.person.filled", tint: .cwCyan)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("QTAKE Monitor · 本地监看源")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.cwText)
                        Text("ScreenCaptureKit 单窗口抓帧 + Vision 中英 OCR。监听规则永远在 Mac 本地判定。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.cwTextSecondary)
                    }
                    Spacer(minLength: 10)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(model.screenCaptureAllowed ? Color.cwGreen : Color.cwAmber)
                            .frame(width: 6, height: 6)
                        Text(model.screenCaptureAllowed ? "屏幕录制已允许" : "屏幕录制未允许")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(model.screenCaptureAllowed ? Color.cwGreen : Color.cwAmber)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill((model.screenCaptureAllowed ? Color.cwGreen : Color.cwAmber).opacity(0.09)))
                    .overlay(Capsule().strokeBorder((model.screenCaptureAllowed ? Color.cwGreen : Color.cwAmber).opacity(0.16), lineWidth: 0.7))
                }

                Rectangle().fill(Color.white.opacity(0.055)).frame(height: 1)

                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        CWEyebrow(text: "抓帧权限")
                        Text(model.screenCaptureAllowed
                             ? "已获得屏幕录制权限。QTAKE 窗口可以退到后方；请保持窗口模式与实时画面，不用原生全屏。"
                             : "macOS 要求 App 获得 TCC 屏幕录制权限。授予后通常需要重新打开 Camera Wacth。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.cwTextSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 7) {
                            if !model.screenCaptureAllowed {
                                Button("请求屏幕录制权限") { model.requestScreenPermission() }
                                    .buttonStyle(GhostCapsuleButtonStyle(color: .cwAmber, compact: true))
                            }
                            Button("系统设置") { model.openScreenRecordingPreferences() }
                                .buttonStyle(GhostCapsuleButtonStyle(compact: true))
                            Button("刷新状态") { model.refreshScreenPermission() }
                                .buttonStyle(GhostCapsuleButtonStyle(compact: true))
                        }
                        HStack(spacing: 7) {
                            dotLine("抓取：ScreenCaptureKit")
                            dotLine("识别：Vision 中 / 英")
                            dotLine("轮询 \(Int(model.state.settings.pollInterval.rounded())) 秒 · 两次确认")
                        }
                        .padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Rectangle().fill(Color.white.opacity(0.055)).frame(width: 1, height: 108)

                    VStack(alignment: .leading, spacing: 8) {
                        CWEyebrow(text: "监听源")
                        HStack(spacing: 8) {
                            ForEach(MonitorSource.allCases) { source in
                                SourceOptionButton(source: source)
                            }
                        }
                        Text("切换监听源会静默重建当前项目基线，避免跨源读数差造成误报。")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.cwTextTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - DeepSeek

    private var deepSeekCard: some View {
        GlassCard(padding: 17, radius: 21) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .top, spacing: 11) {
                    integrationIcon("sparkles", tint: .cwViolet)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("DeepSeek · 检测后汇报")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.cwText)
                        Text("每个本地规则事件自动生成汇报；低 / 中 / 高三档精度改变提示词详细度与输出预算。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.cwTextSecondary)
                    }
                    Spacer(minLength: 10)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(model.apiKeyConfigured ? Color.cwGreen : Color.cwAmber)
                            .frame(width: 6, height: 6)
                        Text(model.apiKeyConfigured ? "API Key 已配置" : "API Key 未配置")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(model.apiKeyConfigured ? Color.cwGreen : Color.cwAmber)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill((model.apiKeyConfigured ? Color.cwGreen : Color.cwAmber).opacity(0.09)))
                    .overlay(Capsule().strokeBorder((model.apiKeyConfigured ? Color.cwGreen : Color.cwAmber).opacity(0.16), lineWidth: 0.7))
                }

                Rectangle().fill(Color.white.opacity(0.055)).frame(height: 1)

                LabeledField(label: "API Key · 当前来源：\(model.apiKeySourceText)") {
                    HStack(spacing: 7) {
                        Group {
                            if revealKey {
                                TextField("sk-…", text: $apiKeyDraft)
                            } else {
                                SecureField("sk-…", text: $apiKeyDraft)
                            }
                        }
                        .textFieldStyle(CWTextFieldStyle())
                        Button {
                            revealKey.toggle()
                        } label: {
                            Image(systemName: revealKey ? "eye.slash.fill" : "eye.fill")
                        }
                        .buttonStyle(IconCapsuleButtonStyle())
                        .help(revealKey ? "隐藏输入" : "显示输入")
                        Button("保存 Key") {
                            model.saveAPIKey(apiKeyDraft)
                            if model.apiKeyConfigured { apiKeyDraft = "" }
                        }
                        .buttonStyle(PrimaryCapsuleButtonStyle(compact: true))
                        .disabled(apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .opacity(apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                        Button("移除") {
                            model.removeAPIKey()
                        }
                        .buttonStyle(GhostCapsuleButtonStyle(color: .cwRed, compact: true))
                        .disabled(!model.apiKeyConfigured)
                    }
                }
                if let note = model.apiKeyStorageNote {
                    Text(note)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.cwAmber)
                }

                HStack(alignment: .top, spacing: 12) {
                    LabeledField(label: "接口地址") {
                        TextField("https://api.deepseek.com", text: settingBinding(\.deepSeekBaseURL))
                            .textFieldStyle(CWTextFieldStyle())
                    }
                    LabeledField(label: "模型") {
                        TextField("deepseek-chat", text: settingBinding(\.deepSeekModel))
                            .textFieldStyle(CWTextFieldStyle())
                    }
                    .frame(width: 180)
                }

                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        CWEyebrow(text: "汇报精度")
                        PrecisionPicker()
                    }
                    Toggle(isOn: settingBinding(\.autoGenerateReports)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("自动调用 DeepSeek 生成汇报")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.cwText)
                            Text("关闭后仍会生成并保存本地确定性简报")
                                .font(.system(size: 10))
                                .foregroundStyle(Color.cwTextTertiary)
                        }
                    }
                    .toggleStyle(.switch)
                    .tint(Color.cwAmber)
                    Spacer(minLength: 8)
                    Button {
                        Task { await model.testDeepSeekConnection() }
                    } label: {
                        HStack(spacing: 6) {
                            if model.isTestingDeepSeek {
                                ProgressView().controlSize(.mini).scaleEffect(0.7)
                            } else {
                                Image(systemName: "antenna.radiowaves.left.and.right").font(.system(size: 10))
                            }
                            Text(model.isTestingDeepSeek ? "连接中…" : "测试连接")
                        }
                    }
                    .buttonStyle(GhostCapsuleButtonStyle(color: .cwAmber, compact: true))
                    .disabled(model.isTestingDeepSeek)
                }

                if let message = model.deepSeekTestMessage {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: message.contains("成功") ? "checkmark.circle.fill" : "info.circle.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(message)
                            .font(.system(size: 10.5))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(message.contains("成功") ? Color.cwGreen : Color.cwAmber)
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .subCard(radius: 11)
                }

                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.cwGreen)
                        .padding(.top, 1)
                    Text("API Key 仅存登录钥匙串，不写入 state.json、日志或导出文件夹。发送给 DeepSeek 的内容只包含检测事件与机位结构化读数（时间码、卡余量、帧率、格式等），不包含画面截图。")
                        .font(.system(size: 10.5))
                        .lineSpacing(2)
                        .foregroundStyle(Color.cwTextTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Yueliu & OBS

    private var yueliuCard: some View {
        GlassCard(padding: 16, radius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    integrationIcon("shippingbox.fill", tint: .cwAmber)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("阅流拍摄 · 交接桥")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.cwText)
                        Text("本地证据 → 可审阅交接包")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.cwTextSecondary)
                    }
                    Spacer()
                    Button("打开阅流页") { model.section = .yueliu }
                        .buttonStyle(GhostCapsuleButtonStyle(color: .cwAmber, compact: true))
                }
                Rectangle().fill(Color.white.opacity(0.055)).frame(height: 1)
                integrationBullet("本地观察时间线、基线、事件与汇报", good: true)
                integrationBullet("导出 manifest.json + report.md + 本机证据图", good: true)
                integrationBullet("阅流公开 API 凭据未提供；不伪造云端回执", good: false)
            }
        }
    }

    private var obsCard: some View {
        GlassCard(padding: 16, radius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    integrationIcon("dot.radiowaves.left.and.right", tint: .cwCyan)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("OBS · WebSocket v5")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.cwText)
                        Text("只读连接 · 录制 / 直播状态")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.cwTextSecondary)
                    }
                    Spacer()
                    Text(model.obsStatus == nil ? "未连接" : "状态已读取")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(model.obsStatus == nil ? Color.cwTextTertiary : Color.cwGreen)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Capsule().fill((model.obsStatus == nil ? Color.white : Color.cwGreen).opacity(0.07)))
                }
                Rectangle().fill(Color.white.opacity(0.055)).frame(height: 1)
                HStack(alignment: .bottom, spacing: 7) {
                    LabeledField(label: "主机") {
                        TextField("127.0.0.1", text: settingBinding(\.obsHost))
                            .textFieldStyle(CWTextFieldStyle())
                    }
                    .frame(width: 122)
                    LabeledField(label: "端口") {
                        TextField("4455", value: settingBinding(\.obsPort), format: .number.grouping(.never))
                            .textFieldStyle(CWTextFieldStyle())
                    }
                    .frame(width: 68)
                    LabeledField(label: "密码 · \(model.obsPasswordConfigured ? "已保存" : "可选")") {
                        SecureField("填入后连接时保存", text: $obsPasswordDraft)
                            .textFieldStyle(CWTextFieldStyle())
                    }
                    Button {
                        if !obsPasswordDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            model.saveOBSPassword(obsPasswordDraft)
                            obsPasswordDraft = ""
                        }
                        Task { await model.testOBSConnection() }
                    } label: {
                        HStack(spacing: 5) {
                            if model.isTestingOBS {
                                ProgressView().controlSize(.mini).scaleEffect(0.65)
                            } else {
                                Image(systemName: "link").font(.system(size: 9.5, weight: .bold))
                            }
                            Text(model.isTestingOBS ? "连接中" : "连接并读取")
                        }
                    }
                    .buttonStyle(GhostCapsuleButtonStyle(color: .cwCyan, compact: true))
                    .disabled(model.isTestingOBS)
                }
                if let message = model.obsStatusMessage {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: model.obsStatus == nil ? "info.circle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .padding(.top, 1)
                        Text(message)
                            .font(.system(size: 10))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        if model.obsPasswordConfigured {
                            Button("清除密码") { model.clearOBSPassword() }
                                .buttonStyle(.plain)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(Color.cwTextTertiary)
                        }
                    }
                    .foregroundStyle(model.obsStatus == nil ? Color.cwAmber : Color.cwGreen)
                }
                Text("在 OBS「工具 › WebSocket 服务器设置」启用服务器后读取状态。只读操作：不会开始/停止 OBS 录制或推流。")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.cwTextTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Hardware

    private var hardwareCard: some View {
        GlassCard(padding: 16, radius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    integrationIcon("cpu.fill", tint: .cwTextSecondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("硬件扩展 · 路线图")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.cwText)
                        Text("按立项纲领，硬件支持不阻塞 0.0.0；先把本地规则与汇报闭环做扎实。")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.cwTextSecondary)
                    }
                    Spacer()
                    ChipLabel(text: "后续版本", color: .cwTextSecondary, icon: "clock")
                }
                HStack(spacing: 7) {
                    ForEach(["Blackmagic ATEM", "NDI", "时间码发生器", "录机 / 采集卡", "Tentacle Sync"], id: \.self) { item in
                        Text(item)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.cwTextTertiary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.white.opacity(0.035)))
                    }
                    Spacer()
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Image(systemName: "folder.fill")
                .font(.system(size: 10))
            Text("所有集成配置在本机；API Key 在登录钥匙串。")
                .font(.system(size: 10.5))
            Spacer()
            Button("打开数据目录") { model.openDataDirectory() }
                .buttonStyle(GhostCapsuleButtonStyle(compact: true))
        }
        .foregroundStyle(Color.cwTextTertiary)
    }

    // MARK: - Helpers

    private func settingBinding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { model.state.settings[keyPath: keyPath] },
            set: { model.state.settings[keyPath: keyPath] = $0 }
        )
    }

    private func integrationIcon(_ name: String, tint: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(tint.opacity(0.12))
            Image(systemName: name)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: 38, height: 38)
    }

    private func dotLine(_ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(Color.cwGreen.opacity(0.8)).frame(width: 4, height: 4)
            Text(text)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Color.cwTextTertiary)
        }
    }

    private func integrationBullet(_ text: String, good: Bool) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: good ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(good ? Color.cwGreen : Color.cwTextTertiary)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 10.5))
                .foregroundStyle(Color.cwTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct SourceOptionButton: View {
    @EnvironmentObject private var model: AppModel
    let source: MonitorSource

    private var selected: Bool { model.state.settings.monitorSource == source }

    var body: some View {
        Button {
            model.setMonitorSource(source)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: source.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected ? Color.cwAmber : Color.cwTextTertiary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.cwText)
                    Text(source == .qtake ? "ScreenCaptureKit · 本地 OCR" : "内置样例 · 可注入变化")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.cwTextTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(selected ? Color.cwAmber : Color.cwTextTertiary.opacity(0.6))
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? Color.cwAmber.opacity(0.075) : Color.white.opacity(0.03)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(selected ? Color.cwAmber.opacity(0.34) : Color.white.opacity(0.055), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }
}
