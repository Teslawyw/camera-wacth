import SwiftUI
import CameraWacthCore

struct ProjectsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingNewProject = false
    @State private var editingProject: Project?
    @State private var pendingDeletion: Project?

    private let columns = [
        GridItem(.flexible(), spacing: 15, alignment: .top),
        GridItem(.flexible(), spacing: 15, alignment: .top)
    ]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(
                    eyebrow: "CAMERA WATCH / PROJECTS",
                    title: "项目",
                    subtitle: "每个项目独立保存机位表、监听规则、基线与检测汇报。"
                ) {
                    Button {
                        showingNewProject = true
                    } label: {
                        Label("新建项目", systemImage: "plus")
                    }
                    .buttonStyle(PrimaryCapsuleButtonStyle())
                }

                summaryBar

                if model.state.projects.isEmpty {
                    GlassCard(padding: 28) {
                        VStack(spacing: 10) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 24, weight: .light))
                                .foregroundStyle(Color.cwAmber)
                            Text("还没有项目")
                                .font(.cwDisplay(17, weight: .semibold))
                                .foregroundStyle(Color.cwText)
                            Button("新建第一个项目") { showingNewProject = true }
                                .buttonStyle(PrimaryCapsuleButtonStyle(compact: true))
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 15) {
                        ForEach(model.state.projects) { project in
                            ProjectCard(
                                project: project,
                                isActive: project.id == model.activeProjectID,
                                onOpen: {
                                    if model.activeProjectID != project.id {
                                        model.activateProject(project.id)
                                    }
                                    model.section = .dashboard
                                },
                                onEdit: { editingProject = project },
                                onDelete: { pendingDeletion = project }
                            )
                        }
                        ProjectGuideCard()
                    }
                }

                privacyNote
            }
            .padding(.horizontal, CWMetrics.pagePadding)
            .padding(.top, 28)
            .padding(.bottom, 34)
        }
        .sheet(isPresented: $showingNewProject) {
            ProjectEditorSheet(project: nil)
                .environmentObject(model)
        }
        .sheet(item: $editingProject) { project in
            ProjectEditorSheet(project: project)
                .environmentObject(model)
        }
        .confirmationDialog(
            "删除「\(pendingDeletion?.name ?? "")」？",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除项目", role: .destructive) {
                if let project = pendingDeletion { model.deleteProject(project.id) }
                pendingDeletion = nil
            }
            Button("取消", role: .cancel) { pendingDeletion = nil }
        } message: {
            Text("项目内的机位表、规则、基线与汇报列表会被移除；本机证据文件不会自动删除。")
        }
    }

    private var summaryBar: some View {
        let active = model.activeProject
        let reportCount = model.state.projects.reduce(0) { $0 + $1.reports.count }
        return GlassCard(padding: 13, radius: 17) {
            HStack(spacing: 0) {
                summaryMetric(icon: "folder.fill", label: "项目", value: "\(model.state.projects.count)", tint: .cwAmber)
                summaryDivider
                summaryMetric(icon: "play.circle.fill", label: "当前监看", value: active?.name ?? "未选择", tint: .cwGreen)
                summaryDivider
                summaryMetric(icon: "video.fill", label: "当前机位", value: "\(active?.onlineCameraCount ?? 0)/\(active?.cameraSpecs.count ?? 0) 在线", tint: .cwCyan)
                summaryDivider
                summaryMetric(icon: "doc.text.image.fill", label: "累计汇报", value: "\(reportCount) 份", tint: .cwViolet)
                Spacer()
                Text("项目切换会重置本次监听连接，但保留各项目自己的基线")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.cwTextTertiary)
                    .lineLimit(1)
            }
        }
    }

    private var summaryDivider: some View {
        Rectangle().fill(Color.white.opacity(0.055)).frame(width: 1, height: 28).padding(.horizontal, 14)
    }

    private func summaryMetric(icon: String, label: String, value: String, tint: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.cwTextTertiary)
                Text(value)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.cwText)
                    .lineLimit(1)
                    .frame(maxWidth: 180, alignment: .leading)
            }
        }
    }

    private var privacyNote: some View {
        HStack(spacing: 7) {
            Image(systemName: "archivebox.fill")
                .font(.system(size: 10))
            Text("状态与证据保存在本机 Application Support/CameraWacth。项目不会上传；DeepSeek 只接收检测后的结构化摘要。")
                .font(.system(size: 10.5))
            Spacer()
        }
        .foregroundStyle(Color.cwTextTertiary)
        .padding(.top, 2)
    }
}

private struct ProjectGuideCard: View {
    var body: some View {
        GlassCard(padding: 17, radius: 21) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.cwAmber)
                    CWEyebrow(text: "PROJECT WORKFLOW", color: .cwAmber.opacity(0.85))
                    Spacer()
                    Text("0.0.0")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.cwTextTertiary)
                }
                Text("从新项目到第一份汇报")
                    .font(.cwDisplay(18, weight: .semibold))
                    .foregroundStyle(Color.cwText)
                VStack(alignment: .leading, spacing: 9) {
                    guideStep("1", "建项目", "每个项目独立保存机位、规则、基线与汇报。")
                    guideStep("2", "配机位与规则", "A–H 可手动增删；阈值、范围与冷却可改。")
                    guideStep("3", "开始监听", "每轮本地 OCR → 两次确认 → 命中后汇报。")
                }
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 9))
                    Text("示例项目可以留作演练；正式拍摄前新建项目即可。")
                        .font(.system(size: 10))
                }
                .foregroundStyle(Color.cwTextTertiary)
            }
            .frame(maxWidth: .infinity, minHeight: 165, alignment: .topLeading)
        }
    }

    private func guideStep(_ number: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text(number)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.cwInk)
                .frame(width: 19, height: 19)
                .background(Circle().fill(Color.cwAmber.opacity(0.9)))
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.cwText)
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.cwTextTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct ProjectCard: View {
    let project: Project
    let isActive: Bool
    let onOpen: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        GlassCard(padding: 17, radius: 21, highlighted: isActive, glow: isActive ? .cwAmber : nil) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 8) {
                    StatusDot(color: isActive ? .cwGreen : .cwTextTertiary, pulsing: isActive && false)
                    Text(isActive ? "正在监看" : "待切换")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(isActive ? Color.cwGreen : Color.cwTextTertiary)
                    Spacer()
                    if isActive {
                        Text("ACTIVE")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .tracking(1)
                            .foregroundStyle(Color.cwAmber)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.cwAmber.opacity(0.12)))
                    }
                    Menu {
                        Button("编辑项目…", systemImage: "pencil", action: onEdit)
                        Divider()
                        Button("删除项目", systemImage: "trash", role: .destructive, action: onDelete)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color.cwTextSecondary)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color.white.opacity(0.045)))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(project.name)
                        .font(.cwDisplay(19, weight: .semibold))
                        .foregroundStyle(Color.cwText)
                        .lineLimit(1)
                    Text(project.client.nonEmpty ?? "未设置客户 / 制作")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.cwTextSecondary)
                        .lineLimit(1)
                }

                Text(project.notes.nonEmpty ?? "还没有项目备注。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(project.notes.nonEmpty == nil ? Color.cwTextTertiary : Color.cwTextSecondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .topLeading)

                HStack(spacing: 7) {
                    metric(icon: "video.fill", text: "\(project.cameraSpecs.count) 机位")
                    metric(icon: "shield.lefthalf.filled", text: "\(project.enabledRules.count) 规则")
                    metric(icon: "doc.text.image", text: "\(project.reports.count) 汇报")
                    Spacer()
                }

                Rectangle().fill(Color.white.opacity(0.055)).frame(height: 1)

                HStack(spacing: 8) {
                    Button(action: onOpen) {
                        HStack(spacing: 6) {
                            Text(isActive ? "打开总览" : "切换至此项目")
                                .font(.system(size: 11.5, weight: .semibold))
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 8, weight: .bold))
                        }
                    }
                    .buttonStyle(GhostCapsuleButtonStyle(color: isActive ? .cwAmber : .cwTextSecondary, compact: true))
                    Spacer()
                    Text("更新于 \(TimeFormat.relative(project.updatedAt))")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.cwTextTertiary)
                }
            }
        }
    }

    private func metric(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(Color.cwTextTertiary)
            Text(text)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Color.cwTextSecondary)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.04)))
    }
}
