import Foundation

/// Pure, local rule evaluation. Nothing in this file performs network I/O.
///
/// The reducer owns baseline mutation so callers (and tests) can treat a
/// confirmed reading as a single transaction:
///
///     let events = RuleEvaluator.consume(project: &project, reading: snapshots)
///
/// The first valid reading establishes a silent baseline. Every later reading
/// is compared with that baseline; only a real local rule hit becomes an event.
public enum RuleEvaluator {

    public static func consume(
        project: inout Project,
        reading: [CameraSnapshot],
        now: Date = Date()
    ) -> [DetectionEvent] {
        // Ignore disabled/removed cameras and duplicate channels. A duplicate is
        // resolved deterministically in favour of the last OCR reading.
        var byChannel: [String: CameraSnapshot] = [:]
        for original in reading where !project.ignoredChannels.contains(original.channel) {
            var snapshot = original
            // Presence in a confirmed reading is the source of truth for
            // "online", even if a caller carried an old offline flag forward.
            snapshot.online = true
            byChannel[snapshot.channel] = snapshot
        }
        let observed = Set(byChannel.keys)
        let present = byChannel.values.sorted { $0.channel < $1.channel }
        var events: [DetectionEvent] = []
        let timecodeConsensus = buildTimecodeConsensus(
            snapshots: present,
            rules: project.rules
        )

        if !project.baselineEstablished {
            establishBaseline(project: &project, present: present, observed: observed, now: now)
            return []
        }

        // 1. Previously unseen channels. A new camera event fires once per
        //    channel; the channel is remembered so OCR noise cannot re-alert it.
        let unknown = present.filter {
            !project.knownChannels.contains($0.channel) &&
            !project.ignoredChannels.contains($0.channel) &&
            project.spec(for: $0.channel) == nil
        }
        for snapshot in unknown {
            let newCameraRules = project.rules.filter {
                $0.enabled && $0.kind == .newCamera && ruleApplies($0, to: snapshot.channel)
            }
            for rule in newCameraRules {
                events.append(
                    DetectionEvent(
                        createdAt: now,
                        ruleID: rule.id,
                        ruleKind: .newCamera,
                        ruleName: rule.name,
                        severity: rule.severity,
                        channel: snapshot.channel,
                        title: "\(snapshot.channel) 机新接入",
                        message: "出现此前未记录的机位通道 \(snapshot.channel)。",
                        previousValue: nil,
                        currentValue: snapshot.fileLabel
                    )
                )
            }
            project.knownChannels.insert(snapshot.channel)
            if project.autoDiscoverNewCameras && project.spec(for: snapshot.channel) == nil {
                var spec = Project.makeCameraSpec(for: snapshot.channel, index: project.cameraSpecs.count)
                spec.notes = "由新机位规则自动收录"
                project.cameraSpecs.append(spec)
            }
        }

        // 2. Evaluate cameras that are present in this confirmed reading.
        for original in present {
            let channel = original.channel
            guard let spec = project.spec(for: channel) else {
                // Unknown channels with auto-discovery disabled are still
                // remembered (above) but are intentionally not enrolled.
                continue
            }
            var snapshot = original
            snapshot.name = spec.name
            project.knownChannels.insert(channel)

            guard var baseline = project.baselines[channel] else {
                // A camera was added by hand. Its first confirmed reading is a
                // silent baseline, exactly like the initial project baseline.
                project.snapshots[channel] = snapshot
                project.baselines[channel] = baseline(for: snapshot, now: now)
                continue
            }

            let rollChanged =
                baseline.lastRoll != nil &&
                snapshot.roll != nil &&
                baseline.lastRoll != snapshot.roll
            if rollChanged {
                // A new roll is a new card, not a sudden card-time deficit.
                baseline.lastRemainingNotifiedMin = snapshot.remainingMinutes
                baseline.lastSeenRemainingMin = snapshot.remainingMinutes
                baseline.ltcLossLatched = false
                baseline.mismatchLatched = false
            } else if
                let previous = baseline.lastSeenRemainingMin,
                let current = snapshot.remainingMinutes,
                current > previous + 1
            {
                // Card media was swapped without an OCR-visible roll change.
                // A rise is never an alert; silently re-anchor the ladder.
                baseline.lastRemainingNotifiedMin = current
                baseline.lastSeenRemainingMin = current
            }
            if baseline.lastRemainingNotifiedMin == nil {
                baseline.lastRemainingNotifiedMin = snapshot.remainingMinutes
            }
            if baseline.lastSeenRemainingMin == nil {
                baseline.lastSeenRemainingMin = snapshot.remainingMinutes
            }

            for rule in project.rules where rule.enabled && ruleApplies(rule, to: channel) {
                if let event = evaluate(
                    rule: rule,
                    snapshot: snapshot,
                    baseline: &baseline,
                    cooldowns: &project.ruleCooldowns,
                    latches: &project.ruleLatches,
                    timecodeConsensus: timecodeConsensus,
                    now: now
                ) {
                    events.append(event)
                }
            }

            // Keep the reference points fresh whether or not a rule fired.
            baseline.lastSeenRemainingMin = snapshot.remainingMinutes
            baseline.lastRoll = snapshot.roll ?? baseline.lastRoll
            baseline.lastFPS = snapshot.frameRate
            baseline.lastFormatKey = snapshot.formatKey ?? snapshot.format?.uppercased()
            baseline.lastFormat = snapshot.format
            baseline.lastTimecodeSeconds = Timecode.seconds(from: snapshot.timecode)
            baseline.lastTimecode = snapshot.timecode
            baseline.offlineCount = 0
            baseline.lastSeenAt = now
            baseline.mismatchLatched = snapshot.timecodeMismatch
            baseline.ltcLossLatched = isTimecodeLoss(snapshot)

            project.baselines[channel] = baseline
            project.snapshots[channel] = snapshot
        }

        // 3. Known roster cameras that are absent. Only cameras that were seen
        //    before (and therefore have a baseline) can go offline.
        for spec in project.sortedSpecs {
            let channel = spec.channel
            guard
                !observed.contains(channel),
                !project.ignoredChannels.contains(channel),
                var baseline = project.baselines[channel]
            else { continue }

            baseline.offlineCount += 1
            project.baselines[channel] = baseline
            if var old = project.snapshots[channel] {
                old.online = false
                project.snapshots[channel] = old
            }
            for rule in project.rules where rule.enabled && rule.kind == .cameraOffline && ruleApplies(rule, to: channel) {
                let threshold = max(1, Int(rule.threshold.rounded()))
                guard baseline.offlineCount == threshold else { continue }
                events.append(
                    DetectionEvent(
                        createdAt: now,
                        ruleID: rule.id,
                        ruleKind: .cameraOffline,
                        ruleName: rule.name,
                        severity: rule.severity,
                        channel: channel,
                        title: "\(channel) 机离线",
                        message: "连续 \(baseline.offlineCount) 次有效采样未发现该机位。",
                        previousValue: "在线",
                        currentValue: "离线"
                    )
                )
            }
        }

        if !events.isEmpty {
            append(events: events, to: &project)
        }
        project.updatedAt = now
        return events
    }

    // MARK: - Baseline

    private static func baseline(for snapshot: CameraSnapshot, now: Date) -> CameraBaseline {
        CameraBaseline(
            lastRemainingNotifiedMin: snapshot.remainingMinutes,
            lastSeenRemainingMin: snapshot.remainingMinutes,
            lastRoll: snapshot.roll,
            lastFPS: snapshot.frameRate,
            lastFormatKey: snapshot.formatKey ?? snapshot.format?.uppercased(),
            lastFormat: snapshot.format,
            lastTimecodeSeconds: Timecode.seconds(from: snapshot.timecode),
            lastTimecode: snapshot.timecode,
            ltcLossLatched: isTimecodeLoss(snapshot),
            mismatchLatched: snapshot.timecodeMismatch,
            offlineCount: 0,
            lastSeenAt: now
        )
    }

    private static func establishBaseline(
        project: inout Project,
        present: [CameraSnapshot],
        observed: Set<String>,
        now: Date
    ) {
        // On first start, build the roster from what is visible. Manual
        // auto-discovery only governs channels that appear *after* this point.
        for var snapshot in present {
            if let index = project.cameraSpecs.firstIndex(where: { $0.channel == snapshot.channel }) {
                snapshot.name = project.cameraSpecs[index].name
            } else if project.autoDiscoverNewCameras {
                let spec = Project.makeCameraSpec(for: snapshot.channel, index: project.cameraSpecs.count)
                project.cameraSpecs.append(spec)
                snapshot.name = spec.name
            } else {
                project.knownChannels.insert(snapshot.channel)
            }
            project.knownChannels.insert(snapshot.channel)
            project.snapshots[snapshot.channel] = snapshot
            project.baselines[snapshot.channel] = baseline(for: snapshot, now: now)
        }
        for spec in project.cameraSpecs where !observed.contains(spec.channel) {
            project.knownChannels.insert(spec.channel)
            if var old = project.snapshots[spec.channel] {
                old.online = false
                project.snapshots[spec.channel] = old
            }
        }
        project.baselineEstablished = true
        project.updatedAt = now
        if project.timeline.last?.title != "基线已建立" {
            project.timeline.append(
                TimelineEntry(
                    date: now,
                    type: .system,
                    title: "基线已建立",
                    subtitle: "\(present.count) 个机位已进入本地监听 · 不调用模型"
                )
            )
        }
    }

    // MARK: - Individual rules

    private static func evaluate(
        rule: WatchRule,
        snapshot: CameraSnapshot,
        baseline: inout CameraBaseline,
        cooldowns: inout [String: Date],
        latches: inout [String: Bool],
        timecodeConsensus: [TimecodeConsensusKey: [String: TimecodeOutlier]],
        now: Date
    ) -> DetectionEvent? {
        let channel = snapshot.channel
        let event: DetectionEvent?

        switch rule.kind {
        case .cardDrop:
            let step = max(1, Int(rule.threshold.rounded()))
            guard
                let current = snapshot.remainingMinutes,
                let notified = baseline.lastRemainingNotifiedMin,
                current <= notified - step
            else { return nil }
            let previous = TimeFormat.card(notified)
            event = DetectionEvent(
                createdAt: now,
                ruleID: rule.id,
                ruleKind: .cardDrop,
                ruleName: rule.name,
                severity: rule.severity,
                channel: channel,
                title: "\(channel) 机存储卡时长递减",
                message: "存储卡剩余时长 \(previous) → \(TimeFormat.card(current))，下降 \(notified - current) 分钟。",
                previousValue: previous,
                currentValue: TimeFormat.card(current),
                details: "每下降 \(step) 分钟汇报一档；当前档位已更新。"
            )
            baseline.lastRemainingNotifiedMin = current

        case .lowCard:
            guard
                let current = snapshot.remainingMinutes,
                Double(current) < rule.threshold,
                cooldownAllows(rule: rule, channel: channel, cooldowns: cooldowns, now: now)
            else { return nil }
            event = DetectionEvent(
                createdAt: now,
                ruleID: rule.id,
                ruleKind: .lowCard,
                ruleName: rule.name,
                severity: rule.severity,
                channel: channel,
                title: "\(channel) 机存储卡余量偏低",
                message: "剩余 \(TimeFormat.card(current))，低于告警线 \(Int(rule.threshold.rounded())) 分钟。",
                previousValue: nil,
                currentValue: TimeFormat.card(current),
                details: "持续低于阈值时，冷却 \(Int(rule.cooldownSeconds)) 秒后可再次提醒。"
            )
            cooldowns[cooldownKey(rule: rule, channel: channel)] = now

        case .fpsChange:
            guard
                let previous = baseline.lastFPS,
                let current = snapshot.frameRate,
                abs(current - previous) > max(0, rule.threshold)
            else { return nil }
            event = DetectionEvent(
                createdAt: now,
                ruleID: rule.id,
                ruleKind: .fpsChange,
                ruleName: rule.name,
                severity: rule.severity,
                channel: channel,
                title: "\(channel) 机帧率变化",
                message: "帧率 \(String(format: "%.3f", previous)) → \(String(format: "%.3f", current)) fps，超过容差 \(String(format: "%.3f", rule.threshold))。",
                previousValue: String(format: "%.3f", previous),
                currentValue: String(format: "%.3f", current),
                details: "请核对摄影机项目帧率与 QTAKE 显示是否一致。"
            )

        case .formatChange:
            let previousKey = baseline.lastFormatKey
            let currentKey = snapshot.formatKey ?? snapshot.format?.uppercased()
            guard
                let previousKey, let currentKey,
                !previousKey.isEmpty, !currentKey.isEmpty,
                previousKey != currentKey
            else { return nil }
            let previous = baseline.lastFormat ?? previousKey
            let current = snapshot.format ?? currentKey
            guard previous != current else { return nil }
            event = DetectionEvent(
                createdAt: now,
                ruleID: rule.id,
                ruleKind: .formatChange,
                ruleName: rule.name,
                severity: rule.severity,
                channel: channel,
                title: "\(channel) 机拍摄格式变化",
                message: "拍摄格式 \(previous) → \(current)。",
                previousValue: previous,
                currentValue: current,
                details: "格式签名按去除空格、排序后的 OCR 令牌比较，避免顺序差异造成误报。"
            )

        case .timecodeLoss:
            let key = latchKey(rule: rule, channel: channel)
            let outlier = timecodeConsensus[TimecodeConsensusKey(threshold: 2, forLossRule: true)]?[channel]
            let colorAbnormal = snapshot.timecodeInk.isAbnormal || snapshot.timecodeLabelInk.isAbnormal
            let currentLoss = colorAbnormal && outlier != nil
            let wasLatched = latches[key] ?? false
            latches[key] = currentLoss
            guard currentLoss, !wasLatched, let outlier else { return nil }
            let reference = "，多数派参考 \(outlier.referenceTimecode)"
            event = DetectionEvent(
                createdAt: now,
                ruleID: rule.id,
                ruleKind: .timecodeLoss,
                ruleName: rule.name,
                severity: rule.severity,
                channel: channel,
                title: "\(channel) 机时间码 LTC 信号丢失",
                message: "时间码颜色异常，且机位时间码偏离多数派 \(outlier.deltaSeconds) 秒\(reference) · 双验证成立。",
                previousValue: "正常（白）",
                currentValue: "LTC信号丢失（橙）",
                details: "证据一：时间码标签/数字为橙黄色；证据二：与多数派交叉对比相差 \(outlier.deltaSeconds) 秒。两项同时成立才触发。"
            )

        case .timecodeMismatch:
            let key = latchKey(rule: rule, channel: channel)
            let threshold = max(0, rule.threshold)
            let outlier = timecodeConsensus[TimecodeConsensusKey(threshold: threshold, forLossRule: false)]?[channel]
            let currentMismatch = outlier != nil
            let wasLatched = latches[key] ?? false
            latches[key] = currentMismatch
            guard currentMismatch, !wasLatched, let outlier else { return nil }
            let reference = outlier.referenceTimecode
            event = DetectionEvent(
                createdAt: now,
                ruleID: rule.id,
                ruleKind: .timecodeMismatch,
                ruleName: rule.name,
                severity: rule.severity,
                channel: channel,
                title: "\(channel) 机时间码偏离多数派",
                message: "当前 \(snapshot.timecodeOrDash)，多数派参考 \(reference)，差值 \(outlier.deltaSeconds) 秒，超过 \(String(format: "%.1f", rule.threshold)) 秒。",
                previousValue: reference,
                currentValue: snapshot.timecodeOrDash,
                details: "多机位时间码交叉对比，帧位不参与比较。"
            )

        case .cameraOffline, .newCamera, .sourceUnavailable:
            // Offline and new-camera events are produced by the reducer's
            // roster passes. They still live here in RuleKind for uniform UI.
            event = nil
        }

        return event
    }

    // MARK: - Helpers

    public static func isTimecodeLoss(_ snapshot: CameraSnapshot) -> Bool {
        let colorAbnormal = snapshot.timecodeInk.isAbnormal || snapshot.timecodeLabelInk.isAbnormal
        return colorAbnormal && snapshot.timecodeMismatch
    }

    private static func ruleApplies(_ rule: WatchRule, to channel: String) -> Bool {
        guard let scope = rule.scopeChannel, !scope.isEmpty else { return true }
        return scope.uppercased() == channel.uppercased()
    }

    private static func cooldownKey(rule: WatchRule, channel: String) -> String {
        "\(rule.id.uuidString)|\(channel.uppercased())"
    }

    private static func cooldownAllows(
        rule: WatchRule,
        channel: String,
        cooldowns: [String: Date],
        now: Date
    ) -> Bool {
        guard rule.cooldownSeconds > 0 else { return true }
        guard let last = cooldowns[cooldownKey(rule: rule, channel: channel)] else { return true }
        return now.timeIntervalSince(last) >= rule.cooldownSeconds
    }

    private static func latchKey(rule: WatchRule, channel: String) -> String {
        "\(rule.id.uuidString)|\(channel.uppercased())"
    }

    // MARK: - Multi-camera timecode consensus

    private struct TimecodeConsensusKey: Hashable {
        let threshold: Double
        let forLossRule: Bool
    }

    private struct TimecodeOutlier {
        let referenceTimecode: String
        let deltaSeconds: Int
    }

    private struct CameraTimecodeValue {
        let channel: String
        let seconds: Int
        let timecode: String
    }

    /// Build one strict-majority consensus for every relevant timecode rule
    /// threshold. This is the only cross-camera comparison, and it runs locally.
    private static func buildTimecodeConsensus(
        snapshots: [CameraSnapshot],
        rules: [WatchRule]
    ) -> [TimecodeConsensusKey: [String: TimecodeOutlier]] {
        let values: [CameraTimecodeValue] = snapshots.compactMap { snapshot in
            guard let seconds = Timecode.seconds(from: snapshot.timecode), let timecode = snapshot.timecode else {
                return nil
            }
            return CameraTimecodeValue(channel: snapshot.channel, seconds: seconds, timecode: timecode)
        }
        guard values.count >= 3 else { return [:] }

        var keys: Set<TimecodeConsensusKey> = []
        for rule in rules where rule.enabled {
            guard rule.kind == .timecodeMismatch || rule.kind == .timecodeLoss else { continue }
            let threshold: Double
            if rule.kind == .timecodeLoss {
                threshold = 2
                keys.insert(TimecodeConsensusKey(threshold: threshold, forLossRule: true))
            } else {
                threshold = max(0, rule.threshold)
                keys.insert(TimecodeConsensusKey(threshold: threshold, forLossRule: false))
            }
        }

        var result: [TimecodeConsensusKey: [String: TimecodeOutlier]] = [:]
        for key in keys {
            let tolerance = Int(floor(key.threshold))
            func circularDistance(_ lhs: Int, _ rhs: Int) -> Int {
                let direct = abs(lhs - rhs)
                return min(direct, 86_400 - direct)
            }
            let clusters: [Set<String>] = values.map { value in
                let members = values.filter {
                    circularDistance(value.seconds, $0.seconds) <= tolerance
                }.map(\.channel)
                return Set(members)
            }
            let distinct = Set(clusters.map { $0.sorted().joined(separator: ",") })
            guard let largest = distinct.max(by: { $0.count < $1.count }) else { continue }
            let largestMembers = Set(largest.split(separator: ",").map(String.init))
            let tied = distinct.filter { $0.count == largest.count }.count
            guard largestMembers.count >= 2, tied == 1 else { continue }
            let reference = values
                .filter { largestMembers.contains($0.channel) }
                .sorted { $0.channel < $1.channel }
                .first
            guard let reference else { continue }
            var outliers: [String: TimecodeOutlier] = [:]
            for value in values where !largestMembers.contains(value.channel) {
                outliers[value.channel] = TimecodeOutlier(
                    referenceTimecode: reference.timecode,
                    deltaSeconds: circularDistance(value.seconds, reference.seconds)
                )
            }
            result[key] = outliers
        }
        return result
    }

    private static func append(events: [DetectionEvent], to project: inout Project) {
        project.events.append(contentsOf: events)
        for event in events {
            project.timeline.append(
                TimelineEntry(
                    date: event.createdAt,
                    type: .event,
                    title: event.title,
                    subtitle: event.message,
                    severity: event.severity,
                    channel: event.channel
                )
            )
        }
        // Keep local history bounded; reports remain the durable evidence.
        if project.events.count > 500 {
            project.events = Array(project.events.suffix(500))
        }
        if project.timeline.count > 250 {
            project.timeline = Array(project.timeline.suffix(250))
        }
    }
}

public enum Timecode {
    /// Seconds component used for multi-camera comparison. Frame digits and
    /// the drop-frame separator are intentionally ignored.
    public static func seconds(from value: String?) -> Int? {
        guard let value else { return nil }
        let parts = value.split(whereSeparator: { ":;；".contains($0) })
        guard parts.count >= 3,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              let second = Int(parts[2]),
              (0..<24).contains(hour),
              (0..<60).contains(minute),
              (0..<60).contains(second)
        else { return nil }
        return hour * 3600 + minute * 60 + second
    }

    public static func delta(from reference: String?, to value: String?) -> Int? {
        guard let lhs = seconds(from: reference), let rhs = seconds(from: value) else { return nil }
        let raw = abs(lhs - rhs)
        return min(raw, 86_400 - raw)
    }
}

public enum TimeFormat {
    public static func card(_ minutes: Int) -> String {
        let safe = max(0, minutes)
        return String(format: "%d:%02d", safe / 60, safe % 60)
    }

    public static func clock(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.calendar = calendar
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    public static func shortDateTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM/dd HH:mm"
        return formatter.string(from: date)
    }

    public static func relative(_ date: Date, now: Date = Date()) -> String {
        let interval = max(0, now.timeIntervalSince(date))
        if interval < 60 { return "刚刚" }
        if interval < 3600 { return "\(Int(interval / 60)) 分钟前" }
        if interval < 86_400 { return "\(Int(interval / 3600)) 小时前" }
        return "\(Int(interval / 86_400)) 天前"
    }
}
