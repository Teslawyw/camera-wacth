import SwiftUI
import AppKit
import CameraWacthCore

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack(alignment: .bottom) {
            AppBackground()
            HStack(spacing: 0) {
                SidebarView()
                Rectangle()
                    .fill(Color.white.opacity(0.055))
                    .frame(width: 1)
                    .ignoresSafeArea()
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            }
            .ignoresSafeArea()

            if let toast = model.toast {
                ToastOverlay(message: toast) {
                    model.dismissToast()
                }
                .padding(.bottom, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(50)
            }
        }
        .frame(minWidth: 1180, minHeight: 780)
        .preferredColorScheme(.dark)
        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: model.toast)
        .onChange(of: model.section) { _, newValue in
            if newValue == .reports {
                enterReports()
            }
        }
        .onChange(of: model.activeProjectID) { _, _ in
            ensureReportSelection()
        }
        .onAppear {
            ensureReportSelection()
            if model.section == .reports { enterReports() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.section {
        case .dashboard: DashboardView()
        case .projects: ProjectsView()
        case .cameras: CamerasView()
        case .rules: RulesView()
        case .reports: ReportsView()
        case .yueliu: YueliuView()
        case .integrations: IntegrationsView()
        case .settings: SettingsView()
        }
    }

    private func ensureReportSelection() {
        guard let project = model.activeProject else { return }
        if let selected = model.selectedReportID, project.reports.contains(where: { $0.id == selected }) {
            return
        }
        if let latest = project.latestReport {
            model.selectedReportID = latest.id
        } else {
            model.selectedReportID = nil
        }
    }

    private func enterReports() {
        ensureReportSelection()
        if let id = model.selectedReportID {
            model.selectReport(id)
        }
    }
}

struct CameraWacthMark: View {
    var size: CGFloat = 42

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "2C2720"), Color(hex: "111412")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                )
            Circle()
                .strokeBorder(Color.cwAmber.opacity(0.95), lineWidth: size * 0.06)
                .frame(width: size * 0.57, height: size * 0.57)
            Circle()
                .fill(Color.cwAmber)
                .frame(width: size * 0.16, height: size * 0.16)
            Circle()
                .strokeBorder(Color.cwAmber.opacity(0.38), lineWidth: size * 0.035)
                .frame(width: size * 0.79, height: size * 0.79)
            Circle()
                .fill(Color.cwRed)
                .frame(width: size * 0.15, height: size * 0.15)
                .overlay(Circle().strokeBorder(Color.cwInk, lineWidth: size * 0.035))
                .offset(x: size * 0.29, y: -size * 0.29)
        }
        .frame(width: size, height: size)
        .shadow(color: Color.cwAmber.opacity(0.18), radius: 12, y: 4)
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel

    private let workspaceItems: [AppSection] = [.dashboard, .projects, .cameras, .rules, .reports, .yueliu]
    private let systemItems: [AppSection] = [.integrations, .settings]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                CameraWacthMark(size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Camera Wacth")
                        .font(.cwDisplay(16.5, weight: .bold))
                        .foregroundStyle(Color.cwText)
                    Text("PRODUCTION WATCH · \(model.versionText)")
                        .font(.system(size: 8.6, weight: .bold, design: .monospaced))
                        .tracking(0.75)
                        .foregroundStyle(Color.cwTextTertiary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 46)

            projectSwitcher
                .padding(.horizontal, 14)
                .padding(.top, 22)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 3) {
                    navHeading("工作台")
                    ForEach(workspaceItems) { item in
                        SidebarNavButton(item: item, badge: badge(for: item))
                    }
                    navHeading("系统")
                        .padding(.top, 14)
                    ForEach(systemItems) { item in
                        SidebarNavButton(item: item, badge: nil)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 20)
                .padding(.bottom, 14)
            }

            Spacer(minLength: 8)

            sidebarStatus
                .padding(.horizontal, 14)
                .padding(.bottom, 18)
        }
        .frame(width: CWMetrics.sidebarWidth)
        .background {
            ZStack {
                Color(hex: "0C100E").opacity(0.83)
                LinearGradient(
                    colors: [Color.white.opacity(0.035), .clear, Color.black.opacity(0.22)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }

    private var projectSwitcher: some View {
        HStack(spacing: 5) {
            Button {
                model.section = .projects
            } label: {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.cwAmber.opacity(0.15))
                        Image(systemName: "folder.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.cwAmber)
                    }
                    .frame(width: 27, height: 27)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.activeProject?.name ?? "未选择项目")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.cwText)
                            .lineLimit(1)
                        Text(model.activeProject?.client.nonEmpty ?? "活动项目")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color.cwTextTertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.white.opacity(0.045))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.075), lineWidth: 0.8)
                )
            }
            .buttonStyle(.plain)
            .help("打开项目页")

            Menu {
                ForEach(model.state.projects) { project in
                    Button {
                        model.activateProject(project.id)
                    } label: {
                        if project.id == model.activeProjectID {
                            Label(project.name, systemImage: "checkmark.circle.fill")
                        } else {
                            Label(project.name, systemImage: "circle")
                        }
                    }
                }
                Divider()
                Button {
                    model.section = .projects
                } label: {
                    Label("管理项目…", systemImage: "folder.badge.gearshape")
                }
            } label: {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Color.cwTextSecondary)
                    .frame(width: 28, height: 43)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.white.opacity(0.045)))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.075), lineWidth: 0.8))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("切换项目")
        }
    }

    private func navHeading(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .tracking(1.3)
            .foregroundStyle(Color.cwTextTertiary.opacity(0.85))
            .padding(.horizontal, 10)
            .padding(.bottom, 7)
    }

    private func badge(for item: AppSection) -> Int? {
        guard item == .reports, let project = model.activeProject else { return nil }
        let count = project.reports.filter { !$0.isRead }.count
        return count > 0 ? count : nil
    }

    private var sidebarStatus: some View {
        Button {
            model.section = .integrations
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    StatusDot(
                        color: model.isMonitoring ? (model.monitorError == nil ? .cwGreen : .cwAmber) : .cwTextTertiary,
                        pulsing: model.isMonitoring && model.monitorError == nil
                    )
                    Text(model.isMonitoring ? "本地监听中" : "监听已暂停")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.cwText)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.cwTextTertiary)
                }
                Text(model.state.settings.monitorSource.title + " · \(String(format: "%.0f", model.state.settings.pollInterval))s")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.cwTextSecondary)
                Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
                HStack(spacing: 6) {
                    Circle()
                        .fill(model.apiKeyConfigured ? Color.cwGreen : Color.cwAmber)
                        .frame(width: 5, height: 5)
                    Text(model.apiKeyConfigured ? "DeepSeek 已配置 · \(model.state.settings.reportGranularity.label)精度" : "DeepSeek 待配置 API Key")
                        .font(.system(size: 10))
                        .foregroundStyle(model.apiKeyConfigured ? Color.cwTextSecondary : Color.cwAmber.opacity(0.9))
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 9))
                    Text("\(model.activeProject?.enabledRules.count ?? 0) 条本地规则运行")
                        .font(.system(size: 10))
                }
                .foregroundStyle(Color.cwTextTertiary)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
        .help("查看监听源、DeepSeek 与屏幕权限设置")
    }
}

private struct SidebarNavButton: View {
    @EnvironmentObject private var model: AppModel
    let item: AppSection
    let badge: Int?
    @State private var hovering = false

    private var selected: Bool { model.section == item }

    var body: some View {
        Button {
            model.section = item
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .frame(width: 18)
                    .foregroundStyle(selected ? Color.cwAmber : Color.cwTextTertiary)
                Text(item.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? Color.cwText : Color.cwTextSecondary)
                Spacer()
                if let badge {
                    Text("\(badge)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.cwInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.cwAmber))
                }
                if selected {
                    Capsule()
                        .fill(Color.cwAmber)
                        .frame(width: 3, height: 16)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(selected ? Color.cwAmber.opacity(0.105) : (hovering ? Color.white.opacity(0.045) : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(selected ? Color.cwAmber.opacity(0.16) : Color.clear, lineWidth: 0.8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
    }
}

struct ToastOverlay: View {
    let message: ToastMessage
    let dismiss: () -> Void

    private var color: Color {
        switch message.tone {
        case .success: return .cwGreen
        case .info: return .cwCyan
        case .warning: return .cwAmber
        case .error: return .cwRed
        }
    }

    private var icon: String {
        switch message.tone {
        case .success: return "checkmark.circle.fill"
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
            Text(message.text)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color.cwText)
                .lineLimit(2)
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.cwTextSecondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(hex: "20251F").opacity(0.98))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(color.opacity(0.28), lineWidth: 0.9)
        )
        .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
    }
}

extension String {
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
