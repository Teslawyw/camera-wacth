import Foundation
import Testing
@testable import CameraWacthCore

@Suite("Local rule engine")
struct RuleEvaluatorTests {
    @Test func firstReadingEstablishesSilentBaseline() {
        var project = TestFactory.project()
        let events = TestFactory.established(&project)
        #expect(events.isEmpty)
        #expect(project.baselineEstablished)
        #expect(project.baselines.count == 4)
        #expect(project.baselines["A"]?.lastRemainingNotifiedMin == 40)
        #expect(project.baselines["A"]?.lastFPS == 24)
        #expect(project.baselines["A"]?.lastFormatKey == "4.6K K445 RAW")
        #expect(!project.timeline.isEmpty)
    }

    @Test func cardDropFiresOnceAtEachTenMinuteStep() {
        var project = TestFactory.project()
        _ = TestFactory.established(&project)

        TestFactory.mutate(&project, channel: "A") { $0.remainingMinutes = 30 }
        let first = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project), now: TestFactory.baseDate.addingTimeInterval(30))
        let drop = first.first { $0.ruleKind == .cardDrop }
        #expect(first.filter { $0.ruleKind == .cardDrop }.count == 1)
        #expect(drop?.channel == "A")
        #expect(drop?.previousValue == "0:40")
        #expect(drop?.currentValue == "0:30")
        #expect(project.baselines["A"]?.lastRemainingNotifiedMin == 30)

        let repeated = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project), now: TestFactory.baseDate.addingTimeInterval(35))
        #expect(!repeated.contains { $0.ruleKind == .cardDrop })

        TestFactory.mutate(&project, channel: "A") { $0.remainingMinutes = 20 }
        let second = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project), now: TestFactory.baseDate.addingTimeInterval(60))
        #expect(second.filter { $0.ruleKind == .cardDrop }.count == 1)
        #expect(second.first { $0.ruleKind == .cardDrop }?.previousValue == "0:30")
    }

    @Test func cardRiseAndRollChangeSilentlyReanchor() {
        var project = TestFactory.project()
        _ = TestFactory.established(&project)

        // A new roll is a new card — not a 15-minute drop.
        TestFactory.mutate(&project, channel: "A") {
            $0.roll = "A0011"
            $0.remainingMinutes = 25
        }
        let rollEvents = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(!rollEvents.contains { $0.ruleKind == .cardDrop })
        #expect(project.baselines["A"]?.lastRemainingNotifiedMin == 25)

        // A confirmed rise with the same roll is also never an alert.
        TestFactory.mutate(&project, channel: "A") { $0.remainingMinutes = 55 }
        let riseEvents = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(!riseEvents.contains { $0.ruleKind == .cardDrop })
        #expect(project.baselines["A"]?.lastRemainingNotifiedMin == 55)
    }

    @Test func cardDropStepIsEditable() {
        let rule = WatchRule(kind: .cardDrop, name: "每 5 分钟", threshold: 5, severity: .warning)
        var project = TestFactory.project(rules: [rule])
        _ = TestFactory.established(&project)
        TestFactory.mutate(&project, channel: "A") { $0.remainingMinutes = 36 }
        var events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(events.filter { $0.ruleKind == .cardDrop }.count == 0)
        TestFactory.mutate(&project, channel: "A") { $0.remainingMinutes = 35 }
        events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(events.filter { $0.ruleKind == .cardDrop }.count == 1)
        #expect(rule.thresholdText == "5 分钟")
    }

    @Test func lowCardRuleHonoursThresholdAndCooldown() {
        let low = WatchRule(kind: .lowCard, name: "余量", threshold: 20, severity: .critical, cooldownSeconds: 600)
        var project = TestFactory.project(rules: [low])
        _ = TestFactory.established(&project)
        TestFactory.mutate(&project, channel: "C") { $0.remainingMinutes = 14 }
        let events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project), now: TestFactory.baseDate.addingTimeInterval(10))
        #expect(events.filter { $0.ruleKind == .lowCard }.count == 1)
        #expect(events.first?.severity == .critical)

        TestFactory.mutate(&project, channel: "C") { $0.remainingMinutes = 13 }
        let blocked = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project), now: TestFactory.baseDate.addingTimeInterval(20))
        #expect(!blocked.contains { $0.ruleKind == .lowCard })

        let later = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project), now: TestFactory.baseDate.addingTimeInterval(620))
        #expect(later.filter { $0.ruleKind == .lowCard }.count == 1)
    }

    @Test func ruleScopeLimitsLowCardToChannel() {
        let low = WatchRule(kind: .lowCard, name: "仅 B", threshold: 25, severity: .warning, scopeChannel: "B")
        var project = TestFactory.project(rules: [low])
        _ = TestFactory.established(&project)
        TestFactory.mutate(&project, channel: "C") { $0.remainingMinutes = 10 }
        let cEvents = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(!cEvents.contains { $0.ruleKind == .lowCard })
        TestFactory.mutate(&project, channel: "B") { $0.remainingMinutes = 10 }
        let bEvents = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(bEvents.filter { $0.ruleKind == .lowCard }.count == 1)
        #expect(bEvents.first { $0.ruleKind == .lowCard }?.channel == "B")
    }

    @Test func fpsAndFormatChangesReFireOnlyOnActualTransitions() {
        let fps = WatchRule(kind: .fpsChange, name: "FPS", threshold: 0.001, severity: .warning)
        let format = WatchRule(kind: .formatChange, name: "格式", severity: .warning)
        var project = TestFactory.project(rules: [fps, format])
        _ = TestFactory.established(&project)

        TestFactory.mutate(&project, channel: "A") { $0.frameRate = 23.976 }
        var events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(events.filter { $0.ruleKind == .fpsChange }.count == 1)
        #expect(events.first { $0.ruleKind == .fpsChange }?.currentValue == "23.976")
        events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(!events.contains { $0.ruleKind == .fpsChange })

        TestFactory.mutate(&project, channel: "A") { $0.frameRate = 24 }
        events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(events.filter { $0.ruleKind == .fpsChange }.count == 1)

        TestFactory.mutate(&project, channel: "B") { $0.format = "UHD ProRes 422 HQ"; $0.formatKey = "422 HQ PRO RES UHD" }
        events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(events.filter { $0.ruleKind == .formatChange }.count == 1)
        #expect(events.first { $0.ruleKind == .formatChange }?.channel == "B")
        events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(!events.contains { $0.ruleKind == .formatChange })
    }

    @Test func disabledRuleNeverFires() {
        var fps = WatchRule(kind: .fpsChange, name: "FPS", threshold: 0.001)
        fps.enabled = false
        var project = TestFactory.project(rules: [fps])
        _ = TestFactory.established(&project)
        TestFactory.mutate(&project, channel: "A") { $0.frameRate = 23.976 }
        let events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(events.isEmpty)
    }

    @Test func timecodeLossRequiresColourAndCrossCheckAgreement() {
        let loss = WatchRule(kind: .timecodeLoss, name: "LTC", severity: .critical)
        var project = TestFactory.project(rules: [loss])
        _ = TestFactory.established(&project)

        // Yellow alone is not enough when peers agree.
        TestFactory.mutate(&project, channel: "A") {
            $0.timecodeInk = .yellow
            $0.timecodeLabelInk = .yellow
        }
        var events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(!events.contains { $0.ruleKind == .timecodeLoss })

        // Add the second independent signal: a strict-majority outlier.
        TestFactory.mutate(&project, channel: "A") {
            $0.timecode = "01:44:50:13"
            $0.timecodeMismatch = true
            $0.timecodeReference = "01:44:43:14"
        }
        events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(events.filter { $0.ruleKind == .timecodeLoss }.count == 1)
        #expect(events.first?.message.contains("双验证成立") ?? false)

        events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(!events.contains { $0.ruleKind == .timecodeLoss })

        // Clearing the colour signal resets the latch.
        TestFactory.mutate(&project, channel: "A") {
            $0.timecodeInk = .white
            $0.timecodeLabelInk = .white
        }
        _ = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        TestFactory.mutate(&project, channel: "A") {
            $0.timecodeInk = .yellow
            $0.timecodeLabelInk = .yellow
        }
        events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(events.filter { $0.ruleKind == .timecodeLoss }.count == 1)
    }

    @Test func timecodeMismatchUsesEditableToleranceAndMajority() {
        let mismatch = WatchRule(kind: .timecodeMismatch, name: "对时", threshold: 5, severity: .critical)
        var project = TestFactory.project(rules: [mismatch])
        _ = TestFactory.established(&project)

        TestFactory.mutate(&project, channel: "A") { $0.timecode = "01:44:46:13" } // +3s
        var events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(!events.contains { $0.ruleKind == .timecodeMismatch })

        TestFactory.mutate(&project, channel: "A") { $0.timecode = "01:44:50:13" } // +7s
        events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(events.filter { $0.ruleKind == .timecodeMismatch }.count == 1)
        #expect(events.first { $0.ruleKind == .timecodeMismatch }?.channel == "A")
        events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(!events.contains { $0.ruleKind == .timecodeMismatch })
    }

    @Test func onlyTwoReadableTimecodesCannotFormMajority() {
        let mismatch = WatchRule(kind: .timecodeMismatch, name: "对时", threshold: 1, severity: .critical)
        var project = TestFactory.project(rules: [mismatch])
        _ = TestFactory.established(&project)
        TestFactory.mutate(&project, channel: "C") {
            $0.timecode = "01:44:50:13"
            $0.timecodeMismatch = true // even a stale flag must not fire without majority
        }
        TestFactory.mutate(&project, channel: "D") { $0.timecode = nil }
        TestFactory.mutate(&project, channel: "B") { $0.timecode = nil }
        let events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(!events.contains { $0.ruleKind == .timecodeMismatch })
    }

    @Test func offlineNeedsConsecutiveConfirmedAbsencesAndRecovers() {
        let offline = WatchRule(kind: .cameraOffline, name: "离线", threshold: 2, severity: .critical)
        var project = TestFactory.project(rules: [offline])
        _ = TestFactory.established(&project)

        let withoutD = TestFactory.reading(project).filter { $0.channel != "D" }
        var events = RuleEvaluator.consume(project: &project, reading: withoutD)
        #expect(!events.contains { $0.ruleKind == .cameraOffline })
        #expect(project.baselines["D"]?.offlineCount == 1)
        #expect(project.snapshots["D"]?.online == false)

        events = RuleEvaluator.consume(project: &project, reading: withoutD)
        #expect(events.filter { $0.ruleKind == .cameraOffline }.count == 1)
        #expect(project.baselines["D"]?.offlineCount == 2)

        events = RuleEvaluator.consume(project: &project, reading: withoutD)
        #expect(!events.contains { $0.ruleKind == .cameraOffline })

        // Recovery resets the counter, then a new two-poll absence re-alerts.
        _ = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project))
        #expect(project.baselines["D"]?.offlineCount == 0)
        #expect(project.snapshots["D"]?.online == true)
        _ = RuleEvaluator.consume(project: &project, reading: withoutD)
        events = RuleEvaluator.consume(project: &project, reading: withoutD)
        #expect(events.filter { $0.ruleKind == .cameraOffline }.count == 1)
    }

    @Test func newCameraFiresOnceAndCanBeAutoEnrolled() {
        var project = TestFactory.project()
        _ = TestFactory.established(&project)
        let newcomer = CameraSnapshot.sample("E", remaining: 55, timecode: "01:44:43:13")
        var events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project) + [newcomer])
        #expect(events.filter { $0.ruleKind == .newCamera }.count == 1)
        #expect(events.first { $0.ruleKind == .newCamera }?.channel == "E")
        #expect(project.spec(for: "E") != nil)
        #expect(project.baselines["E"] != nil)
        #expect(project.knownChannels.contains("E"))
        #expect(project.events.count == events.count)
        #expect(project.timeline.last?.type == .event)

        events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project) + [newcomer], now: TestFactory.baseDate.addingTimeInterval(30))
        #expect(!events.contains { $0.ruleKind == .newCamera })
    }

    @Test func newCameraCanStayOutsideRosterWhenAutoDiscoveryOff() {
        var project = TestFactory.project(autoDiscover: false)
        _ = TestFactory.established(&project)
        let newcomer = CameraSnapshot.sample("F", remaining: 20)
        var events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project) + [newcomer])
        #expect(events.filter { $0.ruleKind == .newCamera }.count == 1)
        #expect(project.spec(for: "F") == nil)
        #expect(project.knownChannels.contains("F"))
        events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project) + [newcomer])
        #expect(!events.contains { $0.ruleKind == .newCamera })
    }

    @Test func manuallyAddedCameraStartsWithSilentBaseline() {
        var project = TestFactory.project()
        _ = TestFactory.established(&project)
        let spec = CameraSpec(channel: "E", name: "E 机 · 手动添加")
        project.cameraSpecs.append(spec)
        project.knownChannels.insert("E")
        let snapshot = CameraSnapshot.sample("E", remaining: 55)
        let events = RuleEvaluator.consume(project: &project, reading: TestFactory.reading(project) + [snapshot])
        #expect(events.isEmpty)
        #expect(project.baselines["E"]?.lastRemainingNotifiedMin == 55)
        #expect(project.snapshots["E"]?.name == "E 机 · 手动添加")
    }

    @Test func ignoredChannelIsNotEnrolledOrEvaluated() {
        var project = TestFactory.project()
        _ = TestFactory.established(&project)
        project.ignoredChannels.insert("D")
        project.ignoredChannels.insert("G")
        project.cameraSpecs.removeAll { $0.channel == "D" }
        let reading = TestFactory.reading(project).filter { $0.channel != "D" } + [CameraSnapshot.sample("G")]
        let events = RuleEvaluator.consume(project: &project, reading: reading)
        #expect(!events.contains { $0.channel == "D" || $0.channel == "G" })
        #expect(project.spec(for: "G") == nil)
    }
}
