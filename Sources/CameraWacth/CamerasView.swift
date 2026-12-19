import SwiftUI
import CameraWacthCore

struct CamerasView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingAdd = false
    @State private var editingCamera: CameraSpec?
    @State private var pendingRemoval: CameraSpec?

    private let columns = [
        GridItem(.adaptive(minimum: 400, maximum: 640), spacing: 14, alignment: .top)
    ]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(
                    eyebrow: "CAMERA WATCH / CAMERA ROSTER",
                    title: "机位",
                    subtitle: "可手动添加、编辑或减少机位。QTAKE 抓帧通道为 A–H；移除的通道会被忽略，重新添加同一通道即可恢复。"
                ) {
                    Button {
                        showingAdd = true
                    } label: {
                        Label("添加机位", systemImage: "plus")
                    }
                    .buttonStyle(PrimaryCapsuleButtonStyle())
                    .disabled(model.activeProject == nil)
                }

                rosterInfoBar

                if let project = model.activeProject, !project.sortedSpecs.isEmpty {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                        ForEach(project.sortedSpecs) { spec in
                            CameraRosterCard(
                                spec: spec,
                                snapshot: project.snapshots[spec.channel],
                                isMaster: project.masterChannel == spec.channel,
                                onMakeMaster: { model.setMasterChannel(spec.channel) },
                                onEdit: { editingCamera = spec },
                                onRemove: { pendingRemoval = spec }
                            )
                        }
                    }
                } else {
                    GlassCard(padding: 28) {
                        VStack(spacing: 10) {
                            Image(systemName: "video.badge.plus")
                                .font(.system(size: 24, weight: .light))
                                .foregroundStyle(Color.cwAmber)
                            Text("这个项目还没有机位")
                                .font(.cwDisplay(17, weight: .semibold))
                                .foregroundStyle(Color.cwText)
                            Text("手动添加一个通道，或切到 QTAKE Monitor 开始监听，让本地解析自动建立机位表。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color.cwTextSecondary)
                                .multilineTextAlignment(.center)
                            Button("添加第一个机位") { showingAdd = true }
                                .buttonStyle(PrimaryCapsuleButtonStyle(compact: true))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }

                if let ignored = model.activeProject?.ignoredChannels.sorted(), !ignored.isEmpty {
                    ignoredChannelsBar(ignored)
                }

                footerNote
            }
            .padding(.horizontal, CWMetrics.pagePadding)
            .padding(.top, 28)
            .padding(.bottom, 34)
        }
        .sheet(isPresented: $showingAdd) {
            CameraEditorSheet(camera: nil).environmentObject(model)
        }
        .sheet(item: $editingCamera) { camera in
            CameraEditorSheet(camera: camera).environmentObject(model)
        }
        .confirmationDialog(
            "移除 \(pendingRemoval?.channel ?? "") 机？",
            isPresented: Binding(
                get: { pendingRemoval != nil },
                set: { if !$0 { pendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("移除机位", role: .destructive) {
                if let camera = pendingRemoval { model.removeCamera(id: camera.id) }
                pendingRemoval = nil
            }
            Button("取消", role: .cancel) { pendingRemoval = nil }
        } message: {
            Text("该通道将不再参与本地监听、规则与汇报。之后可在「添加机位」里选择同一通道恢复。")
        }
    }

    private var rosterInfoBar: some View {
        let project = model.activeProject
        return GlassCard(padding: 12, radius: 17) {
            HStack(spacing: 12) {
                Image(systemName: "tablecells.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.cwAmber)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(project?.sortedSpecs.count ?? 0) 个机位在册 · \(project?.onlineCameraCount ?? 0) 个当前在线")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.cwText)
                    Text("监听源 \(model.state.settings.monitorSource.title) · QTAKE 帧率与格式由每次抓帧重新识别；移除/添加不会追溯旧汇报。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.cwTextTertiary)
                        .lineLimit(1)
                }
                Spacer()
                Button("查看总览") { model.section = .dashboard }
                    .buttonStyle(GhostCapsuleButtonStyle(compact: true))
            }
        }
    }

    private func ignoredChannelsBar(_ ignored: [String]) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "eye.slash.fill")
                .font(.system(size: 9))
                .foregroundStyle(Color.cwTextTertiary)
            Text("已减少 / 忽略的通道")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Color.cwTextSecondary)
            ForEach(ignored, id: \.self) { channel in
                Text(channel)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.cwTextTertiary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(0.04)))
            }
            Spacer()
            Text("重新添加同一通道即可恢复")
                .font(.system(size: 10))
                .foregroundStyle(Color.cwTextTertiary)
        }
        .padding(.horizontal, 3)
    }

    private var footerNote: some View {
        HStack(spacing: 7) {
            Image(systemName: "info.circle")
                .font(.system(size: 10))
            Text("期望帧率 / 期望格式在机位资料里作为核对参考；本地规则始终与上一次已确认读数比较。")
                .font(.system(size: 10.5))
            Spacer()
        }
        .foregroundStyle(Color.cwTextTertiary)
    }
}

private struct CameraRosterCard: View {
    let spec: CameraSpec
    let snapshot: CameraSnapshot?
    let isMaster: Bool
    let onMakeMaster: () -> Void
    let onEdit: () -> Void
    let onRemove: () -> Void

    private var accent: Color { Color(hex: spec.accentHex) }

    private var status: (text: String, color: Color) {
        guard let snapshot else { return ("等待采样", .cwTextTertiary) }
        guard snapshot.online else { return ("离线", .cwRed) }
        if snapshot.isRecording { return ("录制中", .cwRed) }
        return ("待机", .cwGreen)
    }

    var body: some View {
        GlassCard(padding: 16, radius: 20, highlighted: isMaster, glow: isMaster ? accent : nil) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    ChannelBadge(letter: spec.channel, color: accent, size: 37)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(spec.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.cwText)
                                .lineLimit(1)
                            if isMaster {
                                Text("MASTER")
                                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                    .tracking(0.6)
                                    .foregroundStyle(accent)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(accent.opacity(0.12)))
                            }
                        }
                        Text(spec.cameraModel.nonEmpty ?? "机型待设置")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.cwTextTertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    HStack(spacing: 5) {
                        Circle().fill(status.color).frame(width: 5, height: 5)
                        Text(status.text)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(status.color)
                    }
                    Menu {
                        Button("编辑机位…", systemImage: "pencil", action: onEdit)
                        Button("设为总览主时间码机位", systemImage: "scope", action: onMakeMaster)
                        Divider()
                        Button("移除机位", systemImage: "minus.circle", role: .destructive, action: onRemove)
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

                HStack(spacing: 0) {
                    readingCell("存储卡", snapshot?.remainingText ?? "—", unit: "h", tint: accent)
                    readingDivider
                    readingCell("时间码", snapshot?.timecodeOrDash ?? "—:—:—:—", unit: nil, tint: .cwText)
                        .frame(maxWidth: 128, alignment: .leading)
                    readingDivider
                    readingCell("帧率", snapshot?.formattedFPS ?? "—", unit: "fps", tint: .cwText)
                        .frame(maxWidth: 78, alignment: .leading)
                }
                .padding(10)
                .subCard(radius: 13)

                HStack(spacing: 6) {
                    Image(systemName: "camera.aperture")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Color.cwTextTertiary)
                    Text(snapshot?.format ?? "格式等待第一次抓帧")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color.cwTextSecondary)
                        .lineLimit(1)
                    Spacer()
                    if let snapshot, snapshot.timecodeMismatch {
                        Text("时间码偏差")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.cwRed)
                    } else if let snapshot, snapshot.timecodeInk.isAbnormal || snapshot.timecodeLabelInk.isAbnormal {
                        Text("LTC 橙色")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.cwRed)
                    }
                }

                Rectangle().fill(Color.white.opacity(0.055)).frame(height: 1)

                HStack(spacing: 8) {
                    Text(expectedSummary)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.cwTextTertiary)
                        .lineLimit(1)
                    Spacer()
                    Button(action: onEdit) {
                        Label("编辑", systemImage: "pencil")
                    }
                    .buttonStyle(GhostCapsuleButtonStyle(compact: true))
                }
            }
        }
    }

    private var expectedSummary: String {
        let fps = spec.expectedFPS.map { String(format: "%.3f fps", $0) } ?? "未设期望帧率"
        let format = (spec.expectedFormat ?? "").nonEmpty ?? "未设期望格式"
        return "期望 \(fps) · \(format)"
    }

    private var readingDivider: some View {
        Rectangle().fill(Color.white.opacity(0.06)).frame(width: 1, height: 27).padding(.horizontal, 10)
    }

    private func readingCell(_ label: String, _ value: String, unit: String?, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(Color.cwTextTertiary)
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value)
                    .font(.cwMono(14, weight: .semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                if let unit {
                    Text(unit)
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(Color.cwTextTertiary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
