import SwiftUI
import CameraWacthCore

struct RulesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingAddRule = false

    private var project: Project? { model.activeProject }

    private var selectedRuleID: UUID? {
        if let selected = model.selectedRuleID, project?.rules.contains(where: { $0.id == selected }) == true {
            return selected
        }
        return project?.rules.first?.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(
                eyebrow: "CAMERA WATCH / LOCAL RULES",
                title: "监听规则",
                subtitle: "判定全部在 Mac 本地运行。规则命中后，才把结构化摘要发送给 DeepSeek 生成汇报。"
            ) {
                HStack(spacing: 8) {
                    ChipLabel(text: "LOCAL FIRST", color: .cwGreen, icon: "shield.fill")
                    Button {
                        showingAddRule = true
                    } label: {
                        Label("添加规则", systemImage: "plus")
                    }
                    .buttonStyle(PrimaryCapsuleButtonStyle())
                }
            }

            HStack(alignment: .top, spacing: 15) {
                ruleList
                    .frame(width: 372)
                ruleDetail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, CWMetrics.pagePadding)
        .padding(.top, 28)
        .padding(.bottom, 22)
        .sheet(isPresented: $showingAddRule) {
            RuleEditorSheet().environmentObject(model)
        }
        .onAppear {
            if model.selectedRuleID == nil { model.selectedRuleID = selectedRuleID }
        }
    }

    private var ruleList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 9) {
                if let project {
                    HStack(spacing: 9) {
                        ZStack {
                            Circle().fill(Color.cwGreen.opacity(0.12)).frame(width: 30, height: 30)
                            Image(systemName: "shield.lefthalf.filled")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.cwGreen)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(project.enabledRules.count) / \(project.rules.count) 条规则启用")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.cwText)
                            Text("本地判定 · 每轮两次一致确认 · 基线随项目保存")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.cwTextTertiary)
                        }
                        Spacer()
                    }
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.03)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.06), lineWidth: 0.7))
                    .padding(.bottom, 3)

                    ForEach(project.rules) { rule in
                        RuleListRow(
                            rule: rule,
                            selected: selectedRuleID == rule.id,
                            onSelect: { model.selectedRuleID = rule.id },
                            onToggle: { enabled in model.setRuleEnabled(rule.id, enabled: enabled) }
                        )
                    }
                } else {
                    Text("没有活动项目。")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.cwTextSecondary)
                }
            }
            .padding(.bottom, 18)
        }
    }

    @ViewBuilder
    private var ruleDetail: some View {
        if let id = selectedRuleID, project?.rules.contains(where: { $0.id == id }) == true {
            RuleDetailView(ruleID: id)
                .id(id)
        } else {
            GlassCard(padding: 26) {
                VStack(spacing: 10) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(Color.cwAmber)
                    Text("选择一条规则查看与编辑")
                        .font(.cwDisplay(16, weight: .semibold))
                        .foregroundStyle(Color.cwText)
                    Text("你也可以添加自己的规则。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.cwTextSecondary)
                }
                .frame(maxWidth: .infinity, minHeight: 260)
            }
        }
    }
}

private struct RuleListRow: View {
    let rule: WatchRule
    let selected: Bool
    let onSelect: () -> Void
    let onToggle: (Bool) -> Void

    private var tint: Color {
        switch rule.severity {
        case .critical: return .cwRed
        case .warning: return .cwAmber
        case .info: return .cwCyan
        }
    }

    private var subline: String {
        var pieces: [String] = []
        pieces.append(rule.scopeChannel.map { "仅 \($0) 机" } ?? "全部机位")
        if rule.kind.supportsThreshold {
            pieces.append(ruleThresholdDisplay(kind: rule.kind, threshold: rule.threshold))
        } else if rule.kind == .timecodeLoss {
            pieces.append("颜色 + 多数派双验证")
        } else {
            pieces.append(rule.kind.summaryLine)
        }
        if rule.cooldownSeconds > 0 && rule.kind == .lowCard {
            pieces.append("冷却 \(Int(rule.cooldownSeconds))s")
        }
        return pieces.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 9) {
            Button(action: onSelect) {
                HStack(spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(tint.opacity(rule.enabled ? 0.13 : 0.05))
                        Image(systemName: rule.kind.symbol)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(tint.opacity(rule.enabled ? 0.95 : 0.4))
                    }
                    .frame(width: 31, height: 31)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(rule.name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(rule.enabled ? Color.cwText : Color.cwTextTertiary)
                            .lineLimit(1)
                        Text(subline)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Color.cwTextTertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    SeverityBadge(severity: rule.severity, compact: true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Toggle("", isOn: Binding(get: { rule.enabled }, set: onToggle))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .tint(Color.cwAmber)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(selected ? Color.cwAmber.opacity(0.085) : Color.white.opacity(0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? Color.cwAmber.opacity(0.25) : Color.white.opacity(0.045), lineWidth: 0.8)
        )
        .opacity(rule.enabled ? 1 : 0.78)
    }
}

// MARK: - Rule detail

private struct RuleDetailView: View {
    @EnvironmentObject private var model: AppModel
    let ruleID: UUID

    @State private var confirmingDelete = false

    private var rule: WatchRule? { model.rule(id: ruleID) }

    private var tint: Color {
        guard let rule else { return .cwAmber }
        switch rule.severity {
        case .critical: return .cwRed
        case .warning: return .cwAmber
        case .info: return .cwCyan
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<WatchRule, Value>, fallback: Value) -> Binding<Value> {
        Binding(
            get: {
                guard let current = model.rule(id: ruleID) else { return fallback }
                return current[keyPath: keyPath]
            },
            set: { newValue in
                guard var current = model.rule(id: ruleID) else { return }
                current[keyPath: keyPath] = newValue
                model.updateRule(current)
            }
        )
    }

    private var scopeBinding: Binding<String> {
        Binding(
            get: { model.rule(id: ruleID)?.scopeChannel ?? "all" },
            set: { newValue in
                guard var current = model.rule(id: ruleID) else { return }
                current.scopeChannel = newValue == "all" ? nil : newValue
                model.updateRule(current)
            }
        )
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { model.rule(id: ruleID)?.enabled ?? false },
            set: { model.setRuleEnabled(ruleID, enabled: $0) }
        )
    }

    var body: some View {
        if let rule {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 15) {
                    detailHeader(rule)
                    descriptionCard(rule)
                    configurationCard(rule)
                    logicCard(rule)
                    footer(rule)
                }
                .padding(.bottom, 18)
            }
        }
    }

    private func detailHeader(_ rule: WatchRule) -> some View {
        GlassCard(padding: 16, radius: 20, highlighted: rule.enabled, glow: rule.enabled ? tint : nil) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(tint.opacity(0.14))
                    Image(systemName: rule.kind.symbol)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(tint)
                }
                .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        CWEyebrow(text: rule.kind.title.uppercased(), color: tint.opacity(0.85))
                        Text(rule.isBuiltIn ? "内置" : "自定义")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Color.cwTextTertiary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.white.opacity(0.05)))
                    }
                    Text(rule.name)
                        .font(.cwDisplay(19, weight: .semibold))
                        .foregroundStyle(Color.cwText)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 6) {
                    Toggle("启用", isOn: enabledBinding)
                        .toggleStyle(.switch)
                        .tint(Color.cwAmber)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.cwTextSecondary)
                    if !rule.isBuiltIn {
                        Button("删除规则") { confirmingDelete = true }
                            .buttonStyle(GhostCapsuleButtonStyle(color: .cwRed, compact: true))
                    }
                }
            }
        }
        .confirmationDialog(
            "删除「\(rule.name)」？",
            isPresented: $confirmingDelete,
            titleVisibility: .visible
        ) {
            Button("删除规则", role: .destructive) {
                model.deleteRule(id: ruleID)
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func descriptionCard(_ rule: WatchRule) -> some View {
        GlassCard(padding: 15, radius: 18) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                    .padding(.top, 1)
                Text(rule.kind.explanation)
                    .font(.system(size: 12.5))
                    .lineSpacing(3)
                    .foregroundStyle(Color.cwTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func configurationCard(_ rule: WatchRule) -> some View {
        GlassCard(padding: 16, radius: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("规则参数")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color.cwText)
                    Spacer()
                    Text("修改即时生效并自动保存")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.cwTextTertiary)
                }

                LabeledField(label: "规则名称") {
                    TextField("规则名称", text: binding(\.name, fallback: rule.name))
                        .textFieldStyle(CWTextFieldStyle())
                }

                if rule.kind.supportsThreshold {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            CWEyebrow(text: "阈值")
                            Spacer()
                            Text(ruleThresholdDisplay(kind: rule.kind, threshold: rule.threshold))
                                .font(.cwMono(11.5, weight: .semibold))
                                .foregroundStyle(tint)
                        }
                        Slider(
                            value: binding(\.threshold, fallback: rule.threshold),
                            in: ruleThresholdRange(for: rule.kind),
                            step: ruleThresholdStep(for: rule.kind)
                        )
                        .tint(Color.cwAmber)
                        Text(thresholdHint(rule.kind))
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.cwTextTertiary)
                    }
                }

                HStack(alignment: .top, spacing: 12) {
                    LabeledField(label: "严重级别") {
                        Picker("严重级别", selection: binding(\.severity, fallback: rule.severity)) {
                            ForEach(Severity.allCases) { level in
                                Text(level.label).tag(level)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }
                    LabeledField(label: "适用机位") {
                        Picker("适用机位", selection: scopeBinding) {
                            Text("全部机位").tag("all")
                            ForEach(model.activeProject?.sortedSpecs ?? []) { spec in
                                Text("\(spec.channel) 机 · \(spec.name)").tag(spec.channel)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }
                    .frame(width: 210)
                }

                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        CWEyebrow(text: "持续告警冷却")
                        Spacer()
                        Text("\(Int(rule.cooldownSeconds)) 秒")
                            .font(.cwMono(11.5, weight: .semibold))
                            .foregroundStyle(Color.cwTextSecondary)
                    }
                    Slider(
                        value: binding(\.cooldownSeconds, fallback: rule.cooldownSeconds),
                        in: 0...1800,
                        step: 30
                    )
                    .tint(Color.cwAmber)
                    Text("仅影响「存储卡余量告警」这类持续成立的条件；其它规则使用变化边沿 / 锁存，不会按冷却重复汇报。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.cwTextTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func thresholdHint(_ kind: RuleKind) -> String {
        switch kind {
        case .cardDrop: return "每下降一个阈值档位触发一次；卷号变化或读数回升会静默重建基线。"
        case .lowCard: return "低于该分钟数触发；冷却期内保持同档位时不会再次打扰。"
        case .timecodeMismatch: return "至少 3 台机位可读时间码时，以严格多数派为参照；比较忽略帧位。"
        case .fpsChange: return "与上一次已确认读数比较，差值超过此容差才算变化。"
        case .cameraOffline: return "连续这么多个有效采样中没有该机位时触发；恢复后计数清零。"
        default: return ""
        }
    }

    private func logicCard(_ rule: WatchRule) -> some View {
        GlassCard(padding: 15, radius: 18) {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    CWEyebrow(text: "LOCAL DECISION CHAIN")
                    Spacer()
                    Text("DeepSeek 只拿到你看到的事实")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.cwTextTertiary)
                }
                if rule.kind == .timecodeLoss {
                    VStack(alignment: .leading, spacing: 8) {
                        chainStep("1", "颜色证据", "时间码标签 / 数字像素采样为橙黄色", icon: "paintpalette.fill", color: tint)
                        chainConnector
                        chainStep("2", "位置证据", "与多数派时间码对比，差值超过 2 秒", icon: "arrow.left.arrow.right", color: .cwCyan)
                        chainConnector
                        chainStep("+", "双验证成立", "两项同时为真，且此前未处于锁存状态 → LTC 信号丢失", icon: "exclamationmark.triangle.fill", color: .cwRed)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        chainStep("1", "已确认读数", "每轮采样经 \(model.state.settings.confirmations) 次一致确认", icon: "viewfinder", color: .cwCyan)
                        chainConnector
                        chainStep("2", "本地比较", "按规则与上一基线 / 多机位多数派比较", icon: "scale.3d", color: .cwAmber)
                        chainConnector
                        chainStep("3", "触发汇报", "仅在条件成立时生成事件 → 结构化摘要 → DeepSeek", icon: "paperplane.fill", color: .cwGreen)
                    }
                }
            }
        }
    }

    private var chainConnector: some View {
        HStack {
            Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1, height: 10).padding(.leading, 15)
            Spacer()
        }
    }

    private func chainStep(_ number: String, _ title: String, _ detail: String, icon: String, color: Color) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(color.opacity(0.12))
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(color)
            }
            .frame(width: 31, height: 31)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(number)  \(title)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.cwText)
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.cwTextTertiary)
            }
            Spacer()
        }
    }

    private func footer(_ rule: WatchRule) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.shield")
                .font(.system(size: 10))
            Text("规则引擎 · 源自 \(CameraWacthVersion.qtakeBaseline) · 版本 \(CameraWacthVersion.version)")
                .font(.system(size: 10))
            Spacer()
        }
        .foregroundStyle(Color.cwTextTertiary)
        .padding(.horizontal, 3)
    }
}
