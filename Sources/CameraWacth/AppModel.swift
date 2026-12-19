import AppKit
import Combine
import Foundation
import UserNotifications
import CameraWacthCore

enum AppSection: String, CaseIterable, Identifiable {
    case dashboard
    case projects
    case cameras
    case rules
    case reports
    case yueliu
    case integrations
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "总览"
        case .projects: return "项目"
        case .cameras: return "机位"
        case .rules: return "规则"
        case .reports: return "汇报"
        case .yueliu: return "阅流"
        case .integrations: return "集成"
        case .settings: return "设置"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: return "square.grid.2x2.fill"
        case .projects: return "folder.fill"
        case .cameras: return "video.fill"
        case .rules: return "slider.horizontal.3"
        case .reports: return "doc.text.image.fill"
        case .yueliu: return "waveform.path.ecg.rectangle.fill"
        case .integrations: return "puzzlepiece.extension.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

struct ToastMessage: Identifiable, Equatable {
    enum Tone { case success, info, warning, error }
    let id = UUID()
    let text: String
    let tone: Tone
}

@MainActor
final class AppModel: ObservableObject {
    @Published var state: AppState {
        didSet {
            if oldValue != state { saveState() }
        }
    }
    @Published var section: AppSection = .dashboard
    @Published var selectedReportID: UUID?
    @Published var selectedRuleID: UUID?
    @Published var selectedChannel: String?

    @Published var toast: ToastMessage?
    @Published var apiKeyConfigured = false
    @Published var apiKeyStorageNote: String?
    @Published var isTestingDeepSeek = false
    @Published var deepSeekTestMessage: String?
    @Published var screenCaptureAllowed = ScreenCaptureService.hasPermission
    @Published var failureCount = 0
    @Published var monitorError: String?
    @Published var pendingCandidateText: String?
    @Published var generatingReportIDs: Set<UUID> = []
    @Published var telemetry = HostTelemetry()
    @Published var cpuHistory: [Double] = []
    @Published var obsPasswordConfigured = false
    @Published var isTestingOBS = false
    @Published var obsStatusMessage: String?
    @Published var obsStatus: OBSStatus?

    let engine = MonitorEngine()
    let store: AppStore
    let keychain: KeychainStore
    let obsKeychain: KeychainStore
    let deepSeekClient: DeepSeekClient

    private var transientAPIKey: String?
    private var transientOBSPassword: String?
    private var toastTask: Task<Void, Never>?
    private var telemetryTask: Task<Void, Never>?
    private let metricsSampler = HostMetricsSampler()
    private let backgroundRuntimeEnabled: Bool
    private var lastAcceptedSignature: String?
    private var pendingSignature: String?
    private var pendingCount = 0
    private var pendingSample: MonitorSample?
    private var sourceUnavailableAlerted = false

    init(
        store: AppStore = AppStore(),
        keychain: KeychainStore = KeychainStore(),
        obsKeychain: KeychainStore = KeychainStore(service: "com.camerawacth.app", account: "obs-websocket-password"),
        deepSeekClient: DeepSeekClient = DeepSeekClient(),
        backgroundRuntimeEnabled: Bool = true
    ) {
        self.store = store
        self.keychain = keychain
        self.obsKeychain = obsKeychain
        self.deepSeekClient = deepSeekClient
        self.backgroundRuntimeEnabled = backgroundRuntimeEnabled

        let fileExisted = FileManager.default.fileExists(atPath: store.stateURL.path)
        let firstLoad = store.load()
        var loaded = firstLoad ?? AppState.seeded()
        var needsSave = firstLoad == nil
        if loaded.projects.isEmpty {
            loaded = AppState.seeded()
            needsSave = true
        }
        if loaded.activeProjectIndex == nil {
            loaded.activeProjectID = loaded.projects.first?.id
            needsSave = true
        }
        self.state = loaded
        if needsSave { try? store.save(loaded) }

        self.selectedRuleID = loaded.activeProject?.rules.first?.id
        self.selectedChannel = loaded.activeProject?.masterChannel
            ?? loaded.activeProject?.sortedSpecs.first?.channel
        self.apiKeyConfigured = KeychainStore.resolvedAPIKey(store: keychain) != nil
        self.obsPasswordConfigured = obsKeychain.read()?.isEmpty == false
        self.engine.model = self
        if backgroundRuntimeEnabled {
            self.startTelemetryLoop()
            self.configureQAEnvironmentIfNeeded()
        }

        if loaded.activeProject?.baselineEstablished == true {
            self.lastAcceptedSignature = signature(of: loaded.activeProject?.snapshots.values.filter(\.online) ?? [])
        }
        if fileExisted && firstLoad == nil {
            self.toast = ToastMessage(
                text: "状态文件无法读取，已自动载入示例项目；原文件已备份到数据目录。",
                tone: .warning
            )
        }
    }

    // MARK: - Convenience

    var activeProject: Project? { state.activeProject }

    var activeProjectID: UUID? { state.activeProjectID }

    var activeProjectIndex: Int? { state.activeProjectIndex }

    var isMonitoring: Bool { engine.isRunning }

    var monitorSource: MonitorSource { state.settings.monitorSource }

    var versionText: String { "v\(CameraWacthVersion.version)" }

    var apiKeySourceText: String {
        if transientAPIKey != nil { return "仅本次运行" }
        if keychain.read()?.isEmpty == false { return "登录钥匙串" }
        if ProcessInfo.processInfo.environment["DEEPSEEK_API_KEY"]?.isEmpty == false { return "DEEPSEEK_API_KEY 环境变量" }
        return "未配置"
    }

    var monitorStatusText: String {
        if let monitorError, !monitorError.isEmpty { return monitorError }
        if engine.isRunning {
            if let pendingCandidateText { return pendingCandidateText }
            return "本地监听中"
        }
        return "监听已暂停"
    }

    func showToast(_ text: String, tone: ToastMessage.Tone = .info) {
        let message = ToastMessage(text: text, tone: tone)
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_600_000_000)
            guard !Task.isCancelled else { return }
            if self?.toast?.id == message.id { self?.toast = nil }
        }
    }

    func dismissToast() {
        toastTask?.cancel()
        toast = nil
    }

    private func saveState() {
        do {
            try store.save(state)
        } catch {
            // Avoid recursive didSet loops from a published property; surface
            // via the existing toast/notice channel at the next interaction.
            if toast == nil {
                toast = ToastMessage(text: "保存状态失败：\(error.localizedDescription)", tone: .error)
            }
        }
    }

    private func startTelemetryLoop() {
        telemetryTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let sample = self.metricsSampler.sample()
                self.telemetry = sample
                self.cpuHistory = Array((self.cpuHistory + [sample.cpuPercent]).suffix(28))
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    // MARK: - Project lifecycle

    @discardableResult
    func addProject(name: String, client: String, notes: String, prefillCameras: Bool) -> UUID {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date()
        let specs: [CameraSpec]
        if prefillCameras {
            specs = ["A", "B", "C", "D"].enumerated().map { index, channel in
                Project.makeCameraSpec(for: channel, index: index)
            }
        } else {
            specs = []
        }
        var project = Project(
            name: title.isEmpty ? "未命名项目" : title,
            client: client.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes,
            createdAt: now,
            updatedAt: now,
            cameraSpecs: specs,
            rules: WatchRule.defaults(),
            knownChannels: Set(specs.map(\.channel)),
            autoDiscoverNewCameras: true,
            timeline: [TimelineEntry(date: now, type: .system, title: "项目已创建", subtitle: "\(specs.count) 个预置机位 · \(WatchRule.defaults().count) 条本地规则")],
            masterChannel: specs.first?.channel
        )
        project.updatedAt = now
        let wasRunning = engine.isRunning
        if wasRunning { engine.stop() }
        state.projects.append(project)
        state.activeProjectID = project.id
        engine.resetSimulator()
        resetTransientMonitoringState()
        showToast("项目「\(project.name)」已创建", tone: .success)
        if wasRunning { startMonitoring() }
        return project.id
    }

    func activateProject(_ id: UUID) {
        guard id != state.activeProjectID,
              let project = state.projects.first(where: { $0.id == id }) else { return }
        let wasRunning = engine.isRunning
        if wasRunning { engine.stop() }
        state.activeProjectID = id
        engine.resetSimulator()
        selectedReportID = nil
        selectedRuleID = project.rules.first?.id
        selectedChannel = project.masterChannel ?? project.sortedSpecs.first?.channel
        resetTransientMonitoringState()
        showToast("已切换到「\(project.name)」", tone: .info)
        if wasRunning { startMonitoring() }
    }

    func updateProject(id: UUID, name: String, client: String, notes: String) {
        guard let index = state.projects.firstIndex(where: { $0.id == id }) else { return }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        state.projects[index].name = title.isEmpty ? "未命名项目" : title
        state.projects[index].client = client.trimmingCharacters(in: .whitespacesAndNewlines)
        state.projects[index].notes = notes
        state.projects[index].updatedAt = Date()
        showToast("项目信息已更新", tone: .success)
    }

    func deleteProject(_ id: UUID) {
        guard state.projects.count > 1 else {
            showToast("至少保留一个项目。", tone: .warning)
            return
        }
        let wasActive = state.activeProjectID == id
        let wasRunning = engine.isRunning
        if wasActive && wasRunning { engine.stop() }
        state.projects.removeAll { $0.id == id }
        if wasActive {
            state.activeProjectID = state.projects.first?.id
            engine.resetSimulator()
            selectedReportID = nil
            selectedRuleID = state.projects.first?.rules.first?.id
            selectedChannel = state.projects.first?.sortedSpecs.first?.channel
            resetTransientMonitoringState()
        }
        showToast("项目已删除", tone: .info)
        if wasActive && wasRunning { startMonitoring() }
    }

    // MARK: - Monitoring lifecycle

    func startMonitoring() {
        guard !engine.isRunning else { return }
        guard let project = activeProject else {
            monitorError = MonitorEngineError.noActiveProject.localizedDescription
            return
        }
        let source = state.settings.monitorSource
        if source == .qtake {
            screenCaptureAllowed = ScreenCaptureService.hasPermission
            if !screenCaptureAllowed {
                _ = ScreenCaptureService.requestPermission()
                screenCaptureAllowed = ScreenCaptureService.hasPermission
            }
            if !screenCaptureAllowed {
                monitorError = ScreenCaptureError.permissionRequired.localizedDescription
                showToast("需要屏幕录制权限。授权后请重新打开 Camera Wacth。", tone: .warning)
                return
            }
        }
        if source == .simulator && project.sortedSpecs.isEmpty {
            monitorError = MonitorEngineError.simulatorHasNoCameras.localizedDescription
            showToast("当前项目没有机位，请先在「机位」中添加。", tone: .warning)
            return
        }
        monitorError = nil
        failureCount = 0
        sourceUnavailableAlerted = false
        pendingSignature = nil
        pendingCount = 0
        pendingSample = nil
        pendingCandidateText = nil
        if project.baselineEstablished {
            lastAcceptedSignature = signature(of: project.snapshots.values.filter(\.online))
        } else {
            lastAcceptedSignature = nil
        }
        engine.clearError()
        engine.start()
        if backgroundRuntimeEnabled { requestNotificationAuthorizationIfNeeded() }
    }

    func stopMonitoring() {
        engine.stop()
        pendingSignature = nil
        pendingCount = 0
        pendingSample = nil
        pendingCandidateText = nil
        failureCount = 0
        monitorError = nil
        sourceUnavailableAlerted = false
        if let project = activeProject, project.baselineEstablished {
            lastAcceptedSignature = signature(of: project.snapshots.values.filter(\.online))
        }
    }

    func setMonitorSource(_ source: MonitorSource) {
        guard state.settings.monitorSource != source else { return }
        let wasRunning = engine.isRunning
        if wasRunning { engine.stop() }
        state.settings.monitorSource = source
        engine.resetSimulator()
        if let index = state.activeProjectIndex {
            resetBaselineForSourceSwitch(index: index)
        }
        resetTransientMonitoringState()
        if source == .qtake { screenCaptureAllowed = ScreenCaptureService.hasPermission }
        showToast(
            source == .qtake ? "监听源：QTAKE Monitor（本地 OCR）" : "监听源：模拟机位",
            tone: .info
        )
        if wasRunning { startMonitoring() }
    }

    private func resetBaselineForSourceSwitch(index: Int) {
        state.projects[index].baselineEstablished = false
        state.projects[index].baselines = [:]
        state.projects[index].ruleLatches = [:]
        state.projects[index].ruleCooldowns = [:]
        state.projects[index].updatedAt = Date()
    }

    private func resetTransientMonitoringState() {
        pendingSignature = nil
        pendingCount = 0
        pendingSample = nil
        pendingCandidateText = nil
        failureCount = 0
        sourceUnavailableAlerted = false
        monitorError = nil
        if let project = activeProject, project.baselineEstablished {
            lastAcceptedSignature = signature(of: project.snapshots.values.filter(\.online))
        } else {
            lastAcceptedSignature = nil
        }
    }

    private func signature(of snapshots: [CameraSnapshot]) -> String {
        snapshots.sorted { $0.channel < $1.channel }
            .map(\.stableSignature)
            .joined(separator: ";")
    }

    func refreshScreenPermission() {
        screenCaptureAllowed = ScreenCaptureService.hasPermission
        if screenCaptureAllowed, monitorError?.contains("屏幕录制") == true {
            monitorError = nil
        }
    }

    func requestScreenPermission() {
        let granted = ScreenCaptureService.requestPermission()
        screenCaptureAllowed = granted || ScreenCaptureService.hasPermission
        if !screenCaptureAllowed {
            showToast("请在「系统设置 › 隐私与安全性 › 屏幕录制」中开启 Camera Wacth，然后重新打开 App。", tone: .warning)
        }
    }

    func openScreenRecordingPreferences() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func sampleNow() {
        guard engine.isRunning else {
            showToast("先开始监听，再立即采样。", tone: .info)
            return
        }
        Task { await engine.pollNow() }
    }

    // MARK: - Sample ingress and confirmation

    func receiveSample(_ sample: MonitorSample) {
        guard sample.projectID == state.activeProjectID,
              let index = state.projects.firstIndex(where: { $0.id == sample.projectID })
        else { return }

        failureCount = 0
        sourceUnavailableAlerted = false
        monitorError = nil
        let confirmations = max(1, state.settings.confirmations)
        let signature = sample.stableSignature

        // First valid sample establishes the silent baseline immediately.
        if !state.projects[index].baselineEstablished {
            lastAcceptedSignature = signature
            pendingSignature = nil
            pendingCount = 0
            pendingSample = nil
            pendingCandidateText = nil
            commit(sample: sample)
            return
        }

        if signature == lastAcceptedSignature {
            pendingSignature = nil
            pendingCount = 0
            pendingSample = nil
            pendingCandidateText = nil
            commit(sample: sample)
            return
        }

        if pendingSignature == signature {
            pendingCount += 1
            pendingSample = sample
        } else {
            pendingSignature = signature
            pendingCount = 1
            pendingSample = sample
        }

        if pendingCount >= confirmations {
            let toCommit = pendingSample ?? sample
            lastAcceptedSignature = signature
            pendingSignature = nil
            pendingCount = 0
            pendingSample = nil
            pendingCandidateText = nil
            commit(sample: toCommit)
        } else {
            pendingCandidateText = "发现新读数，等待复核 \(pendingCount)/\(confirmations)"
        }
    }

    func receiveFailure(message: String, at date: Date) {
        guard let index = state.activeProjectIndex else { return }
        monitorError = message
        failureCount += 1
        pendingSignature = nil
        pendingCount = 0
        pendingSample = nil
        pendingCandidateText = nil
        let maxFailures = max(1, state.settings.maxConsecutiveFailures)
        guard failureCount >= maxFailures,
              !sourceUnavailableAlerted,
              state.projects[index].baselineEstablished
        else { return }
        sourceUnavailableAlerted = true
        let event = DetectionEvent(
            createdAt: date,
            ruleID: nil,
            ruleKind: .sourceUnavailable,
            ruleName: RuleKind.sourceUnavailable.title,
            severity: .critical,
            channel: nil,
            title: "监看源连续 \(failureCount) 次采样失败",
            message: "\(message) 本地监听将继续重试。",
            details: "QTAKE Monitor Watch 1209 的健康保护：连续抓取/OCR 失败达到设定上限时发出系统汇报。"
        )
        state.projects[index].events.append(event)
        state.projects[index].timeline.append(
            TimelineEntry(
                date: date,
                type: .event,
                title: event.title,
                subtitle: event.message,
                severity: event.severity
            )
        )
        _ = createReport(
            projectIndex: index,
            events: [event],
            granularity: state.settings.reportGranularity,
            screenshotPNG: nil,
            manual: false
        )
    }

    private func commit(sample: MonitorSample) {
        guard let index = state.projects.firstIndex(where: { $0.id == sample.projectID }),
              state.activeProjectID == sample.projectID
        else { return }
        let events = RuleEvaluator.consume(
            project: &state.projects[index],
            reading: sample.snapshots,
            now: sample.capturedAt
        )
        guard !events.isEmpty else { return }
        _ = createReport(
            projectIndex: index,
            events: events,
            granularity: state.settings.reportGranularity,
            screenshotPNG: sample.screenshotPNG,
            manual: false
        )
    }

    // MARK: - Simulator

    func resetSimulatorData() {
        guard state.settings.monitorSource == .simulator, let index = state.activeProjectIndex else {
            showToast("只在「模拟机位」模式下可重置样例数据。", tone: .info)
            return
        }
        let wasRunning = engine.isRunning
        if wasRunning { engine.stop() }
        engine.resetSimulator()
        var project = state.projects[index]
        // Restore the four seeded readings for channels that still exist and
        // zero the local baseline so the reset itself is silent.
        let defaults: [(String, Int, Int, String)] = [
            ("A", 40, 24, "01:44:43:13"), ("B", 31, 24, "01:44:43:14"),
            ("C", 18, 24, "01:44:43:12"), ("D", 52, 24, "01:44:43:13")
        ]
        for (channel, remaining, fps, tc) in defaults {
            guard let spec = project.spec(for: channel) else { continue }
            project.snapshots[channel] = CameraSnapshot(
                channel: channel,
                name: spec.name,
                roll: "\(channel)0010",
                clip: "C001",
                status: "待机",
                remainingMinutes: remaining,
                timecode: tc,
                frameRate: Double(fps),
                format: "4.6K RAW K445",
                formatKey: "4.6K K445 RAW",
                timecodeInk: .white,
                timecodeLabelInk: .white,
                timecodeMismatch: false,
                observedAt: Date(),
                online: true,
                source: .simulator
            )
        }
        project.baselineEstablished = false
        project.baselines = [:]
        project.ruleLatches = [:]
        project.ruleCooldowns = [:]
        state.projects[index] = project
        resetTransientMonitoringState()
        showToast("模拟机位数据已重置为初始读数", tone: .success)
        if wasRunning { startMonitoring() }
    }

    func simulate(_ scenario: SimulatorScenario) {
        guard state.settings.monitorSource == .simulator else {
            showToast("请先把监听源切换为「模拟机位」。", tone: .info)
            return
        }
        guard let project = activeProject, !project.sortedSpecs.isEmpty else {
            showToast("当前项目没有机位，请先添加机位或开始监听。", tone: .warning)
            return
        }
        let wasRunning = engine.isRunning
        if !wasRunning { startMonitoring() }
        guard engine.isRunning else { return }
        Task { [weak self] in
            guard let self else { return }
            if !self.state.projects.contains(where: { $0.id == project.id && $0.baselineEstablished }) {
                await self.engine.pollNow()
            }
            self.engine.applySimulatorScenario(scenario)
            await self.engine.pollNow()
            try? await Task.sleep(nanoseconds: 350_000_000)
            await self.engine.pollNow()
            if !wasRunning {
                // Starting just for the demonstration is intentional; keep
                // monitoring so the next real poll can continue the baseline.
                self.showToast("模拟变化已注入，本地监听已开始", tone: .info)
            }
        }
    }

    // MARK: - Cameras

    @discardableResult
    func addCamera(channel: String, name: String, model: String, expectedFPS: Double?, expectedFormat: String?, notes: String) -> Bool {
        guard let index = state.activeProjectIndex else { return false }
        let normalized = channel.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard normalized.range(of: "^[A-H]$", options: .regularExpression) != nil else {
            showToast("机位通道必须是 A–H 中的一个字母。", tone: .warning)
            return false
        }
        guard state.projects[index].spec(for: normalized) == nil else {
            showToast("通道 \(normalized) 已存在。", tone: .warning)
            return false
        }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let spec = CameraSpec(
            channel: normalized,
            name: cleanName.isEmpty ? "\(normalized) 机" : cleanName,
            cameraModel: model.trimmingCharacters(in: .whitespacesAndNewlines),
            expectedFPS: expectedFPS,
            expectedFormat: expectedFormat?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true ? nil : expectedFormat,
            notes: notes
        )
        state.projects[index].cameraSpecs.append(spec)
        state.projects[index].ignoredChannels.remove(normalized)
        state.projects[index].knownChannels.insert(normalized)
        if state.projects[index].masterChannel == nil { state.projects[index].masterChannel = normalized }
        state.projects[index].updatedAt = Date()
        if state.settings.monitorSource == .simulator {
            engine.enrollSimulatorCamera(spec)
        }
        if selectedChannel == nil { selectedChannel = normalized }
        showToast("已添加 \(normalized) 机位", tone: .success)
        return true
    }

    func updateCamera(_ spec: CameraSpec) {
        guard let index = state.activeProjectIndex,
              let cameraIndex = state.projects[index].cameraSpecs.firstIndex(where: { $0.id == spec.id })
        else { return }
        let old = state.projects[index].cameraSpecs[cameraIndex]
        var updated = spec
        updated.channel = old.channel
        updated.name = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if updated.name.isEmpty { updated.name = old.name }
        state.projects[index].cameraSpecs[cameraIndex] = updated
        // Keep the live snapshot's display name in sync before the next poll.
        if var snapshot = state.projects[index].snapshots[old.channel] {
            snapshot.name = updated.name
            state.projects[index].snapshots[old.channel] = snapshot
        }
        state.projects[index].updatedAt = Date()
        showToast("\(updated.channel) 机信息已更新", tone: .success)
    }

    func removeCamera(id: UUID) {
        guard let index = state.activeProjectIndex,
              let cameraIndex = state.projects[index].cameraSpecs.firstIndex(where: { $0.id == id })
        else { return }
        let channel = state.projects[index].cameraSpecs[cameraIndex].channel
        state.projects[index].cameraSpecs.remove(at: cameraIndex)
        state.projects[index].ignoredChannels.insert(channel)
        state.projects[index].knownChannels.remove(channel)
        state.projects[index].snapshots.removeValue(forKey: channel)
        state.projects[index].baselines.removeValue(forKey: channel)
        state.projects[index].ruleLatches = state.projects[index].ruleLatches.filter { !$0.key.hasSuffix("|\(channel)") }
        state.projects[index].ruleCooldowns = state.projects[index].ruleCooldowns.filter { !$0.key.hasSuffix("|\(channel)") }
        if state.projects[index].masterChannel == channel {
            state.projects[index].masterChannel = state.projects[index].sortedSpecs.first?.channel
        }
        if selectedChannel == channel {
            selectedChannel = state.projects[index].masterChannel ?? state.projects[index].sortedSpecs.first?.channel
        }
        state.projects[index].updatedAt = Date()
        showToast("已移除 \(channel) 机位；重新添加同一通道即可恢复", tone: .info)
    }

    func setMasterChannel(_ channel: String) {
        guard let index = state.activeProjectIndex,
              state.projects[index].spec(for: channel) != nil
        else { return }
        state.projects[index].masterChannel = channel
        selectedChannel = channel
    }

    // MARK: - Rules

    func updateRule(_ rule: WatchRule) {
        guard let index = state.activeProjectIndex,
              let ruleIndex = state.projects[index].rules.firstIndex(where: { $0.id == rule.id })
        else { return }
        var updated = rule
        updated.name = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if updated.name.isEmpty { updated.name = updated.kind.title }
        state.projects[index].rules[ruleIndex] = updated
        state.projects[index].updatedAt = Date()
    }

    func setRuleEnabled(_ id: UUID, enabled: Bool) {
        guard let index = state.activeProjectIndex,
              let ruleIndex = state.projects[index].rules.firstIndex(where: { $0.id == id })
        else { return }
        state.projects[index].rules[ruleIndex].enabled = enabled
        state.projects[index].updatedAt = Date()
    }

    @discardableResult
    func addRule(kind: RuleKind, name: String, threshold: Double, severity: Severity, scopeChannel: String?, cooldownSeconds: TimeInterval) -> UUID? {
        guard let index = state.activeProjectIndex, kind.isUserConfigurable else { return nil }
        let rule = WatchRule(
            kind: kind,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? kind.title : name,
            enabled: true,
            threshold: threshold,
            severity: severity,
            cooldownSeconds: cooldownSeconds,
            scopeChannel: scopeChannel,
            isBuiltIn: false
        )
        state.projects[index].rules.append(rule)
        state.projects[index].updatedAt = Date()
        selectedRuleID = rule.id
        showToast("已添加规则「\(rule.name)」", tone: .success)
        return rule.id
    }

    func deleteRule(id: UUID) {
        guard let index = state.activeProjectIndex,
              let rule = state.projects[index].rules.first(where: { $0.id == id })
        else { return }
        guard !rule.isBuiltIn else {
            showToast("内置规则可禁用，不能删除。", tone: .info)
            return
        }
        state.projects[index].rules.removeAll { $0.id == id }
        if selectedRuleID == id { selectedRuleID = state.projects[index].rules.first?.id }
        state.projects[index].updatedAt = Date()
        showToast("规则已删除", tone: .info)
    }

    func rule(id: UUID) -> WatchRule? {
        activeProject?.rules.first { $0.id == id }
    }

    // MARK: - Reports and DeepSeek

    @discardableResult
    private func createReport(
        projectIndex: Int,
        events: [DetectionEvent],
        granularity: Granularity,
        screenshotPNG: Data?,
        manual: Bool
    ) -> UUID? {
        guard state.projects.indices.contains(projectIndex) else { return nil }
        let project = state.projects[projectIndex]
        let snapshots = project.sortedSpecs.compactMap { project.snapshots[$0.channel] }
        let now = Date()
        let draft = ReportComposer.localDraft(
            project: project,
            events: events,
            snapshots: snapshots,
            granularity: granularity,
            now: now
        )
        let apiKeyAvailable = resolvedAPIKey() != nil
        let auto = state.settings.autoGenerateReports
        let callDeepSeek = apiKeyAvailable && auto
        let reportID = UUID()
        let imageFilename: String?
        if let screenshotPNG, !screenshotPNG.isEmpty {
            imageFilename = store.saveEvidencePNG(screenshotPNG, reportID: reportID)
        } else {
            imageFilename = nil
        }
        let localError: String?
        if !auto {
            localError = "自动 DeepSeek 汇报已关闭；以下为本地确定性简报。"
        } else if !apiKeyAvailable {
            localError = "尚未配置 DeepSeek API Key；以下为本地确定性简报。"
        } else {
            localError = nil
        }
        let report = WatchReport(
            id: reportID,
            projectID: project.id,
            createdAt: now,
            granularity: granularity,
            provider: callDeepSeek ? .pending : .localFallback,
            status: callDeepSeek ? .generating : .ready,
            title: draft.title,
            executiveSummary: draft.executiveSummary,
            findings: draft.findings,
            recommendations: draft.recommendations,
            eventIDs: events.map(\.id),
            evidenceSnapshots: snapshots,
            errorMessage: localError,
            imageFilename: imageFilename
        )
        let eventIDs = Set(events.map(\.id))
        for eventIndex in state.projects[projectIndex].events.indices
        where eventIDs.contains(state.projects[projectIndex].events[eventIndex].id) {
            state.projects[projectIndex].events[eventIndex].reportID = reportID
        }
        state.projects[projectIndex].reports.append(report)
        state.projects[projectIndex].timeline.append(
            TimelineEntry(
                date: now,
                type: .report,
                title: report.title,
                subtitle: callDeepSeek ? "DeepSeek 正在生成汇报…" : "本地简报已生成",
                severity: events.map(\.severity).max(),
                reportID: reportID
            )
        )
        state.projects[projectIndex].updatedAt = now
        selectedReportID = reportID
        if callDeepSeek {
            generatingReportIDs = generatingReportIDs.union([reportID])
            let projectID = project.id
            Task { [weak self] in
                await self?.runDeepSeek(projectID: projectID, reportID: reportID)
            }
        }
        if !manual { deliverNotification(events: events, report: report) }
        return reportID
    }

    func createManualReport() {
        guard let index = activeProjectIndex else { return }
        let project = state.projects[index]
        if project.sortedSpecs.isEmpty {
            showToast("当前项目没有机位，无法生成巡检汇报。", tone: .warning)
            return
        }
        _ = createReport(
            projectIndex: index,
            events: [],
            granularity: state.settings.reportGranularity,
            screenshotPNG: nil,
            manual: true
        )
        showToast("已创建巡检汇报", tone: .success)
    }

    func regenerateReport(_ reportID: UUID) {
        guard let index = activeProjectIndex,
              let reportIndex = state.projects[index].reports.firstIndex(where: { $0.id == reportID })
        else { return }
        guard !generatingReportIDs.contains(reportID) else { return }
        guard resolvedAPIKey() != nil else {
            showToast("请先在「集成」中保存 DeepSeek API Key。", tone: .warning)
            return
        }
        guard state.settings.autoGenerateReports else {
            showToast("请先在「设置」中开启自动生成 DeepSeek 汇报。", tone: .warning)
            return
        }
        let granularity = state.settings.reportGranularity
        state.projects[index].reports[reportIndex].granularity = granularity
        state.projects[index].reports[reportIndex].provider = .pending
        state.projects[index].reports[reportIndex].status = .generating
        state.projects[index].reports[reportIndex].errorMessage = nil
        generatingReportIDs = generatingReportIDs.union([reportID])
        let projectID = state.projects[index].id
        Task { [weak self] in
            await self?.runDeepSeek(projectID: projectID, reportID: reportID)
        }
    }

    private func runDeepSeek(projectID: UUID, reportID: UUID) async {
        defer { generatingReportIDs.remove(reportID) }
        guard let key = resolvedAPIKey(), !key.isEmpty else {
            finishDeepSeekFallback(projectID: projectID, reportID: reportID, message: "尚未配置 DeepSeek API Key。")
            return
        }
        guard let project = state.projects.first(where: { $0.id == projectID }),
              let report = project.reports.first(where: { $0.id == reportID })
        else { return }
        let credentials = DeepSeekCredentials(
            apiKey: key,
            baseURL: state.settings.deepSeekBaseURL,
            model: state.settings.deepSeekModel
        )
        let eventIDs = Set(report.eventIDs)
        let events = project.events.filter { eventIDs.contains($0.id) }
        let started = Date()
        do {
            let analysis = try await deepSeekClient.generateReport(
                credentials: credentials,
                projectName: project.name,
                clientName: project.client,
                granularity: report.granularity,
                events: events,
                snapshots: report.evidenceSnapshots,
                generatedAt: report.createdAt
            )
            guard let index = state.projects.firstIndex(where: { $0.id == projectID }),
                  let reportIndex = state.projects[index].reports.firstIndex(where: { $0.id == reportID })
            else { return }
            let existing = state.projects[index].reports[reportIndex]
            state.projects[index].reports[reportIndex].provider = .deepSeek
            state.projects[index].reports[reportIndex].status = .ready
            state.projects[index].reports[reportIndex].title = analysis.title
            state.projects[index].reports[reportIndex].executiveSummary = analysis.executiveSummary
            state.projects[index].reports[reportIndex].findings = analysis.findings.isEmpty ? existing.findings : analysis.findings
            state.projects[index].reports[reportIndex].recommendations = analysis.recommendations.isEmpty ? existing.recommendations : analysis.recommendations
            state.projects[index].reports[reportIndex].errorMessage = nil
            state.projects[index].reports[reportIndex].model = credentials.model
            state.projects[index].reports[reportIndex].latencyMs = Int(Date().timeIntervalSince(started) * 1000)
            if let timelineIndex = state.projects[index].timeline.lastIndex(where: { $0.reportID == reportID }) {
                state.projects[index].timeline[timelineIndex].title = analysis.title
                state.projects[index].timeline[timelineIndex].subtitle = "DeepSeek 汇报已生成"
                state.projects[index].timeline[timelineIndex].severity = analysis.findings.map(\.severity).max()
                    ?? state.projects[index].reports[reportIndex].findings.map(\.severity).max()
            }
            showToast("DeepSeek 汇报已生成", tone: .success)
        } catch {
            finishDeepSeekFallback(
                projectID: projectID,
                reportID: reportID,
                message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            )
        }
    }

    private func finishDeepSeekFallback(projectID: UUID, reportID: UUID, message: String) {
        guard let index = state.projects.firstIndex(where: { $0.id == projectID }),
              let reportIndex = state.projects[index].reports.firstIndex(where: { $0.id == reportID })
        else { return }
        state.projects[index].reports[reportIndex].provider = .localFallback
        state.projects[index].reports[reportIndex].status = .ready
        state.projects[index].reports[reportIndex].errorMessage = message
        if let timelineIndex = state.projects[index].timeline.lastIndex(where: { $0.reportID == reportID }) {
            state.projects[index].timeline[timelineIndex].subtitle = "本地简报已生成 · DeepSeek 不可用"
        }
        showToast("DeepSeek 暂不可用，已保留本地简报", tone: .warning)
    }

    func selectReport(_ id: UUID) {
        selectedReportID = id
        guard let index = activeProjectIndex,
              let reportIndex = state.projects[index].reports.firstIndex(where: { $0.id == id }),
              !state.projects[index].reports[reportIndex].isRead
        else { return }
        state.projects[index].reports[reportIndex].isRead = true
    }

    func reportContext(for id: UUID) -> (project: Project, report: WatchReport, events: [DetectionEvent])? {
        guard let project = activeProject, let report = project.reports.first(where: { $0.id == id }) else { return nil }
        let ids = Set(report.eventIDs)
        let events = project.events.filter { ids.contains($0.id) }
        return (project, report, events)
    }

    func markdown(for reportID: UUID) -> String? {
        guard let context = reportContext(for: reportID) else { return nil }
        return ReportComposer.markdown(
            report: context.report,
            project: context.project,
            events: context.events
        )
    }

    func copyMarkdown(_ reportID: UUID) {
        guard let text = markdown(for: reportID) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        showToast("Markdown 汇报已复制", tone: .success)
    }

    @discardableResult
    func exportMarkdown(_ reportID: UUID) -> URL? {
        guard let context = reportContext(for: reportID) else { return nil }
        let md = ReportComposer.markdown(report: context.report, project: context.project, events: context.events)
        do {
            try FileManager.default.createDirectory(at: store.exportDirectoryURL, withIntermediateDirectories: true)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let url = store.exportDirectoryURL.appendingPathComponent("CameraWacth-汇报-\(formatter.string(from: Date())).md")
            try md.write(to: url, atomically: true, encoding: .utf8)
            showToast("已导出到 Exports 文件夹", tone: .success)
            return url
        } catch {
            showToast("导出失败：\(error.localizedDescription)", tone: .error)
            return nil
        }
    }

    @discardableResult
    func exportYueliuPackage(_ reportID: UUID) -> URL? {
        guard let context = reportContext(for: reportID) else { return nil }
        let imageData = store.evidenceURL(for: context.report.imageFilename).flatMap { try? Data(contentsOf: $0) }
        do {
            try FileManager.default.createDirectory(at: store.exportDirectoryURL, withIntermediateDirectories: true)
            let folder = try YueliuExporter.export(
                report: context.report,
                project: context.project,
                events: context.events,
                imageData: imageData,
                to: store.exportDirectoryURL
            )
            showToast("阅流交接包已生成 · 可在 Exports 查看", tone: .success)
            return folder
        } catch {
            showToast("阅流交接包生成失败：\(error.localizedDescription)", tone: .error)
            return nil
        }
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openDataDirectory() {
        try? FileManager.default.createDirectory(at: store.directoryURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(store.directoryURL)
    }

    func evidenceImageData(for filename: String?) -> Data? {
        guard let url = store.evidenceURL(for: filename) else { return nil }
        return try? Data(contentsOf: url)
    }

    // MARK: - DeepSeek API key & connection test

    private func resolvedAPIKey() -> String? {
        if let transientAPIKey, !transientAPIKey.isEmpty { return transientAPIKey }
        return KeychainStore.resolvedAPIKey(store: keychain)
    }

    func saveAPIKey(_ draft: String) {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showToast("API Key 不能为空。", tone: .warning)
            return
        }
        do {
            try keychain.save(trimmed)
            transientAPIKey = nil
            apiKeyStorageNote = nil
            apiKeyConfigured = true
            deepSeekTestMessage = nil
            showToast("DeepSeek API Key 已保存到登录钥匙串", tone: .success)
        } catch {
            // Ad-hoc/dev builds may have an unavailable keychain. Keep the key
            // in memory only for this run instead of writing it to disk.
            transientAPIKey = trimmed
            apiKeyConfigured = true
            apiKeyStorageNote = "钥匙串不可用，API Key 仅保存在本次运行内存中。"
            deepSeekTestMessage = nil
            showToast("API Key 已在本次运行中生效（未写入磁盘）", tone: .warning)
        }
    }

    func removeAPIKey() {
        try? keychain.delete()
        transientAPIKey = nil
        apiKeyStorageNote = nil
        apiKeyConfigured = resolvedAPIKey() != nil
        deepSeekTestMessage = nil
        showToast(apiKeyConfigured ? "已移除钥匙串 Key；仍检测到环境变量 Key" : "已移除 DeepSeek API Key", tone: .info)
    }

    func testDeepSeekConnection() async {
        guard let key = resolvedAPIKey(), !key.isEmpty else {
            deepSeekTestMessage = "请先保存 API Key。"
            return
        }
        guard !isTestingDeepSeek else { return }
        isTestingDeepSeek = true
        deepSeekTestMessage = "正在连接 DeepSeek…"
        let credentials = DeepSeekCredentials(
            apiKey: key,
            baseURL: state.settings.deepSeekBaseURL,
            model: state.settings.deepSeekModel
        )
        do {
            let models = try await deepSeekClient.testConnection(credentials: credentials)
            let modelNames = models.filter { $0.contains("deepseek") }
            deepSeekTestMessage = "连接成功 · 发现 \(models.count) 个模型（\(modelNames.prefix(3).joined(separator: " / "))）"
            showToast("DeepSeek 连接成功", tone: .success)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            deepSeekTestMessage = message
            showToast("DeepSeek 连接失败", tone: .error)
        }
        isTestingDeepSeek = false
    }

    // MARK: - OBS WebSocket (read-only local diagnostics)

    func saveOBSPassword(_ draft: String) {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            clearOBSPassword()
            return
        }
        do {
            try obsKeychain.save(trimmed)
            transientOBSPassword = nil
            obsPasswordConfigured = true
            showToast("OBS WebSocket 密码已保存到登录钥匙串", tone: .success)
        } catch {
            transientOBSPassword = trimmed
            obsPasswordConfigured = true
            showToast("OBS 密码仅在本次运行内存中生效", tone: .warning)
        }
    }

    func clearOBSPassword() {
        try? obsKeychain.delete()
        transientOBSPassword = nil
        obsPasswordConfigured = false
        obsStatus = nil
        obsStatusMessage = nil
        showToast("已清除保存的 OBS WebSocket 密码", tone: .info)
    }

    private func resolvedOBSPassword() -> String {
        if let transientOBSPassword, !transientOBSPassword.isEmpty { return transientOBSPassword }
        return obsKeychain.read() ?? ""
    }

    func testOBSConnection() async {
        guard !isTestingOBS else { return }
        isTestingOBS = true
        obsStatusMessage = "正在连接 OBS WebSocket…"
        defer { isTestingOBS = false }
        do {
            let client = try OBSWebSocketClient(
                host: state.settings.obsHost,
                port: state.settings.obsPort,
                password: resolvedOBSPassword()
            )
            let status = try await client.fetchStatus()
            obsStatus = status
            obsStatusMessage = "已连接 · \(status.summary)"
            showToast("OBS 连接成功 · \(status.isRecording ? "正在录制" : "未录制")", tone: .success)
        } catch {
            obsStatus = nil
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            obsStatusMessage = message
            showToast("OBS 连接失败", tone: .error)
        }
    }

    // MARK: - Notifications

    private func requestNotificationAuthorizationIfNeeded() {
        guard state.settings.notificationsEnabled else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
            }
        }
    }

    private func deliverNotification(events: [DetectionEvent], report: WatchReport) {
        guard state.settings.notificationsEnabled, backgroundRuntimeEnabled else { return }
        NSSound(named: NSSound.Name("Glass"))?.play()
        let content = UNMutableNotificationContent()
        content.title = events.max(by: { $0.severity < $1.severity })?.title ?? report.title
        content.body = report.title
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: report.id.uuidString,
            content: content,
            trigger: nil
        )
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            try? await center.add(request)
        }
    }

    // MARK: - Non-interactive QA hooks

    /// Optional environment hooks used by the build/QA scripts to place the
    /// app on a section or drive the simulator without synthetic mouse input.
    /// They are inert during normal use (no environment variables are set).
    private func configureQAEnvironmentIfNeeded() {
        let env = ProcessInfo.processInfo.environment
        if let raw = env["CW_QA_SECTION"], let target = AppSection(rawValue: raw) {
            section = target
        }
        if env["CW_QA_MANUAL_REPORT"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                guard let self, let project = self.activeProject, !project.sortedSpecs.isEmpty else { return }
                self.startMonitoring()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                    self?.createManualReport()
                }
            }
        } else if let raw = env["CW_QA_SCENARIO"], let scenario = SimulatorScenario(rawValue: raw) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self else { return }
                self.setMonitorSource(.simulator)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    self?.simulate(scenario)
                }
            }
        } else if env["CW_QA_AUTOSTART"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self else { return }
                self.setMonitorSource(.simulator)
                self.startMonitoring()
            }
        }
    }
}
