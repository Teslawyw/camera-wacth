import Foundation

// MARK: - OCR observation

/// One text box returned by Vision. Coordinates use Vision's normalised,
/// bottom-left origin. `ink` and `labelInk` are optional pixel-colour samples
/// that QTAKE Monitor Watch 1209 introduced for LTC loss detection.
public struct OCRObservation: Codable, Equatable, Sendable {
    public var text: String
    public var confidence: Double
    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double
    public var ink: String?
    public var labelInk: String?

    public init(
        text: String,
        confidence: Double = 0.95,
        x: Double,
        y: Double,
        w: Double,
        h: Double,
        ink: String? = nil,
        labelInk: String? = nil
    ) {
        self.text = text
        self.confidence = confidence
        self.x = x
        self.y = y
        self.w = w
        self.h = h
        self.ink = ink
        self.labelInk = labelInk
    }

    public var centerX: Double { x + w / 2 }
    public var centerY: Double { y + h / 2 }
}

// MARK: - Parsed reading

public struct ParsedCamera: Equatable, Sendable {
    public var channel: String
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

    // Geometry is retained for per-pane format crops.
    public var statusY: Double?
    public var fpsY: Double?
    public var statusSide: String?

    public var fileLabel: String {
        (roll ?? "").replacingOccurrences(of: "_", with: "") + (clip ?? "")
    }

    public var remainingText: String {
        guard let remainingMinutes else { return "—" }
        return TimeFormat.card(remainingMinutes)
    }

    public func snapshot(
        named name: String? = nil,
        source: MonitorSource = .qtake,
        now: Date = Date()
    ) -> CameraSnapshot {
        CameraSnapshot(
            channel: channel,
            name: name ?? "\(channel) 机",
            roll: roll,
            clip: clip,
            status: status,
            remainingMinutes: remainingMinutes,
            timecode: timecode,
            frameRate: frameRate,
            format: format,
            formatKey: formatKey,
            timecodeInk: timecodeInk,
            timecodeLabelInk: timecodeLabelInk,
            timecodeMismatch: timecodeMismatch,
            timecodeReference: timecodeReference,
            powerVolts: powerVolts,
            observedAt: now,
            online: true,
            source: source
        )
    }
}

public struct ParsedFrame: Equatable, Sendable {
    public var cameras: [String: ParsedCamera]
    public var frameRate: Double?
    public var has46K: Bool
    public var hasRAW: Bool
    public var hasLive: Bool

    public init(
        cameras: [String: ParsedCamera] = [:],
        frameRate: Double? = nil,
        has46K: Bool = false,
        hasRAW: Bool = false,
        hasLive: Bool = false
    ) {
        self.cameras = cameras
        self.frameRate = frameRate
        self.has46K = has46K
        self.hasRAW = hasRAW
        self.hasLive = hasLive
    }
}

// MARK: - Parser

/// Native Swift port of the parsing rules proven in QTAKE Monitor Watch 1209.
/// It is geometry-independent: OCR rows are split only at large horizontal gaps,
/// so both the wide 2x2 QUAD layout and tall single-column QUAD are supported.
public enum QTAKEParser {
    private static let spaceRE = try! NSRegularExpression(pattern: "\\s+")
    private static let storageRE = regex("存储卡\\s*[:：]?\\s*([0-9OolI]{1,2})\\s*[:：.,]\\s*([0-9OolI]{2})\\s*h?")
    private static let cardFallbackRE = regex("(?<![0-9])([0-9OolI]{1,2})\\s*[:：.,]\\s*([0-9OolI]{2})\\s*h\\b")
    private static let cardCompactRE = regex("(?<![0-9OolI])([0-9OolI])\\s*([0-9OolI]{2})\\s*h\\b")
    private static let cardContextRE = regex("[上卡储佬供站]\\s*[:：]?\\s*([0-9OolI]{1,2})\\s*[:：.,]?\\s*([0-9OolI]{2})(?![0-9OolI])")
    private static let cameraIDRE = regex("(?<![A-Za-z0-9])([A-H])[\\s_]*([0-9OolI]{3,4})(?![A-Za-z0-9])", caseInsensitive: true)
    private static let rollClipCompactRE = regex("(?<![A-Za-z0-9])([A-H])[\\s_]*([0-9OolI]{4})[\\s_]*(?:([A-H])[\\s_]*)?[（(]?([0-9OolI]{3,4})(?![A-Za-z0-9])", caseInsensitive: true)
    private static let timecodeRE = regex("(?<![0-9])([0-9OolI]{2}[:：][0-9OolI]{2}[:：][0-9OolI]{2}[:；;][0-9OolI]{2})(?![0-9])")
    private static let timecodeLooseRE = regex("(?<!\\d)(\\d{2})\\D{1,3}(\\d{2})\\D{1,3}(\\d{2})\\D{1,3}(\\d{2})(?!\\d)")
    private static let powerRE = regex("(?:电池|电源)\\s*[:：]?\\s*([0-9OolI]{1,3}[.,][0-9OolI])\\s*[VvMm]")
    private static let fpsRE = regex("帧率\\s*([0-9OolI]{2,3}(?:[.,][0-9OolI]+)?)")
    private static let fpsLabelRE = regex("率\\s*([0-9OolI]{2,6}(?:[.,][0-9OolI]{1,3})?)")
    private static let fpsValueRE = regex("(?<![0-9:.,])([0-9OolI]{1,3}[.,][0-9OolI]{3})(?![0-9:.,])")
    private static let meta46KRE = regex("4\\.6\\s*K|46K", caseInsensitive: true)
    private static let metaRawRE = regex("\\bRAW\\b", caseInsensitive: true)
    private static let metaLiveRE = regex("\\bLIVE\\b", caseInsensitive: true)
    private static let tokenRE = regex("^[A-Z0-9.+:/_\\-]{2,20}$")

    // MARK: Public entry point

    public static func parse(_ observations: [OCRObservation]) -> ParsedFrame {
        let rows = groupLines(observations)
        var cameras: [String: ParsedCamera] = [:]

        func addParsed(_ items: [OCRObservation], rowCenter: Double, side: String?) {
            let sorted = items.sorted { $0.x < $1.x }
            let text = normalizedSpaces(sorted.map(\.text).joined(separator: " "))
            guard !text.isEmpty,
                  let parsed = parseSide(text: text, statusY: rowCenter, statusSide: side),
                  cameras[parsed.channel] == nil
            else { return }
            var camera = parsed
            for item in sorted {
                let normalized = cleanDigits(item.text)
                if strictTimecode(in: normalized) != nil, let ink = item.ink {
                    camera.timecodeInk = TimecodeInk(ocrValue: ink)
                }
                if let labelInk = item.labelInk {
                    camera.timecodeLabelInk = TimecodeInk(ocrValue: labelInk)
                }
            }
            cameras[camera.channel] = camera
        }

        for row in rows {
            let items = row.items
            for segment in rowSegments(items) {
                addParsed(segment, rowCenter: row.center, side: segmentSide(segment))
            }
            for left in [true, false] {
                let selected = sideObservations(items, left: left)
                if selected.isEmpty || selected.count == items.count { continue }
                addParsed(selected, rowCenter: row.center, side: left ? "left" : "right")
            }
            if items.count > 1 {
                addParsed(items, rowCenter: row.center, side: nil)
            }
        }

        assignFPS(cameras: &cameras, observations: observations)
        annotateConsensus(cameras: &cameras, toleranceSeconds: 2)

        var frameRate: Double?
        for observation in observations {
            if let groups = fpsRE.firstGroups(in: observation.text),
               let raw = groups[safe: 1] ?? nil,
               let value = normalizeFPS(raw) {
                frameRate = value
                break
            }
        }
        if frameRate == nil {
            for observation in observations {
                if let groups = fpsValueRE.firstGroups(in: observation.text),
                   let raw = groups[safe: 1] ?? nil,
                   let value = normalizeFPS(raw) {
                    frameRate = value
                    break
                }
            }
        }
        let joined = observations.map(\.text).joined(separator: " ")
        return ParsedFrame(
            cameras: cameras,
            frameRate: frameRate,
            has46K: meta46KRE.firstMatch(in: joined) != nil,
            hasRAW: metaRawRE.firstMatch(in: joined) != nil,
            hasLive: metaLiveRE.firstMatch(in: joined) != nil
        )
    }

    // MARK: Row grouping and segmentation

    private struct OCRRow {
        var center: Double
        var items: [OCRObservation]
    }

    private static func groupLines(_ observations: [OCRObservation]) -> [OCRRow] {
        var rows: [OCRRow] = []
        for observation in observations.sorted(by: { $0.centerY > $1.centerY }) {
            let center = observation.centerY
            let height = observation.h
            if let index = rows.firstIndex(where: { abs(center - $0.center) <= max(0.013, height * 0.8) }) {
                rows[index].items.append(observation)
                let centers = rows[index].items.map(\.centerY)
                rows[index].center = centers.reduce(0, +) / Double(centers.count)
            } else {
                rows.append(OCRRow(center: center, items: [observation]))
            }
        }
        return rows
    }

    private static func rowSegments(_ items: [OCRObservation], gap: Double = 0.075) -> [[OCRObservation]] {
        let ordered = items.sorted { $0.x < $1.x }
        guard let first = ordered.first else { return [] }
        var segments: [[OCRObservation]] = [[first]]
        var previous = first
        for current in ordered.dropFirst() {
            let gapWidth = current.x - (previous.x + previous.w)
            if gapWidth >= gap {
                segments.append([current])
            } else {
                segments[segments.count - 1].append(current)
            }
            previous = current
        }
        return segments
    }

    private static func sideObservations(_ items: [OCRObservation], left: Bool) -> [OCRObservation] {
        items.filter { ($0.centerX < 0.5) == left }.sorted { $0.x < $1.x }
    }

    private static func segmentSide(_ items: [OCRObservation]) -> String? {
        guard let left = items.map(\.x).min(), let right = items.map({ $0.x + $0.w }).max() else {
            return nil
        }
        if right - left > 0.55 { return nil }
        return (left + right) / 2 < 0.5 ? "left" : "right"
    }

    // MARK: Row parsing

    private static func parseSide(
        text: String,
        statusY: Double?,
        statusSide: String?
    ) -> ParsedCamera? {
        guard !text.isEmpty else { return nil }

        // Storage-card time: labelled form first, then OCR-fallback forms for
        // narrow windows where the colon or trailing "h" disappears.
        var match: (groups: [String?], isContext: Bool)?
        if let groups = storageRE.firstGroups(in: text) {
            match = (groups, false)
        } else if let groups = cardFallbackRE.firstGroups(in: text) {
            match = (groups, false)
        } else if let groups = cardCompactRE.firstGroups(in: text) {
            match = (groups, false)
        } else if let groups = cardContextRE.firstGroups(in: text) {
            match = (groups, true)
        }
        guard let match, let hourGroup = match.groups[safe: 1], let minuteGroup = match.groups[safe: 2] else {
            return nil
        }
        if match.isContext {
            let matched = cardContextRE.firstMatch(in: text).map { nsSubstring(text, $0.range) } ?? ""
            if !matched.contains(where: { "：:.,".contains($0) }) && cleanDigits(hourGroup ?? "").count > 1 {
                return nil
            }
        }
        guard let hours = Int(cleanDigits(hourGroup ?? "")),
              let minutes = Int(cleanDigits(minuteGroup ?? "")),
              minutes < 60, hours <= 24
        else { return nil }

        struct Identifier {
            var camera: String
            var digits: String
            var label: String
        }

        let translated = cleanDigits(text)
        var identifiers: [Identifier] = []
        for groups in cameraIDRE.allGroups(in: translated) {
            guard let camera = groups[safe: 1] ?? nil,
                  let digits = groups[safe: 2] ?? nil
            else { continue }
            let upper = camera.uppercased()
            identifiers.append(Identifier(camera: upper, digits: digits, label: upper + digits))
        }
        if identifiers.count < 2, let glued = rollClipCompactRE.firstGroups(in: translated) {
            guard let rollCamera = glued[safe: 1] ?? nil,
                  let rollDigits = glued[safe: 2] ?? nil,
                  let clipDigits = glued[safe: 4] ?? nil
            else { return nil }
            let firstCamera = rollCamera.uppercased()
            let clipCamera = (glued[safe: 3] ?? nil)?.uppercased() ?? "C"
            identifiers = [
                Identifier(camera: firstCamera, digits: rollDigits, label: firstCamera + rollDigits),
                Identifier(camera: clipCamera, digits: clipDigits, label: clipCamera + clipDigits)
            ]
        }
        guard let roll = identifiers.first else { return nil }
        if identifiers.count == 1 && roll.digits.count < 4 { return nil }
        let clip = identifiers.count > 1 ? identifiers[1].label : nil

        let lower = text.lowercased()
        var status: String?
        for token in ["待机", "录制", "记录", "rec", "standby", "play"] {
            if lower.contains(token) {
                status = token
                break
            }
        }

        var timecode = strictTimecode(in: translated)
        if timecode == nil, let groups = timecodeLooseRE.firstGroups(in: translated) {
            let values = groups.dropFirst().compactMap { $0.flatMap(Int.init) }
            if values.count == 4, values[0] < 24, values[1] < 60, values[2] < 60, values[3] < 60 {
                timecode = String(format: "%02d:%02d:%02d:%02d", values[0], values[1], values[2], values[3])
            }
        }
        let power = powerRE.firstGroups(in: translated).flatMap { $0[safe: 1] ?? nil }
            .map { Double($0.replacingOccurrences(of: ",", with: ".")) }

        return ParsedCamera(
            channel: roll.camera,
            roll: roll.label,
            clip: clip,
            status: status,
            remainingMinutes: hours * 60 + minutes,
            timecode: timecode,
            frameRate: nil,
            format: nil,
            formatKey: nil,
            timecodeInk: .unknown,
            timecodeLabelInk: .unknown,
            timecodeMismatch: false,
            timecodeReference: nil,
            powerVolts: power ?? nil,
            statusY: statusY,
            fpsY: nil,
            statusSide: statusSide
        )
    }

    // MARK: FPS association

    private static func assignFPS(cameras: inout [String: ParsedCamera], observations: [OCRObservation]) {
        for observation in observations {
            let text = observation.text
            let token: String?
            if let groups = fpsLabelRE.firstGroups(in: text), let value = groups[safe: 1] ?? nil {
                token = value
            } else if let groups = fpsValueRE.firstGroups(in: text), let value = groups[safe: 1] ?? nil {
                token = value
            } else {
                token = nil
            }
            guard let token, let value = normalizeFPS(token) else { continue }
            let centerX = observation.centerX
            let fpsY = observation.centerY
            let side = centerX < 0.5 ? "left" : "right"
            let candidates = cameras.values.filter { camera in
                guard (camera.statusSide == nil || camera.statusSide == side),
                      let statusY = camera.statusY
                else { return false }
                let diff = fpsY - statusY
                return diff > 0.05 && diff < 0.65
            }
            guard let chosen = candidates.max(by: { ($0.statusY ?? 0) < ($1.statusY ?? 0) }) else {
                continue
            }
            cameras[chosen.channel]?.frameRate = value
            cameras[chosen.channel]?.fpsY = fpsY
        }
    }

    public static func normalizeFPS(_ token: String) -> Double? {
        var raw = cleanDigits(token).replacingOccurrences(of: ",", with: ".")
        if !raw.contains(".") {
            if raw.count == 5 {
                let index = raw.index(raw.startIndex, offsetBy: 2)
                raw = String(raw[..<index]) + "." + String(raw[index...])
            } else if raw.count == 2 {
                raw += ".000"
            } else {
                return nil
            }
        }
        guard let value = Double(raw), (1.0...240.0).contains(value) else { return nil }
        return (value * 1000).rounded() / 1000
    }

    // MARK: Timecode majority

    public static func annotateConsensus(cameras: inout [String: ParsedCamera], toleranceSeconds: Int) {
        for channel in cameras.keys {
            cameras[channel]?.timecodeMismatch = false
            cameras[channel]?.timecodeReference = nil
        }
        let values: [(channel: String, seconds: Int, timecode: String)] = cameras.compactMap { channel, camera in
            guard let seconds = Timecode.seconds(from: camera.timecode), let timecode = camera.timecode else {
                return nil
            }
            return (channel, seconds, timecode)
        }
        guard values.count >= 3 else { return }
        func distance(_ lhs: Int, _ rhs: Int) -> Int {
            let direct = abs(lhs - rhs)
            return min(direct, 86_400 - direct)
        }
        let clusters: [Set<String>] = values.map { value in
            Set(values.filter { distance(value.seconds, $0.seconds) <= toleranceSeconds }.map(\.channel))
        }
        let distinct = Set(clusters.map { $0.sorted().joined(separator: ",") })
        guard let largest = distinct.max(by: { $0.count < $1.count }) else { return }
        let largestChannels = Set(largest.split(separator: ",").map(String.init))
        let tied = distinct.filter { $0.count == largest.count }.count
        guard largestChannels.count >= 2, tied == 1 else { return }
        guard let reference = values
            .filter({ largestChannels.contains($0.channel) })
            .sorted(by: { $0.channel < $1.channel })
            .first
        else { return }
        for value in values where !largestChannels.contains(value.channel) {
            cameras[value.channel]?.timecodeMismatch = true
            cameras[value.channel]?.timecodeReference = reference.timecode
        }
    }

    // MARK: Format tokenisation (per-pane crops are handled by the app layer)

    public static func formatSignature(from observations: [OCRObservation]) -> (display: String, key: String)? {
        var tokens: [String] = []
        for observation in observations {
            let separators = CharacterSet.whitespacesAndNewlines
            for raw in observation.text.components(separatedBy: separators) {
                let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:()[]{}<>"))
                    .replacingOccurrences(of: ",", with: ".")
                    .uppercased()
                guard trimmed.count >= 2,
                      !trimmed.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }),
                      trimmed.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }),
                      tokenRE.firstMatch(in: trimmed) != nil
                else { continue }
                tokens.append(trimmed)
            }
        }
        guard !tokens.isEmpty else { return nil }
        var seen: Set<String> = []
        let unique = tokens.filter { seen.insert($0).inserted }
        return (unique.joined(separator: " "), unique.sorted().joined(separator: " "))
    }

    // MARK: Regex helpers

    private struct Regex {
        let expression: NSRegularExpression

        func firstMatch(in text: String) -> NSTextCheckingResult? {
            expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        }

        func firstGroups(in text: String) -> [String?]? {
            guard let match = firstMatch(in: text) else { return nil }
            return groups(from: match, in: text)
        }

        func allGroups(in text: String) -> [[String?]] {
            expression.matches(in: text, range: NSRange(text.startIndex..., in: text))
                .map { groups(from: $0, in: text) }
        }

        private func groups(from match: NSTextCheckingResult, in text: String) -> [String?] {
            (0..<match.numberOfRanges).map { index in
                let range = match.range(at: index)
                guard range.location != NSNotFound, let swiftRange = Range(range, in: text) else { return nil }
                return String(text[swiftRange])
            }
        }
    }

    private static func regex(_ pattern: String, caseInsensitive: Bool = false) -> Regex {
        let options: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
        return Regex(expression: try! NSRegularExpression(pattern: pattern, options: options))
    }

    private static func strictTimecode(in text: String) -> String? {
        timecodeRE.firstGroups(in: text).flatMap { $0[safe: 1] ?? nil }
    }

    private static func cleanDigits(_ text: String) -> String {
        let map: [Character: Character] = [
            "O": "0", "o": "0", "Q": "0", "I": "1", "l": "1", "|": "1"
        ]
        return String(text.map { map[$0] ?? $0 })
    }

    private static func normalizedSpaces(_ text: String) -> String {
        spaceRE.stringByReplacingMatches(
            in: text,
            range: NSRange(text.startIndex..., in: text),
            withTemplate: " "
        ).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

private func nsSubstring(_ text: String, _ range: NSRange) -> String {
    guard let swiftRange = Range(range, in: text) else { return "" }
    return String(text[swiftRange])
}
