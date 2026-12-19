import Foundation
import Testing
@testable import CameraWacthCore

enum TestFactory {
    static let baseDate = Date(timeIntervalSince1970: 1_800_000_000)

    static func project(
        rules: [WatchRule]? = nil,
        autoDiscover: Bool = true,
        now: Date = baseDate
    ) -> Project {
        var project = Project.fixture(now: now)
        if let rules {
            project.rules = rules
            project.baselineEstablished = false
        }
        project.autoDiscoverNewCameras = autoDiscover
        return project
    }

    static func reading(_ project: Project) -> [CameraSnapshot] {
        project.sortedSpecs.compactMap { project.snapshots[$0.channel] }
    }

    static func established(
        _ project: inout Project,
        now: Date = baseDate
    ) -> [DetectionEvent] {
        RuleEvaluator.consume(project: &project, reading: reading(project), now: now)
    }

    static func mutate(
        _ project: inout Project,
        channel: String,
        _ changes: (inout CameraSnapshot) -> Void
    ) {
        guard var snapshot = project.snapshots[channel] else {
            Issue.record("Missing snapshot for \(channel)")
            return
        }
        changes(&snapshot)
        project.snapshots[channel] = snapshot
    }
}

extension CameraSnapshot {
    static func sample(
        _ channel: String,
        roll: String? = nil,
        clip: String? = "C011",
        status: String? = "待机",
        remaining: Int? = 40,
        timecode: String? = "01:44:43:13",
        fps: Double? = 24,
        format: String? = "4.6K RAW K445",
        ink: TimecodeInk = .white,
        labelInk: TimecodeInk = .white,
        mismatch: Bool = false,
        online: Bool = true
    ) -> CameraSnapshot {
        CameraSnapshot(
            channel: channel,
            name: "\(channel) 机",
            roll: roll ?? "\(channel)0010",
            clip: clip,
            status: status,
            remainingMinutes: remaining,
            timecode: timecode,
            frameRate: fps,
            format: format,
            formatKey: format?.uppercased(),
            timecodeInk: ink,
            timecodeLabelInk: labelInk,
            timecodeMismatch: mismatch,
            online: online
        )
    }
}
