import SwiftUI
import CameraWacthCore

private struct SheetTitle: View {
    var icon: String
    var title: String
    var subtitle: String
    var tint: Color = .cwAmber

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint.opacity(0.14))
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.cwDisplay(20, weight: .semibold))
                    .foregroundStyle(Color.cwText)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.cwTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct SheetButtonRow: View {
    var primaryTitle: String
    var isDisabled: Bool = false
    var action: () -> Void
    var onCancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Spacer()
            Button("取消", action: onCancel)
                .buttonStyle(GhostCapsuleButtonStyle())
                .keyboardShortcut(.cancelAction)
            Button(primaryTitle, action: action)
                .buttonStyle(PrimaryCapsuleButtonStyle())
                .disabled(isDisabled)
                .opacity(isDisabled ? 0.45 : 1)
                .keyboardShortcut(.defaultAction)
        }
    }
}

private struct SheetBackground: ViewModifier {
    var width: CGFloat
    func body(content: Content) -> some View {
        content
            .padding(26)
            .frame(width: width)
            .background(
                ZStack {
                    Color(hex: "111512")
                    RadialGradient(colors: [Color.cwAmber.opacity(0.08), .clear], center: .topLeading, startRadius: 10, endRadius: 420)
                }
            )
            .preferredColorScheme(.dark)
    }
}

// MARK: - Project editor

struct ProjectEditorSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let project: Project?

    @State private var name: String
    @State private var client: String
    @State private var notes: String
    @State private var prefillCameras: Bool = true

    init(project: Project?) {
        self.project = project
        _name = State(initialValue: project?.name ?? "")
        _client = State(initialValue: project?.client ?? "")
        _notes = State(initialValue: project?.notes ?? "")
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SheetTitle(
                icon: project == nil ? "folder.badge.plus" : "folder.fill.badge.gearshape",
                title: project == nil ? "新建项目" : "编辑项目",
                subtitle: project == nil
                    ? "项目承载自己的机位表、本地规则、基线与检测汇报。"
                    : "更新名称、客户与备注；既有监看基线和汇报不会丢失。"
            )

            VStack(alignment: .leading, spacing: 14) {
                LabeledField(label: "项目名称") {
                    TextField("例如：品牌片 · 第一拍摄日", text: $name)
                        .textFieldStyle(CWTextFieldStyle())
                }
                LabeledField(label: "客户 / 制作") {
                    TextField("可选", text: $client)
                        .textFieldStyle(CWTextFieldStyle())
                }
                LabeledField(label: "备注") {
                    TextField("机位、现场备注或交接说明（可选）", text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                        .textFieldStyle(CWTextFieldStyle())
                }
                if project == nil {
                    Toggle(isOn: $prefillCameras) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("预置 A–D 四个机位")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.cwText)
                            Text("之后可随时在「机位」中手动增删；不预置时 QTAKE 首次抓帧会自动建立机位表。")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.cwTextTertiary)
                        }
                    }
                    .toggleStyle(.switch)
                    .tint(Color.cwAmber)
                }
            }

            SheetButtonRow(
                primaryTitle: project == nil ? "创建项目" : "保存修改",
                isDisabled: trimmedName.isEmpty,
                action: {
                    if let project {
                        model.updateProject(id: project.id, name: name, client: client, notes: notes)
                    } else {
                        model.addProject(name: name, client: client, notes: notes, prefillCameras: prefillCameras)
                    }
                    dismiss()
                },
                onCancel: { dismiss() }
            )
        }
        .modifier(SheetBackground(width: 520))
    }
}

// MARK: - Camera editor

struct CameraEditorSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let camera: CameraSpec?

    @State private var channel: String
    @State private var name: String
    @State private var modelName: String
    @State private var fpsText: String
    @State private var format: String
    @State private var notes: String
    @State private var validation = ""
    @State private var didSetDefault = false

    private let allChannels = ["A", "B", "C", "D", "E", "F", "G", "H"]

    init(camera: CameraSpec?) {
        self.camera = camera
        _channel = State(initialValue: camera?.channel ?? "")
        _name = State(initialValue: camera?.name ?? "")
        _modelName = State(initialValue: camera?.cameraModel ?? "")
        _fpsText = State(initialValue: camera?.expectedFPS.map { String(format: "%.3f", $0) } ?? "24.000")
        _format = State(initialValue: camera?.expectedFormat ?? "4.6K RAW K445")
        _notes = State(initialValue: camera?.notes ?? "")
    }

    private var usedChannels: Set<String> {
        Set((model.activeProject?.cameraSpecs ?? [])
            .filter { $0.id != camera?.id }
            .map(\.channel))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SheetTitle(
                icon: camera == nil ? "video.badge.plus" : "video.fill.badge.gearshape",
                title: camera == nil ? "添加机位" : "编辑 \(camera?.channel ?? "") 机",
                subtitle: "机位表用于本地解析与汇报的显示名称；新机位第一次确认读数只建立静默基线。",
                tint: Color(hex: camera?.accentHex ?? CameraSpec.paletteColor(for: channel))
            )

            VStack(alignment: .leading, spacing: 14) {
                if camera == nil {
                    LabeledField(label: "通道") {
                        HStack(spacing: 7) {
                            ForEach(allChannels, id: \.self) { letter in
                                let taken = usedChannels.contains(letter)
                                Button {
                                    if !taken { channel = letter }
                                } label: {
                                    ChannelBadge(
                                        letter: letter,
                                        color: Color(hex: CameraSpec.paletteColor(for: letter)),
                                        size: 34
                                    )
                                    .opacity(taken ? 0.25 : 1)
                                    .overlay {
                                        if channel == letter {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(Color.cwText.opacity(0.8), lineWidth: 1.5)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .disabled(taken)
                                .help(taken ? "该通道已有对应机位" : "选择通道 \(letter)")
                            }
                            Spacer()
                        }
                    }
                }

                LabeledField(label: "显示名称") {
                    TextField("例如：A 机 · 主机位", text: $name)
                        .textFieldStyle(CWTextFieldStyle())
                }
                LabeledField(label: "机型") {
                    TextField("例如：ARRI ALEXA 35", text: $modelName)
                        .textFieldStyle(CWTextFieldStyle())
                }
                HStack(alignment: .top, spacing: 12) {
                    LabeledField(label: "期望帧率（fps）") {
                        TextField("24.000", text: $fpsText)
                            .textFieldStyle(CWTextFieldStyle())
                    }
                    LabeledField(label: "期望拍摄格式") {
                        TextField("4.6K RAW K445", text: $format)
                            .textFieldStyle(CWTextFieldStyle())
                    }
                }
                LabeledField(label: "备注") {
                    TextField("镜头、安装位置、同步方式（可选）", text: $notes, axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(CWTextFieldStyle())
                }
                if !validation.isEmpty {
                    Text(validation)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.cwRed)
                }
            }

            SheetButtonRow(
                primaryTitle: camera == nil ? "添加到机位表" : "保存机位",
                isDisabled: channel.isEmpty,
                action: save,
                onCancel: { dismiss() }
            )
        }
        .modifier(SheetBackground(width: 570))
        .onAppear {
            guard !didSetDefault else { return }
            didSetDefault = true
            if channel.isEmpty {
                channel = allChannels.first { !usedChannels.contains($0) } ?? ""
            }
        }
    }

    private func save() {
        validation = ""
        let fpsValue: Double?
        let cleanedFPS = fpsText.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        if cleanedFPS.isEmpty {
            fpsValue = nil
        } else if let value = Double(cleanedFPS), (1...240).contains(value) {
            fpsValue = value
        } else {
            validation = "期望帧率需为 1–240 之间的数字，或留空。"
            return
        }
        if let camera {
            var updated = camera
            updated.name = name
            updated.cameraModel = modelName
            updated.expectedFPS = fpsValue
            updated.expectedFormat = format.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : format
            updated.notes = notes
            model.updateCamera(updated)
            dismiss()
        } else {
            let ok = model.addCamera(
                channel: channel,
                name: name,
                model: modelName,
                expectedFPS: fpsValue,
                expectedFormat: format,
                notes: notes
            )
            if ok { dismiss() }
        }
    }
}

// MARK: - Rule editor

func ruleThresholdRange(for kind: RuleKind) -> ClosedRange<Double> {
    switch kind {
    case .cardDrop, .lowCard: return 1...60
    case .timecodeMismatch: return 1...30
    case .fpsChange: return 0.001...1
    case .cameraOffline: return 1...10
    default: return 0...1
    }
}

func ruleThresholdStep(for kind: RuleKind) -> Double {
    switch kind {
    case .fpsChange: return 0.001
    case .timecodeMismatch: return 0.5
    case .cardDrop, .lowCard, .cameraOffline: return 1
    default: return 1
    }
}

func ruleThresholdDisplay(kind: RuleKind, threshold: Double) -> String {
    switch kind {
    case .cardDrop, .lowCard:
        return "\(Int(threshold.rounded())) 分钟"
    case .timecodeMismatch:
        return String(format: "%.1f 秒", threshold)
    case .fpsChange:
        return String(format: "%.3f fps", threshold)
    case .cameraOffline:
        return "\(Int(threshold.rounded())) 次"
    default:
        return kind.summaryLine
    }
}

struct RuleEditorSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var kind: RuleKind = .cardDrop
    @State private var name = ""
    @State private var threshold = RuleKind.cardDrop.defaultThreshold
    @State private var severity: Severity = .warning
    @State private var scope = "all"
    @State private var cooldown: Double = 0

    private let kinds = RuleKind.allCases.filter(\.isUserConfigurable)

    private var channels: [String] {
        model.activeProject?.sortedSpecs.map(\.channel) ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SheetTitle(
                icon: "plus.circle.fill",
                title: "添加本地规则",
                subtitle: "新规则在 Mac 本地判定；只有检测命中后才生成 DeepSeek 汇报。名称留空会使用类型名称。"
            )

            VStack(alignment: .leading, spacing: 14) {
                LabeledField(label: "规则类型") {
                    Picker("规则类型", selection: $kind) {
                        ForEach(kinds) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(Color.cwText)
                }
                .onChange(of: kind) { _, newKind in
                    threshold = newKind.defaultThreshold
                    severity = newKind.defaultSeverity
                    cooldown = newKind.defaultCooldown
                    if name == RuleKind.cardDrop.title || name.isEmpty { name = newKind.title }
                }

                LabeledField(label: "规则名称") {
                    TextField(kind.title, text: $name)
                        .textFieldStyle(CWTextFieldStyle())
                }

                Text(kind.explanation)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.cwTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .subCard(radius: 12)

                if kind.supportsThreshold {
                    LabeledField(label: "阈值 · \(ruleThresholdDisplay(kind: kind, threshold: threshold))") {
                        Slider(
                            value: $threshold,
                            in: ruleThresholdRange(for: kind),
                            step: ruleThresholdStep(for: kind)
                        )
                        .tint(Color.cwAmber)
                    }
                }

                HStack(alignment: .top, spacing: 12) {
                    LabeledField(label: "严重级别") {
                        Picker("严重级别", selection: $severity) {
                            ForEach(Severity.allCases) { level in
                                Text(level.label).tag(level)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }
                    LabeledField(label: "适用机位") {
                        Picker("适用机位", selection: $scope) {
                            Text("全部机位").tag("all")
                            ForEach(channels, id: \.self) { channel in
                                Text("\(channel) 机").tag(channel)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }
                }

                LabeledField(label: "持续告警冷却 · \(Int(cooldown)) 秒") {
                    Slider(value: $cooldown, in: 0...1800, step: 30)
                        .tint(Color.cwAmber)
                }
                Text("冷却主要抑制「存储卡余量偏低」这类持续条件的重复汇报；每次条件消失再出现会重新开始。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.cwTextTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            SheetButtonRow(
                primaryTitle: "添加规则",
                isDisabled: false,
                action: {
                    let id = model.addRule(
                        kind: kind,
                        name: name,
                        threshold: kind.supportsThreshold ? threshold : 0,
                        severity: severity,
                        scopeChannel: scope == "all" ? nil : scope,
                        cooldownSeconds: cooldown
                    )
                    if id != nil { dismiss() }
                },
                onCancel: { dismiss() }
            )
        }
        .modifier(SheetBackground(width: 560))
    }
}
