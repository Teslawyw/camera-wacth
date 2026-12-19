import Foundation
import Testing
@testable import CameraWacthCore

@Suite("QTAKE 1209 parser")
struct QTAKEParserTests {
    private func cameraRow(
        _ channel: String,
        roll: String,
        clip: String,
        remaining: String,
        timecode: String,
        x: Double,
        y: Double,
        width: Double,
        ink: String = "white",
        labelInk: String = "white"
    ) -> OCRObservation {
        OCRObservation(
            text: "\(channel)_\(roll) \(clip) 待机 存储卡 \(remaining)h 时间码 \(timecode)",
            x: x,
            y: y,
            w: width,
            h: 0.035,
            ink: ink,
            labelInk: labelInk
        )
    }

    private func wideObservations() -> [OCRObservation] {
        [
            cameraRow("A", roll: "0010", clip: "C011", remaining: "0:40", timecode: "01:44:50:13", x: 0.05, y: 0.80, width: 0.38, ink: "yellow", labelInk: "yellow"),
            cameraRow("B", roll: "0041", clip: "C011", remaining: "0:31", timecode: "01:44:43:14", x: 0.58, y: 0.80, width: 0.38),
            cameraRow("C", roll: "0045", clip: "C030", remaining: "0:18", timecode: "01:44:43:12", x: 0.05, y: 0.42, width: 0.38),
            cameraRow("D", roll: "0012", clip: "C004", remaining: "0:52", timecode: "01:44:43:13", x: 0.58, y: 0.42, width: 0.38),
            OCRObservation(text: "24.000", x: 0.20, y: 0.90, w: 0.12, h: 0.025),
            OCRObservation(text: "24.000", x: 0.73, y: 0.90, w: 0.12, h: 0.025),
            OCRObservation(text: "24.000", x: 0.20, y: 0.52, w: 0.12, h: 0.025),
            OCRObservation(text: "24.000", x: 0.73, y: 0.52, w: 0.12, h: 0.025)
        ]
    }

    @Test func parsesWideTwoByTwoQuadLayout() throws {
        let frame = QTAKEParser.parse(wideObservations())
        #expect(Set(frame.cameras.keys) == ["A", "B", "C", "D"])
        #expect(frame.frameRate == 24)
        let a = try #require(frame.cameras["A"])
        #expect(a.roll == "A0010")
        #expect(a.clip == "C011")
        #expect(a.remainingMinutes == 40)
        #expect(a.timecode == "01:44:50:13")
        #expect(a.frameRate == 24)
        #expect(a.status == "待机")
        #expect(a.timecodeInk == .yellow)
        #expect(a.timecodeLabelInk == .yellow)
        #expect(frame.cameras["C"]?.remainingMinutes == 18)
        #expect(frame.cameras["D"]?.clip == "C004")
        // Majority: B/C/D agree, A is at +7s.
        #expect(a.timecodeMismatch == true)
        #expect(a.timecodeReference == "01:44:43:14")
        #expect(frame.cameras["B"]?.timecodeMismatch == false)
        #expect(RuleEvaluator.isTimecodeLoss(a.snapshot()))
    }

    @Test func parsesTallSingleColumnQuadWithoutResizing() throws {
        // One full-width OSD row per pane, stacked vertically. The rows must not
        // be split into left/right halves just because x<0.5.
        let rows: [(String, String, String, String, String, Double)] = [
            ("B", "0041", "C011", "0:31", "01:44:43:14", 0.82),
            ("C", "0045", "C030", "0:18", "01:44:43:12", 0.60),
            ("A", "0010", "C011", "0:40", "01:44:43:13", 0.38),
            ("D", "0012", "C004", "0:52", "01:44:43:13", 0.16)
        ]
        var observations: [OCRObservation] = []
        for (channel, roll, clip, remaining, tc, y) in rows {
            observations.append(cameraRow(channel, roll: roll, clip: clip, remaining: remaining, timecode: tc, x: 0.05, y: y, width: 0.88))
            observations.append(OCRObservation(text: "24.000", x: 0.25, y: y + 0.08, w: 0.12, h: 0.025))
        }
        let frame = QTAKEParser.parse(observations)
        #expect(Set(frame.cameras.keys) == ["A", "B", "C", "D"])
        #expect(frame.cameras["A"]?.remainingMinutes == 40)
        #expect(frame.cameras["B"]?.remainingMinutes == 31)
        #expect(frame.cameras["C"]?.remainingMinutes == 18)
        #expect(frame.cameras["D"]?.remainingMinutes == 52)
        #expect(frame.cameras["D"]?.frameRate == 24)
        #expect(frame.frameRate == 24)
    }

    @Test func compactNarrowWindowFallbacksRecoverCardTimeAndFPS() throws {
        let observations = [
            OCRObservation(text: "A_0010 C011 待机 在佬上040", x: 0.05, y: 0.7, w: 0.8, h: 0.035, ink: "white", labelInk: "white"),
            OCRObservation(text: "24.000", x: 0.25, y: 0.79, w: 0.12, h: 0.025)
        ]
        let camera = QTAKEParser.parse(observations).cameras["A"]
        #expect(camera?.remainingMinutes == 40)
        #expect(camera?.frameRate == 24)
        #expect(QTAKEParser.normalizeFPS("23,976") == 23.976)
        #expect(QTAKEParser.normalizeFPS("24000") == 24)
        #expect(QTAKEParser.normalizeFPS("999.000") == nil)
    }

    @Test func looseTimecodeRecovery() throws {
        let observations = [
            OCRObservation(text: "A_0010 C011 录制 存储卡 0:40h 时间码 01:07A19:21", x: 0.05, y: 0.7, w: 0.88, h: 0.035, ink: "yellow", labelInk: "yellow"),
            OCRObservation(text: "24.000", x: 0.25, y: 0.78, w: 0.12, h: 0.025)
        ]
        let camera = QTAKEParser.parse(observations).cameras["A"]
        #expect(camera?.timecode == "01:07:19:21")
        #expect(camera?.status == "录制")
        #expect(camera?.remainingMinutes == 40)
        #expect(camera?.frameRate == 24)
    }

    @Test func formatSignatureIsTokenisedAndSortedForKey() throws {
        let observations = [
            OCRObservation(text: "4.6K RAW K445", x: 0, y: 0, w: 0.2, h: 0.03),
            OCRObservation(text: "摄影机 RAW", x: 0, y: 0, w: 0.2, h: 0.03)
        ]
        let signature = QTAKEParser.formatSignature(from: observations)
        #expect(signature?.display == "4.6K RAW K445")
        #expect(signature?.key == "4.6K K445 RAW")
        #expect(QTAKEParser.formatSignature(from: [OCRObservation(text: "摄影机 时间码", x: 0, y: 0, w: 0.1, h: 0.01)]) == nil)
    }

    @Test func parserAcceptsUpToEightChannelsFromManualRoster() throws {
        let observations = [
            OCRObservation(text: "E_0021 C019 待机 存储卡 0:26h 时间码 01:44:43:13", x: 0.05, y: 0.7, w: 0.88, h: 0.035),
            OCRObservation(text: "24.000", x: 0.25, y: 0.78, w: 0.12, h: 0.025)
        ]
        let camera = QTAKEParser.parse(observations).cameras["E"]
        #expect(camera?.roll == "E0021")
        #expect(camera?.clip == "C019")
        #expect(camera?.remainingMinutes == 26)
    }
}
