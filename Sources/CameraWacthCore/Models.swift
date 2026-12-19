import Foundation

// MARK: - Severity

public enum Severity: String, Codable, CaseIterable, Identifiable, Comparable, Sendable {
    case info
    case warning
    case critical

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .info: return "信息"
        case .warning: return "注意"
        case .critical: return "紧急"
        }
    }

    public var symbol: String {
        switch self {
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .critical: return "exclamationmark.octagon.fill"
        }
    }

    public var rank: Int {
        switch self {
        case .info: return 0
        case .warning: return 1
        case .critical: return 2
        }
    }

    public static func < (lhs: Severity, rhs: Severity) -> Bool {
        lhs.rank < rhs.rank
    }
}

// MARK: - Rule vocabulary

public enum RuleKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case cardDrop
    case lowCard
    case timecodeLoss
    case timecodeMismatch
    case fpsChange
    case formatChange
    case cameraOffline
    case newCamera
    case sourceUnavailable

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cardDrop: return "存储卡时长递减"
        case .lowCard: return "存储卡余量告警"
        case .timecodeLoss: return "LTC 信号丢失 · 双验证"
        case .timecodeMismatch: return "多机位时间码偏差"
        case .fpsChange: return "帧率变化"
        case .formatChange: return "拍摄格式变化"
        case .cameraOffline: return "机位离线"
        case .newCamera: return "新机位接入"
        case .sourceUnavailable: return "监看源中断"
        }
    }

    public var explanation: String {
        switch self {
        case .cardDrop:
            return "同一条素材的存储卡剩余时长每下降一个设定档位，触发一次本地事件。"
        case .lowCard:
            return "存储卡剩余时长低于阈值时提醒；持续低于阈值时按冷却时间抑制重复汇报。"
        case .timecodeLoss:
            return "沿用 QTAKE Monitor Watch 1209 的双验证：时间码标签/数字出现橙黄色，并且该机位偏离多机位多数派时间码。"
        case .timecodeMismatch:
            return "至少三台机位可读时间码时，找出与严格多数派相差超过阈值的机位。"
        case .fpsChange:
            return "与上一次已确认读数的帧率比较，差值超过容差即触发。"
        case .formatChange:
            return "与上一次已确认读数的拍摄格式签名比较，变化即触发。"
        case .cameraOffline:
            return "已被监看的机位连续若干次有效采样缺席时触发；恢复后自动解除。"
        case .newCamera:
            return "出现从未被记录的通道时触发；可按设置自动纳入机位表。"
        case .sourceUnavailable:
            return "系统事件：QTAKE 窗口或 OCR 连续失败达到上限。此规则始终由系统维护。"
        }
    }

    public var symbol: String {
        switch self {
        case .cardDrop: return "externaldrive.fill.badge.minus"
        case .lowCard: return "externaldrive.fill.badge.exclamationmark"
        case .timecodeLoss: return "waveform.badge.exclamationmark"
        case .timecodeMismatch: return "arrow.left.arrow.right.circle.fill"
        case .fpsChange: return "speedometer"
        case .formatChange: return "camera.aperture"
        case .cameraOffline: return "wifi.slash"
        case .newCamera: return "plus.viewfinder"
        case .sourceUnavailable: return "bolt.horizontal.circle.fill"
        }
    }

    public var defaultThreshold: Double {
        switch self {
        case .cardDrop: return 10
        case .lowCard: return 15
        case .timecodeLoss: return 0
        case .timecodeMismatch: return 2
        case .fpsChange: return 0.001
        case .formatChange: return 0
        case .cameraOffline: return 2
        case .newCamera: return 0
        case .sourceUnavailable: return 10
        }
    }

    public var thresholdUnit: String {
        switch self {
        case .cardDrop, .lowCard: return "分钟"
        case .timecodeMismatch: return "秒"
        case .fpsChange: return "fps 容差"
        case .cameraOffline, .sourceUnavailable: return "次"
        default: return ""
        }
    }

    public var supportsThreshold: Bool {
        switch self {
        case .cardDrop, .lowCard, .timecodeMismatch, .fpsChange, .cameraOffline: return true
        default: return false
        }
    }

    public var defaultSeverity: Severity {
        switch self {
        case .timecodeLoss, .timecodeMismatch, .lowCard, .cameraOffline, .sourceUnavailable: return .critical
        case .cardDrop, .fpsChange, .formatChange: return .warning
        case .newCamera: return .info
        }
    }

    public var defaultCooldown: TimeInterval {
        switch self {
        case .lowCard: return 600
        default: return 0
        }
    }

    public var isUserConfigurable: Bool {
        self != .sourceUnavailable
    }

    public var summaryLine: String {
        switch self {
        case .cardDrop: return "每下降 10 分钟"
        case .lowCard: return "低于 15 分钟"
        case .timecodeLoss: return "颜色异常 + 多数派偏差"
        case .timecodeMismatch: return "偏差 > 2 秒"
        case .fpsChange: return "容差 0.001 fps"
        case .formatChange: return "格式签名变化"
        case .cameraOffline: return "连续 2 次缺席"
        case .newCamera: return "出现未知通道"
        case .sourceUnavailable: return "连续 10 次失败"
        }
    }
}

// MARK: - Rule

public struct WatchRule: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var kind: RuleKind
    public var name: String
    public var enabled: Bool
    public var threshold: Double
    public var severity: Severity
    public var cooldownSeconds: TimeInterval
    public var scopeChannel: String?
    public var isBuiltIn: Bool

    public init(
        id: UUID = UUID(),
        kind: RuleKind,
        name: String? = nil,
        enabled: Bool = true,
        threshold: Double? = nil,
        severity: Severity? = nil,
        cooldownSeconds: TimeInterval? = nil,
        scopeChannel: String? = nil,
        isBuiltIn: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.name = name ?? kind.title
        self.enabled = enabled
        self.threshold = threshold ?? kind.defaultThreshold
        self.severity = severity ?? kind.defaultSeverity
        self.cooldownSeconds = cooldownSeconds ?? kind.defaultCooldown
        self.scopeChannel = scopeChannel
        self.isBuiltIn = isBuiltIn
    }

    public var thresholdText: String {
        guard kind.supportsThreshold else { return kind.summaryLine }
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
}

public extension WatchRule {
    static func defaults() -> [WatchRule] {
        [
            WatchRule(kind: .cardDrop, name: "存储卡时长递减 · 每 10 分钟", threshold: 10, severity: .warning),
            WatchRule(kind: .lowCard, name: "存储卡余量 · 低于 15 分钟", threshold: 15, severity: .critical, cooldownSeconds: 600),
            WatchRule(kind: .timecodeLoss, name: "LTC 信号丢失 · 颜色 + 多数派", severity: .critical),
            WatchRule(kind: .timecodeMismatch, name: "多机位时间码偏差", threshold: 2, severity: .critical),
            WatchRule(kind: .fpsChange, name: "帧率变动", threshold: 0.001, severity: .warning),
            WatchRule(kind: .formatChange, name: "拍摄格式变动", severity: .warning),
            WatchRule(kind: .cameraOffline, name: "机位离线", threshold: 2, severity: .critical),
            WatchRule(kind: .newCamera, name: "新机位接入", severity: .info)
        ]
    }
}

// MARK: - Camera roster

public struct CameraSpec: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var channel: String
    public var name: String
    public var cameraModel: String
    public var expectedFPS: Double?
    public var expectedFormat: String?
    public var notes: String
    public var accentHex: String

    public init(
        id: UUID = UUID(),
        channel: String,
        name: String,
        cameraModel: String = "",
        expectedFPS: Double? = nil,
        expectedFormat: String? = nil,
        notes: String = "",
        accentHex: String? = nil
    ) {
        let normalized = channel.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.id = id
        self.channel = normalized
        self.name = name
        self.cameraModel = cameraModel
        self.expectedFPS = expectedFPS
        self.expectedFormat = expectedFormat
        self.notes = notes
        self.accentHex = accentHex ?? CameraSpec.paletteColor(for: normalized)
    }

    public static let palette = [
        "F5BD59", "5CD8D0", "B2A2FF", "FF8C7A",
        "83DEAA", "73B9FF", "FFD08A", "DDA0FF"
    ]

    public static func paletteColor(for channel: String) -> String {
        let scalar = channel.uppercased().unicodeScalars.first?.value ?? 65
        let index = Int(scalar % 26) % palette.count
        return palette[index]
    }
}

// MARK: - Reading

public enum TimecodeInk: String, Codable, Sendable {
    case white
    case yellow
    case other
    case unknown

    public init(ocrValue: String?) {
        switch (ocrValue ?? "").lowercased() {
        case "white": self = .white
        case "yellow": self = .yellow
        case "other": self = .other
        default: self = .unknown
        }
    }

    public var label: String {
        switch self {
        case .white: return "正常（白）"
        case .yellow: return "LTC信号丢失（橙）"
        case .other: return "颜色异常"
        case .unknown: return "不可读"
        }
    }

    public var isAbnormal: Bool {
        self == .yellow || self == .other
    }
}

public struct CameraSnapshot: Codable, Equatable, Identifiable, Sendable {
    public var channel: String
    public var name: String
    public var roll: String?
    public var clip: String?
    public var status: String?
    public var remainingMinutes: Int?
    public var timecode: String?
    public var frameRate: Double?
    public var format: String?
    public var formatKey: String?
    public var timecodeInk: TimecodeInk
    public var timecodeLabelInk: TimecodeInk
    public var timecodeMismatch: Bool
    public var timecodeReference: String?
    public var powerVolts: Double?
    public var observedAt: Date
    public var online: Bool
    public var source: MonitorSource

    public var id: String { channel }

    public init(
        channel: String,
        name: String,
        roll: String? = nil,
        clip: String? = nil,
        status: String? = nil,
        remainingMinutes: Int? = nil,
        timecode: String? = nil,
        frameRate: Double? = nil,
        format: String? = nil,
        formatKey: String? = nil,
        timecodeInk: TimecodeInk = .unknown,
        timecodeLabelInk: TimecodeInk = .unknown,
        timecodeMismatch: Bool = false,
        timecodeReference: String? = nil,
        powerVolts: Double? = nil,
        observedAt: Date = Date(),
        online: Bool = true,
        source: MonitorSource = .simulator
    ) {
        self.channel = channel
        self.name = name
        self.roll = roll
        self.clip = clip
        self.status = status
        self.remainingMinutes = remainingMinutes
        self.timecode = timecode
        self.frameRate = frameRate
        self.format = format
        self.formatKey = formatKey
        self.timecodeInk = timecodeInk
        self.timecodeLabelInk = timecodeLabelInk
        self.timecodeMismatch = timecodeMismatch
        self.timecodeReference = timecodeReference
        self.powerVolts = powerVolts
        self.observedAt = observedAt
        self.online = online
        self.source = source
    }

    public var fileLabel: String {
        let left = (roll ?? "").replacingOccurrences(of: "_", with: "")
        let right = clip ?? ""
        let merged = left + right
        return merged.isEmpty ? "—" : merged
    }

    public var remainingText: String {
        guard let remainingMinutes else { return "—" }
        return String(format: "%d:%02d", remainingMinutes / 60, remainingMinutes % 60)
    }

    public var timecodeOrDash: String { timecode ?? "—:—:—:—" }

    public var formattedFPS: String {
        guard let frameRate else { return "—" }
        return String(format: "%.3f", frameRate)
    }

    public var isRecording: Bool {
        guard let status = status?.uppercased() else { return false }
        return ["录制", "记录", "REC", "PLAY"].contains { status.contains($0) }
    }

    public var statusLabel: String {
        if !online { return "离线" }
        if isRecording { return "录制中" }
        return "待机"
    }

    public var timecodeColorLabel: String {
        if timecodeLabelInk == .yellow || timecodeInk == .yellow {
            return TimecodeInk.yellow.label
        }
        if timecodeLabelInk == .unknown && timecodeInk == .unknown {
            return "—"
        }
        return TimecodeInk.white.label
    }

    /// The confirmation signature deliberately excludes ticking timecode digits
    /// and the observation timestamp. It contains only fields whose change
    /// should survive a two-poll stability gate.
    public var stableSignature: String {
        let fps = frameRate.map { String(format: "%.3f", $0) } ?? "-"
        return [
            channel, online ? "online" : "offline", roll ?? "-", clip ?? "-",
            status ?? "-", remainingMinutes.map(String.init) ?? "-", fps,
            formatKey ?? "-", timecodeInk.rawValue, timecodeLabelInk.rawValue,
            timecodeMismatch ? "mismatch" : "sync"
        ].joined(separator: "|")
    }
}

// MARK: - Baseline

public struct CameraBaseline: Codable, Equatable, Sendable {
    public var lastRemainingNotifiedMin: Int?
    public var lastSeenRemainingMin: Int?
    public var lastRoll: String?
    public var lastFPS: Double?
    public var lastFormatKey: String?
    public var lastFormat: String?
    public var lastTimecodeSeconds: Int?
    public var lastTimecode: String?
    public var ltcLossLatched: Bool
    public var mismatchLatched: Bool
    public var offlineCount: Int
    public var lastSeenAt: Date?

    public init(
        lastRemainingNotifiedMin: Int? = nil,
        lastSeenRemainingMin: Int? = nil,
        lastRoll: String? = nil,
        lastFPS: Double? = nil,
        lastFormatKey: String? = nil,
        lastFormat: String? = nil,
        lastTimecodeSeconds: Int? = nil,
        lastTimecode: String? = nil,
        ltcLossLatched: Bool = false,
        mismatchLatched: Bool = false,
        offlineCount: Int = 0,
        lastSeenAt: Date? = nil
    ) {
        self.lastRemainingNotifiedMin = lastRemainingNotifiedMin
        self.lastSeenRemainingMin = lastSeenRemainingMin
        self.lastRoll = lastRoll
        self.lastFPS = lastFPS
        self.lastFormatKey = lastFormatKey
        self.lastFormat = lastFormat
        self.lastTimecodeSeconds = lastTimecodeSeconds
        self.lastTimecode = lastTimecode
        self.ltcLossLatched = ltcLossLatched
        self.mismatchLatched = mismatchLatched
        self.offlineCount = offlineCount
        self.lastSeenAt = lastSeenAt
    }
}

// MARK: - Events

public struct DetectionEvent: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var createdAt: Date
    public var ruleID: UUID?
    public var ruleKind: RuleKind
    public var ruleName: String
    public var severity: Severity
    public var channel: String?
    public var title: String
    public var message: String
    public var previousValue: String?
    public var currentValue: String?
    public var details: String?
    public var reportID: UUID?

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        ruleID: UUID? = nil,
        ruleKind: RuleKind,
        ruleName: String,
        severity: Severity,
        channel: String? = nil,
        title: String,
        message: String,
        previousValue: String? = nil,
        currentValue: String? = nil,
        details: String? = nil,
        reportID: UUID? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.ruleID = ruleID
        self.ruleKind = ruleKind
        self.ruleName = ruleName
        self.severity = severity
        self.channel = channel
        self.title = title
        self.message = message
        self.previousValue = previousValue
        self.currentValue = currentValue
        self.details = details
        self.reportID = reportID
    }
}

// MARK: - Reports

public enum Granularity: String, Codable, CaseIterable, Identifiable, Sendable {
    case low
    case medium
    case high

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .low: return "低"
        case .medium: return "中"
        case .high: return "高"
        }
    }

    public var detail: String {
        switch self {
        case .low: return "短摘要 · 一条关键动作"
        case .medium: return "事件 + 相关机位 · 两三条建议"
        case .high: return "逐机位证据 · 完整核查清单"
        }
    }

    public var maxTokens: Int {
        switch self {
        case .low: return 550
        case .medium: return 1000
        case .high: return 1800
        }
    }
}

public enum ReportProvider: String, Codable, Sendable {
    case pending
    case deepSeek
    case localFallback

    public var label: String {
        switch self {
        case .pending: return "DeepSeek 生成中"
        case .deepSeek: return "DeepSeek"
        case .localFallback: return "本地简报"
        }
    }
}

public enum ReportStatus: String, Codable, Sendable {
    case generating
    case ready
    case failed
}

public struct ReportFinding: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var channel: String?
    public var title: String
    public var detail: String
    public var severity: Severity
    public var evidence: String?

    public init(
        id: UUID = UUID(),
        channel: String? = nil,
        title: String,
        detail: String,
        severity: Severity,
        evidence: String? = nil
    ) {
        self.id = id
        self.channel = channel
        self.title = title
        self.detail = detail
        self.severity = severity
        self.evidence = evidence
    }
}

public struct WatchReport: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var projectID: UUID
    public var createdAt: Date
    public var granularity: Granularity
    public var provider: ReportProvider
    public var status: ReportStatus
    public var title: String
    public var executiveSummary: String
    public var findings: [ReportFinding]
    public var recommendations: [String]
    public var eventIDs: [UUID]
    public var evidenceSnapshots: [CameraSnapshot]
    public var errorMessage: String?
    public var model: String?
    public var latencyMs: Int?
    public var imageFilename: String?
    public var isRead: Bool

    public init(
        id: UUID = UUID(),
        projectID: UUID,
        createdAt: Date = Date(),
        granularity: Granularity = .medium,
        provider: ReportProvider = .pending,
        status: ReportStatus = .generating,
        title: String,
        executiveSummary: String,
        findings: [ReportFinding] = [],
        recommendations: [String] = [],
        eventIDs: [UUID] = [],
        evidenceSnapshots: [CameraSnapshot] = [],
        errorMessage: String? = nil,
        model: String? = nil,
        latencyMs: Int? = nil,
        imageFilename: String? = nil,
        isRead: Bool = false
    ) {
        self.id = id
        self.projectID = projectID
        self.createdAt = createdAt
        self.granularity = granularity
        self.provider = provider
        self.status = status
        self.title = title
        self.executiveSummary = executiveSummary
        self.findings = findings
        self.recommendations = recommendations
        self.eventIDs = eventIDs
        self.evidenceSnapshots = evidenceSnapshots
        self.errorMessage = errorMessage
        self.model = model
        self.latencyMs = latencyMs
        self.imageFilename = imageFilename
        self.isRead = isRead
    }
}

// MARK: - Timeline

public enum TimelineEntryType: String, Codable, Sendable {
    case sample
    case event
    case report
    case system
}

public struct TimelineEntry: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var date: Date
    public var type: TimelineEntryType
    public var title: String
    public var subtitle: String
    public var severity: Severity?
    public var reportID: UUID?
    public var channel: String?

    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        type: TimelineEntryType,
        title: String,
        subtitle: String,
        severity: Severity? = nil,
        reportID: UUID? = nil,
        channel: String? = nil
    ) {
        self.id = id
        self.date = date
        self.type = type
        self.title = title
        self.subtitle = subtitle
        self.severity = severity
        self.reportID = reportID
        self.channel = channel
    }
}

// MARK: - Project

public struct Project: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var client: String
    public var notes: String
    public var createdAt: Date
    public var updatedAt: Date
    public var cameraSpecs: [CameraSpec]
    public var rules: [WatchRule]
    public var snapshots: [String: CameraSnapshot]
    public var baselines: [String: CameraBaseline]
    public var knownChannels: Set<String>
    public var ignoredChannels: Set<String>
    public var baselineEstablished: Bool
    public var autoDiscoverNewCameras: Bool
    public var events: [DetectionEvent]
    public var reports: [WatchReport]
    public var timeline: [TimelineEntry]
    public var ruleCooldowns: [String: Date]
    public var ruleLatches: [String: Bool]
    public var masterChannel: String?

    public init(
        id: UUID = UUID(),
        name: String,
        client: String = "",
        notes: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        cameraSpecs: [CameraSpec] = [],
        rules: [WatchRule] = WatchRule.defaults(),
        snapshots: [String: CameraSnapshot] = [:],
        baselines: [String: CameraBaseline] = [:],
        knownChannels: Set<String> = [],
        ignoredChannels: Set<String> = [],
        baselineEstablished: Bool = false,
        autoDiscoverNewCameras: Bool = true,
        events: [DetectionEvent] = [],
        reports: [WatchReport] = [],
        timeline: [TimelineEntry] = [],
        ruleCooldowns: [String: Date] = [:],
        ruleLatches: [String: Bool] = [:],
        masterChannel: String? = nil
    ) {
        self.id = id
        self.name = name
        self.client = client
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.cameraSpecs = cameraSpecs
        self.rules = rules
        self.snapshots = snapshots
        self.baselines = baselines
        self.knownChannels = knownChannels
        self.ignoredChannels = ignoredChannels
        self.baselineEstablished = baselineEstablished
        self.autoDiscoverNewCameras = autoDiscoverNewCameras
        self.events = events
        self.reports = reports
        self.timeline = timeline
        self.ruleCooldowns = ruleCooldowns
        self.ruleLatches = ruleLatches
        self.masterChannel = masterChannel
    }

    public var sortedSpecs: [CameraSpec] {
        cameraSpecs.sorted { lhs, rhs in
            if lhs.channel == rhs.channel { return lhs.name < rhs.name }
            return lhs.channel.localizedStandardCompare(rhs.channel) == .orderedAscending
        }
    }

    public var sortedSnapshots: [CameraSnapshot] {
        snapshots.values.sorted { lhs, rhs in
            lhs.channel.localizedStandardCompare(rhs.channel) == .orderedAscending
        }
    }

    public var enabledRules: [WatchRule] { rules.filter(\.enabled) }

    public var latestReport: WatchReport? {
        reports.max { $0.createdAt < $1.createdAt }
    }

    public var onlineCameraCount: Int {
        sortedSpecs.filter { snapshots[$0.channel]?.online == true }.count
    }

    public var masterSnapshot: CameraSnapshot? {
        if let masterChannel, let snapshot = snapshots[masterChannel] { return snapshot }
        return sortedSpecs.compactMap { snapshots[$0.channel] }.first
    }

    public func spec(for channel: String) -> CameraSpec? {
        cameraSpecs.first { $0.channel == channel }
    }

    public static func makeCameraSpec(for channel: String, index: Int = 0) -> CameraSpec {
        let normalized = channel.uppercased()
        let names = ["主机位", "侧机位", "特写机位", "手持机位", "游机", "备份机位", "空镜机位", "监看机位"]
        let name = "\(normalized) 机 · \(names[index % names.count])"
        return CameraSpec(
            channel: normalized,
            name: name,
            cameraModel: "待识别机型",
            expectedFPS: 24,
            expectedFormat: "4.6K RAW K445",
            notes: ""
        )
    }
}

// MARK: - Settings and application state

public struct AppSettings: Codable, Equatable, Sendable {
    public var monitorSource: MonitorSource
    public var pollInterval: Double
    public var confirmations: Int
    public var maxConsecutiveFailures: Int
    public var reportGranularity: Granularity
    public var deepSeekModel: String
    public var deepSeekBaseURL: String
    public var autoGenerateReports: Bool
    public var notificationsEnabled: Bool
    public var autoStartMonitoring: Bool
    public var shareStructuredDataOnly: Bool
    public var obsEnabled: Bool
    public var obsHost: String
    public var obsPort: Int
    public var yueliuReviewURL: String
    public var yueliuProjectName: String

    public init(
        monitorSource: MonitorSource = .qtake,
        pollInterval: Double = 5,
        confirmations: Int = 2,
        maxConsecutiveFailures: Int = 10,
        reportGranularity: Granularity = .medium,
        deepSeekModel: String = "deepseek-chat",
        deepSeekBaseURL: String = "https://api.deepseek.com",
        autoGenerateReports: Bool = true,
        notificationsEnabled: Bool = true,
        autoStartMonitoring: Bool = false,
        shareStructuredDataOnly: Bool = true,
        obsEnabled: Bool = false,
        obsHost: String = "127.0.0.1",
        obsPort: Int = 4455,
        yueliuReviewURL: String = "",
        yueliuProjectName: String = ""
    ) {
        self.monitorSource = monitorSource
        self.pollInterval = pollInterval
        self.confirmations = confirmations
        self.maxConsecutiveFailures = maxConsecutiveFailures
        self.reportGranularity = reportGranularity
        self.deepSeekModel = deepSeekModel
        self.deepSeekBaseURL = deepSeekBaseURL
        self.autoGenerateReports = autoGenerateReports
        self.notificationsEnabled = notificationsEnabled
        self.autoStartMonitoring = autoStartMonitoring
        self.shareStructuredDataOnly = shareStructuredDataOnly
        self.obsEnabled = obsEnabled
        self.obsHost = obsHost
        self.obsPort = obsPort
        self.yueliuReviewURL = yueliuReviewURL
        self.yueliuProjectName = yueliuProjectName
    }
}

public enum MonitorSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case qtake
    case simulator

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .qtake: return "QTAKE Monitor"
        case .simulator: return "模拟机位"
        }
    }

    public var detail: String {
        switch self {
        case .qtake: return "ScreenCaptureKit 抓取 QTAKE 四画面，本地 Vision OCR"
        case .simulator: return "内置可交互样例，用于演示规则与汇报链路"
        }
    }

    public var symbol: String {
        switch self {
        case .qtake: return "rectangle.inset.filled.and.person.filled"
        case .simulator: return "theatermasks.fill"
        }
    }
}

public struct AppState: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var projects: [Project]
    public var activeProjectID: UUID?
    public var settings: AppSettings

    public init(
        schemaVersion: Int = 1,
        projects: [Project],
        activeProjectID: UUID?,
        settings: AppSettings = AppSettings()
    ) {
        self.schemaVersion = schemaVersion
        self.projects = projects
        self.activeProjectID = activeProjectID
        self.settings = settings
    }

    public var activeProjectIndex: Int? {
        guard let activeProjectID else { return projects.indices.first }
        return projects.firstIndex { $0.id == activeProjectID }
    }

    public var activeProject: Project? {
        guard let index = activeProjectIndex else { return nil }
        return projects[index]
    }

    public static func seeded(now: Date = Date()) -> AppState {
        let project = Project.fixture(now: now)
        return AppState(projects: [project], activeProjectID: project.id)
    }
}

public extension Project {
    static func fixture(now: Date = Date()) -> Project {
        let specs: [CameraSpec] = [
            CameraSpec(channel: "A", name: "A 机 · 主机位", cameraModel: "ARRI ALEXA 35", expectedFPS: 24, expectedFormat: "4.6K RAW K445"),
            CameraSpec(channel: "B", name: "B 机 · 侧机位", cameraModel: "ARRI ALEXA 35", expectedFPS: 24, expectedFormat: "4.6K RAW K445"),
            CameraSpec(channel: "C", name: "C 机 · 特写机位", cameraModel: "ARRI ALEXA 35", expectedFPS: 24, expectedFormat: "4.6K RAW K445"),
            CameraSpec(channel: "D", name: "D 机 · 手持机位", cameraModel: "ARRI ALEXA 35", expectedFPS: 24, expectedFormat: "4.6K RAW K445")
        ]
        let values: [(String, String, String, Int, String, String)] = [
            ("A", "A0010", "C011", 40, "01:44:43:13", "待机"),
            ("B", "B0041", "C011", 31, "01:44:43:14", "待机"),
            ("C", "C0045", "C030", 18, "01:44:43:12", "待机"),
            ("D", "D0012", "C004", 52, "01:44:43:13", "待机")
        ]
        var snapshots: [String: CameraSnapshot] = [:]
        for (channel, roll, clip, remaining, timecode, status) in values {
            let spec = specs.first { $0.channel == channel }!
            snapshots[channel] = CameraSnapshot(
                channel: channel,
                name: spec.name,
                roll: roll,
                clip: clip,
                status: status,
                remainingMinutes: remaining,
                timecode: timecode,
                frameRate: 24.0,
                format: "4.6K RAW K445",
                formatKey: "4.6K K445 RAW",
                timecodeInk: .white,
                timecodeLabelInk: .white,
                observedAt: now,
                online: true,
                source: .simulator
            )
        }
        let project = Project(
            name: "示例项目 · 片场 A",
            client: "Camera Wacth",
            notes: "内置示例数据，可随时新建项目或在「机位」中手动增删。",
            createdAt: now.addingTimeInterval(-3600 * 3),
            updatedAt: now,
            cameraSpecs: specs,
            rules: WatchRule.defaults(),
            snapshots: snapshots,
            knownChannels: Set(specs.map(\.channel)),
            autoDiscoverNewCameras: true,
            timeline: [
                TimelineEntry(
                    date: now.addingTimeInterval(-3600 * 3),
                    type: .system,
                    title: "项目已创建",
                    subtitle: "4 个机位 · 8 条本地监听规则"
                )
            ],
            masterChannel: "A"
        )
        return project
    }
}
