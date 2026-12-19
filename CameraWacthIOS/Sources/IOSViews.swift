import SwiftUI
import CameraWacthCore

struct IOSRootView: View {
    @StateObject private var model = IOSModel()
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            IOSOverviewView(tabSelection: $tab)
                .tabItem { Label("总览", systemImage: "waveform.circle.fill") }
                .tag(0)
            IOSCamerasView()
                .tabItem { Label("机位与规则", systemImage: "video.fill") }
                .tag(1)
            IOSReportsView()
                .tabItem { Label("汇报", systemImage: "doc.text.image.fill") }
                .tag(2)
        }
        .environmentObject(model)
        .tint(IOSPalette.amber)
        .preferredColorScheme(.dark)
    }
}

struct IOSBackdrop: View {
    var body: some View {
        ZStack {
            IOSPalette.canvas
            RadialGradient(
                colors: [IOSPalette.amber.opacity(0.11), .clear],
                center: .topLeading,
                startRadius: 5,
                endRadius: 480
            )
            RadialGradient(
                colors: [IOSPalette.cyan.opacity(0.06), .clear],
                center: .bottomTrailing,
                startRadius: 10,
                endRadius: 460
            )
        }
        .ignoresSafeArea()
    }
}

private struct IOSCard<Content: View>: View {
    var padding: CGFloat = 16
    var highlighted: Bool = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(iosHex: "1D211E"), Color(iosHex: "141815")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(highlighted ? IOSPalette.amber.opacity(0.5) : Color.white.opacity(0.075), lineWidth: 0.8)
            )
    }
}

private struct IOSChannelBadge: View {
    let channel: String
    let color: Color
    let size: CGFloat

    var body: some View {
        Text(channel)
            .font(.system(size: size * 0.4, weight: .bold, design: .monospaced))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(color.opacity(0.15)))
            .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).strokeBorder(color.opacity(0.3), lineWidth: 0.8))
    }
}

// MARK: - Overview

struct IOSOverviewView: View {
    @EnvironmentObject private var model: IOSModel
    @Binding var tabSelection: Int

    private var accent: Color {
        guard let channel = model.masterSnapshot?.channel else { return IOSPalette.amber }
        return Color(iosHex: CameraSpec.paletteColor(for: channel))
    }

    var body: some View {
        ZStack {
            IOSBackdrop()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 17) {
                    header
                    timecodeHero
                    quickStats
                    cameraList
                    companionNote
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 30)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                Text("CAMERA WATCH / iOS 0.0.0")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1.5)
                    .foregroundStyle(IOSPalette.amber.opacity(0.9))
                Text("拍摄现场")
                    .font(.system(size: 29, weight: .semibold, design: .rounded))
                    .foregroundStyle(IOSPalette.text)
                Text(model.project?.name ?? "未选择项目")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(IOSPalette.secondary)
                    .lineLimit(1)
            }
            Spacer()
            ZStack {
                Circle().fill(IOSPalette.amber.opacity(0.13)).frame(width: 42, height: 42)
                Circle().strokeBorder(IOSPalette.amber.opacity(0.9), lineWidth: 3).frame(width: 23, height: 23)
                Circle().fill(IOSPalette.red).frame(width: 8, height: 8).offset(x: 13, y: -13)
            }
        }
    }

    private var timecodeHero: some View {
        IOSCard(padding: 18, highlighted: true) {
            VStack(spacing: 12) {
                HStack {
                    Label("全部机位", systemImage: "rectangle.3.group.fill")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(IOSPalette.canvas)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(IOSPalette.amber))
                    Spacer()
                    HStack(spacing: 5) {
                        Circle().fill(IOSPalette.green).frame(width: 6, height: 6)
                        Text("\(model.project?.onlineCameraCount ?? 0)/\(model.project?.cameraSpecs.count ?? 0) 在线")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(IOSPalette.green)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(IOSPalette.green.opacity(0.1)))
                }

                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.07), lineWidth: 10)
                        .frame(width: 236, height: 236)
                    Circle()
                        .trim(from: 0.0, to: 0.76)
                        .stroke(
                            AngularGradient(
                                colors: [IOSPalette.amber.opacity(0.25), IOSPalette.amber, IOSPalette.amber.opacity(0.6)],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 10, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: 236, height: 236)
                    Circle()
                        .strokeBorder(IOSPalette.amber.opacity(0.17), lineWidth: 1)
                        .frame(width: 186, height: 186)
                    VStack(spacing: 6) {
                        Text((model.masterSnapshot?.channel ?? "A") + " 机 · MASTER")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .tracking(1.2)
                            .foregroundStyle(IOSPalette.amber.opacity(0.85))
                        Text(model.masterSnapshot?.timecodeOrDash ?? "—:—:—:—")
                            .font(.system(size: 24, weight: .medium, design: .monospaced))
                            .foregroundStyle(IOSPalette.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.64)
                        Text("24.000 fps · 4.6K RAW")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(IOSPalette.secondary)
                    }
                    .frame(width: 196)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)

                HStack(spacing: 0) {
                    statCell("存储卡", model.masterSnapshot?.remainingText ?? "—")
                    divider
                    statCell("时间码状态", model.masterSnapshot?.timecodeColorLabel ?? "—")
                    divider
                    statCell("机位", model.masterSnapshot?.name ?? "—")
                }
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(Color.white.opacity(0.07)).frame(width: 1, height: 28).padding(.horizontal, 8)
    }

    private func statCell(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(IOSPalette.tertiary)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(IOSPalette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var quickStats: some View {
        HStack(spacing: 10) {
            smallStat(icon: "shield.lefthalf.filled", title: "本地规则", value: "\(model.project?.enabledRules.count ?? 0)", tint: IOSPalette.amber)
            smallStat(icon: "doc.text.image", title: "汇报", value: "\(model.project?.reports.count ?? 0)", tint: IOSPalette.violet)
            Button {
                model.createManualReport()
                tabSelection = 2
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(IOSPalette.green)
                    Text("生成巡检")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(IOSPalette.text)
                    Text("本地简报")
                        .font(.system(size: 9.5))
                        .foregroundStyle(IOSPalette.tertiary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.065), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
        }
    }

    private func smallStat(icon: String, title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(IOSPalette.text)
            Text(title)
                .font(.system(size: 9.5))
                .foregroundStyle(IOSPalette.tertiary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.065), lineWidth: 0.8))
    }

    private var cameraList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("机位时间码")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(IOSPalette.text)
                Spacer()
                Text("多机位对比 · 白 / 橙")
                    .font(.system(size: 10))
                    .foregroundStyle(IOSPalette.tertiary)
            }
            ForEach(model.project?.sortedSpecs ?? []) { spec in
                let snapshot = model.project?.snapshots[spec.channel]
                IOSCameraRow(spec: spec, snapshot: snapshot)
            }
        }
    }

    private var companionNote: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "iphone.gen3.radiowaves.left.and.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(IOSPalette.amber)
                .padding(.top, 1)
            Text("iOS 0.0.0 配套端：展示同一套机位 / 时间码数据模型、规则开关与本地汇报。Mac ↔ iOS 实时同步、DeepSeek 调用与推送属于后续迭代；不与 Mac 端共用状态文件。")
                .font(.system(size: 10.5))
                .lineSpacing(2)
                .foregroundStyle(IOSPalette.tertiary)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.03)))
    }
}

private struct IOSCameraRow: View {
    let spec: CameraSpec
    let snapshot: CameraSnapshot?

    private var accent: Color { Color(iosHex: spec.accentHex) }

    private var tcColor: Color {
        guard let snapshot, snapshot.online else { return IOSPalette.tertiary }
        if snapshot.timecodeInk.isAbnormal || snapshot.timecodeLabelInk.isAbnormal || snapshot.timecodeMismatch {
            return IOSPalette.red
        }
        return IOSPalette.text
    }

    var body: some View {
        HStack(spacing: 11) {
            IOSChannelBadge(channel: spec.channel, color: accent, size: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(spec.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(IOSPalette.text)
                    .lineLimit(1)
                Text(snapshot?.fileLabel ?? "等待采样")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(IOSPalette.tertiary)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text("卡 \(snapshot?.remainingText ?? "—")")
                    Text("·")
                    Text(snapshot?.statusLabel ?? "离线")
                    if let snapshot, snapshot.isRecording {
                        Circle().fill(IOSPalette.red).frame(width: 5, height: 5)
                    }
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(IOSPalette.secondary)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 4) {
                Text(snapshot?.timecodeOrDash ?? "—:—:—:—")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(tcColor)
                    .lineLimit(1)
                Text(snapshot?.formattedFPS ?? "—")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(IOSPalette.tertiary)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(accent.opacity(0.14), lineWidth: 0.8))
        .opacity(snapshot?.online == false ? 0.7 : 1)
    }
}

// MARK: - Cameras & rules

struct IOSCamerasView: View {
    @EnvironmentObject private var model: IOSModel

    var body: some View {
        ZStack {
            IOSBackdrop()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("机位与规则")
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .foregroundStyle(IOSPalette.text)
                    Text("\(model.project?.cameraSpecs.count ?? 0) 个机位 · 本地规则可开关")
                        .font(.system(size: 12))
                        .foregroundStyle(IOSPalette.secondary)

                    ForEach(model.project?.sortedSpecs ?? []) { spec in
                        let snapshot = model.project?.snapshots[spec.channel]
                        IOSCameraRow(spec: spec, snapshot: snapshot)
                    }

                    Text("LOCAL RULES")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.5)
                        .foregroundStyle(IOSPalette.amber.opacity(0.85))
                        .padding(.top, 6)
                    ForEach(model.project?.rules ?? []) { rule in
                        Toggle(isOn: Binding(
                            get: { model.project?.rules.first(where: { $0.id == rule.id })?.enabled ?? rule.enabled },
                            set: { model.setRuleEnabled(rule.id, enabled: $0) }
                        )) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.name)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(IOSPalette.text)
                                Text(rule.kind.title + " · " + rule.thresholdText)
                                    .font(.system(size: 10))
                                    .foregroundStyle(IOSPalette.tertiary)
                            }
                        }
                        .tint(IOSPalette.amber)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.white.opacity(0.035)))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 30)
            }
        }
    }
}

// MARK: - Reports

struct IOSReportsView: View {
    @EnvironmentObject private var model: IOSModel

    var body: some View {
        ZStack {
            IOSBackdrop()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 13) {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("汇报")
                                .font(.system(size: 28, weight: .semibold, design: .rounded))
                                .foregroundStyle(IOSPalette.text)
                            Text("本地简报 · 与 Mac 端 DeepSeek 汇报模型同源")
                                .font(.system(size: 11))
                                .foregroundStyle(IOSPalette.secondary)
                        }
                        Spacer()
                        Button {
                            model.createManualReport()
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(IOSPalette.canvas)
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(IOSPalette.amber))
                        }
                        .buttonStyle(.plain)
                    }

                    if let reports = model.project?.reports.sorted(by: { $0.createdAt > $1.createdAt }), !reports.isEmpty {
                        ForEach(reports) { report in
                            IOSReportCard(report: report)
                        }
                    } else {
                        IOSCard {
                            VStack(spacing: 9) {
                                Image(systemName: "doc.text.image")
                                    .font(.system(size: 24, weight: .light))
                                    .foregroundStyle(IOSPalette.amber)
                                Text("还没有汇报")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(IOSPalette.text)
                                Text("点击右上角，用当前机位快照生成本地巡检简报。")
                                    .font(.system(size: 11))
                                    .foregroundStyle(IOSPalette.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 30)
            }
        }
    }
}

private struct IOSReportCard: View {
    let report: WatchReport

    var body: some View {
        IOSCard(padding: 15) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(report.granularity.label + "精度")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(IOSPalette.amber)
                    Text(report.provider.label)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(IOSPalette.secondary)
                    Spacer()
                    Text(report.createdAt.formatted(date: .numeric, time: .shortened))
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(IOSPalette.tertiary)
                }
                Text(report.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(IOSPalette.text)
                Text(report.executiveSummary)
                    .font(.system(size: 11.5))
                    .lineSpacing(2)
                    .foregroundStyle(IOSPalette.secondary)
                    .lineLimit(5)
                if let finding = report.findings.first {
                    Text("关键发现 · \(finding.title)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(IOSPalette.amber.opacity(0.9))
                }
            }
        }
    }
}
