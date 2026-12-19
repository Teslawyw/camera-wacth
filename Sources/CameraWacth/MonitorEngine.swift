import Foundation
import Combine
import CameraWacthCore

struct MonitorSample {
    var projectID: UUID
    var snapshots: [CameraSnapshot]
    var source: MonitorSource
    var capturedAt: Date
    var screenshotPNG: Data?
    var captureDescription: String?

    var stableSignature: String {
        snapshots
            .sorted { $0.channel < $1.channel }
            .map(\.stableSignature)
            .joined(separator: ";")
    }
}

enum SimulatorScenario: String, CaseIterable, Identifiable {
    case cardDrop
    case lowCard
    case fpsChange
    case formatChange
    case timecodeLoss
    case newCamera
    case offline

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cardDrop: return "存储卡递减 10 分钟"
        case .lowCard: return "存储卡低余量"
        case .fpsChange: return "帧率变化"
        case .formatChange: return "拍摄格式变化"
        case .timecodeLoss: return "LTC 信号丢失"
        case .newCamera: return "新机位接入"
        case .offline: return "机位离线"
        }
    }

    var symbol: String {
        switch self {
        case .cardDrop: return "externaldrive.fill.badge.minus"
        case .lowCard: return "externaldrive.fill.badge.exclamationmark"
        case .fpsChange: return "speedometer"
        case .formatChange: return "camera.aperture"
        case .timecodeLoss: return "waveform.badge.exclamationmark"
        case .newCamera: return "plus.viewfinder"
        case .offline: return "wifi.slash"
        }
    }

    var detail: String {
        switch self {
        case .cardDrop: return "A 机剩余时长减少 10 分钟"
        case .lowCard: return "C 机剩余时长降到 8 分钟以下"
        case .fpsChange: return "B 机在 24 与 23.976 间切换"
        case .formatChange: return "B 机切换至 ProRes 422 HQ"
        case .timecodeLoss: return "C 机颜色异常并偏离多数派 30 秒"
        case .newCamera: return "出现未记录的新通道"
        case .offline: return "D 机从连续两次采样中消失"
        }
    }
}

enum MonitorEngineError: LocalizedError {
    case noActiveProject
    case noCameras
    case ocrEmpty
    case simulatorHasNoCameras

    var errorDescription: String? {
        switch self {
        case .noActiveProject:
            return "没有活动项目。请先在「项目」中创建或选择一个项目。"
        case .noCameras:
            return "这张 QTAKE 抓帧中没有识别到机位 OSD。请确认实时画面可见、窗口不是原生全屏。"
        case .ocrEmpty:
            return "Vision OCR 没有从 QTAKE 窗口中读到任何文字。"
        case .simulatorHasNoCameras:
            return "当前项目没有机位。请在「机位」中添加机位，或切换到 QTAKE Monitor。"
        }
    }
}

@MainActor
final class MonitorEngine: ObservableObject {
    weak var model: AppModel?

    @Published private(set) var isRunning = false
    @Published private(set) var lastPollAt: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var captureDescription: String?
    @Published private(set) var simulatorSnapshots: [String: CameraSnapshot] = [:]

    private var loopTask: Task<Void, Never>?
    private var generation = UUID()
    private var isPolling = false

    // MARK: Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true
        lastError = nil
        let token = UUID()
        generation = token
        loopTask = Task { [weak self] in
            await self?.runLoop(generation: token)
        }
    }

    func stop() {
        isRunning = false
        generation = UUID()
        loopTask?.cancel()
        loopTask = nil
        lastError = nil
    }

    func clearError() {
        lastError = nil
    }

    func resetSimulator() {
        simulatorSnapshots = [:]
    }

    /// Waits for any in-flight poll, then performs one poll. Main-actor
    /// isolation guarantees the `isPolling` gate has no data races.
    func pollNow() async {
        while isPolling {
            try? await Task.sleep(nanoseconds: 100_000_000)
            if Task.isCancelled { return }
        }
        guard !isPolling else { return }
        isPolling = true
        defer { isPolling = false }
        await performPoll()
    }

    private func runLoop(generation token: UUID) async {
        while !Task.isCancelled && isRunning && generation == token {
            await pollNow()
            guard !Task.isCancelled && isRunning && generation == token else { break }
            let interval = max(1, model?.state.settings.pollInterval ?? 5)
            do {
                try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            } catch {
                break
            }
        }
    }

    // MARK: Poll

    private func performPoll() async {
        guard let model, let project = model.activeProject else {
            lastPollAt = Date()
            lastError = MonitorEngineError.noActiveProject.localizedDescription
            model?.receiveFailure(message: lastError ?? "没有活动项目", at: Date())
            return
        }
        let projectID = project.id
        let source = model.state.settings.monitorSource
        do {
            switch source {
            case .qtake:
                try await pollQTAKE(projectID: projectID)
            case .simulator:
                pollSimulator(projectID: projectID)
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            lastPollAt = Date()
            lastError = message
            model.receiveFailure(message: message, at: Date())
        }
    }

    private func pollQTAKE(projectID: UUID) async throws {
        let captured = try await ScreenCaptureService.captureQTAKE()
        let observations = try await VisionOCRService.recognize(captured.image)
        guard !observations.isEmpty else { throw MonitorEngineError.ocrEmpty }
        var frame = QTAKEParser.parse(observations)
        guard !frame.cameras.isEmpty else { throw MonitorEngineError.noCameras }

        // Format text sits in a small sub-region above each camera row. Crop
        // and re-OCR it exactly like the 1209 watcher did.
        await QTAKEFormatExtractor.enrich(frame: &frame, image: captured.image)

        let specs = model?.activeProject?.cameraSpecs ?? []
        let nameByChannel = Dictionary(uniqueKeysWithValues: specs.map { ($0.channel, $0.name) })
        let snapshots = frame.cameras.values.map { parsed in
            parsed.snapshot(
                named: nameByChannel[parsed.channel],
                source: .qtake,
                now: captured.capturedAt
            )
        }
        let sample = MonitorSample(
            projectID: projectID,
            snapshots: snapshots,
            source: .qtake,
            capturedAt: captured.capturedAt,
            screenshotPNG: captured.pngData,
            captureDescription: "QTAKE Monitor · \(captured.pixelWidth)×\(captured.pixelHeight) 抓帧"
        )
        lastPollAt = Date()
        lastError = nil
        captureDescription = sample.captureDescription
        model?.receiveSample(sample)
    }

    private func pollSimulator(projectID: UUID) {
        guard let model, let project = model.activeProject, project.id == projectID else { return }
        ensureSimulatorSnapshots(project: project)
        guard !simulatorSnapshots.isEmpty else {
            throwSimulatorFailure(MonitorEngineError.simulatorHasNoCameras)
            return
        }
        let now = Date()
        let interval = max(1, Int(model.state.settings.pollInterval.rounded()))
        for (channel, var snapshot) in simulatorSnapshots {
            if let timecode = snapshot.timecode {
                snapshot.timecode = Self.addSeconds(interval, to: timecode)
            }
            snapshot.observedAt = now
            snapshot.online = true
            snapshot.source = .simulator
            simulatorSnapshots[channel] = snapshot
        }
        let snapshots = simulatorSnapshots.values.map { $0 }
        let sample = MonitorSample(
            projectID: projectID,
            snapshots: snapshots,
            source: .simulator,
            capturedAt: now,
            screenshotPNG: nil,
            captureDescription: "模拟机位 · \(snapshots.count) 通道 · 本地生成"
        )
        lastPollAt = Date()
        lastError = nil
        captureDescription = sample.captureDescription
        model.receiveSample(sample)
    }

    private func throwSimulatorFailure(_ error: Error) {
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        lastPollAt = Date()
        lastError = message
        model?.receiveFailure(message: message, at: Date())
    }

    // MARK: Simulator

    private func ensureSimulatorSnapshots(project: Project) {
        guard simulatorSnapshots.isEmpty else { return }
        let sortedSpecs = project.sortedSpecs
        guard !sortedSpecs.isEmpty else { return }
        let referenceTimecode = project.snapshots.values.compactMap(\.timecode).first ?? "01:00:00:00"
        for spec in sortedSpecs {
            if var existing = project.snapshots[spec.channel] {
                existing.name = spec.name
                existing.source = .simulator
                existing.online = true
                if existing.frameRate == nil { existing.frameRate = spec.expectedFPS ?? 24 }
                if existing.format == nil {
                    let format = spec.expectedFormat ?? "4.6K RAW K445"
                    existing.format = format
                    existing.formatKey = Self.formatKey(format)
                }
                if existing.timecode == nil { existing.timecode = referenceTimecode }
                simulatorSnapshots[spec.channel] = existing
            } else {
                simulatorSnapshots[spec.channel] = Self.makeSimulatorSnapshot(
                    for: spec,
                    referenceTimecode: referenceTimecode
                )
            }
        }
    }

    /// Called by AppModel when a camera is added while simulator data is live.
    func enrollSimulatorCamera(_ spec: CameraSpec) {
        guard let model, let project = model.activeProject else { return }
        if simulatorSnapshots.isEmpty && project.baselineEstablished == false {
            return
        }
        let referenceTimecode = simulatorSnapshots.values.compactMap(\.timecode).first ?? "01:00:00:00"
        simulatorSnapshots[spec.channel] = Self.makeSimulatorSnapshot(
            for: spec,
            referenceTimecode: referenceTimecode
        )
    }

    private static func makeSimulatorSnapshot(for spec: CameraSpec, referenceTimecode: String) -> CameraSnapshot {
        let format = spec.expectedFormat ?? "4.6K RAW K445"
        let fps = spec.expectedFPS ?? 24
        return CameraSnapshot(
            channel: spec.channel,
            name: spec.name,
            roll: "\(spec.channel)0010",
            clip: "C001",
            status: "待机",
            remainingMinutes: 45,
            timecode: referenceTimecode,
            frameRate: fps,
            format: format,
            formatKey: formatKey(format),
            timecodeInk: .white,
            timecodeLabelInk: .white,
            timecodeMismatch: false,
            timecodeReference: nil,
            observedAt: Date(),
            online: true,
            source: .simulator
        )
    }

    func applySimulatorScenario(_ scenario: SimulatorScenario) {
        guard let model, let project = model.activeProject else { return }
        ensureSimulatorSnapshots(project: project)
        guard !simulatorSnapshots.isEmpty else { return }
        let sorted = simulatorSnapshots.keys.sorted()
        switch scenario {
        case .cardDrop:
            let channel = simulatorSnapshots["A"] != nil ? "A" : sorted[0]
            simulatorSnapshots[channel]?.remainingMinutes = max(0, (simulatorSnapshots[channel]?.remainingMinutes ?? 40) - 10)

        case .lowCard:
            let channel = simulatorSnapshots["C"] != nil ? "C" : sorted[0]
            simulatorSnapshots[channel]?.remainingMinutes = min(simulatorSnapshots[channel]?.remainingMinutes ?? 8, 8)

        case .fpsChange:
            let channel = simulatorSnapshots["B"] != nil ? "B" : sorted[min(1, sorted.count - 1)]
            let current = simulatorSnapshots[channel]?.frameRate ?? 24
            simulatorSnapshots[channel]?.frameRate = abs(current - 23.976) < 0.0005 ? 24 : 23.976

        case .formatChange:
            let channel = simulatorSnapshots["B"] != nil ? "B" : sorted[min(1, sorted.count - 1)]
            let current = simulatorSnapshots[channel]?.format ?? "4.6K RAW K445"
            let next = current.uppercased().contains("PRORES") ? "4.6K RAW K445" : "HD ProRes 422 HQ"
            simulatorSnapshots[channel]?.format = next
            simulatorSnapshots[channel]?.formatKey = Self.formatKey(next)

        case .timecodeLoss:
            let channel = simulatorSnapshots["C"] != nil ? "C" : sorted[0]
            if var snapshot = simulatorSnapshots[channel], let timecode = snapshot.timecode {
                snapshot.timecode = Self.addSeconds(30, to: timecode)
                snapshot.timecodeInk = .yellow
                snapshot.timecodeLabelInk = .yellow
                snapshot.timecodeMismatch = true
                let peers = simulatorSnapshots.filter { $0.key != channel }.sorted { $0.key < $1.key }
                let reference = peers.first(where: { $0.value.timecode != nil })?.value.timecode
                snapshot.timecodeReference = reference
                simulatorSnapshots[channel] = snapshot
            }

        case .newCamera:
            let available = "ABCDEFGH".compactMap { String($0) }.first { simulatorSnapshots[$0] == nil }
            if let channel = available {
                let spec = CameraSpec(
                    channel: channel,
                    name: "\(channel) 机 · 新接入",
                    cameraModel: "待识别机型",
                    expectedFPS: 24,
                    expectedFormat: "4.6K RAW K445"
                )
                let reference = simulatorSnapshots["A"]?.timecode
                    ?? simulatorSnapshots.values.compactMap(\.timecode).first
                    ?? "01:00:00:00"
                simulatorSnapshots[channel] = Self.makeSimulatorSnapshot(for: spec, referenceTimecode: reference)
            }

        case .offline:
            let channel = simulatorSnapshots["D"] != nil ? "D" : sorted.last
            if let channel { simulatorSnapshots.removeValue(forKey: channel) }
        }
    }

    // MARK: Helpers

    private static func formatKey(_ value: String) -> String {
        value.uppercased().split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init).sorted().joined(separator: " ")
    }

    private static func addSeconds(_ seconds: Int, to timecode: String) -> String {
        let parts = timecode.split(whereSeparator: { ":;；".contains($0) })
        guard parts.count >= 4,
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              let second = Int(parts[2]), let frame = Int(parts[3])
        else { return timecode }
        let total = (hour * 3600 + minute * 60 + second + max(0, seconds)) % 86_400
        return String(format: "%02d:%02d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60, frame)
    }
}
