import Foundation
import AppKit
import Vision
import CoreGraphics

func emit(_ object: Any, code: Int32 = 0) -> Never {
    let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data([0x0A]))
    exit(code)
}

@main
struct QtakeOCR {
    static func main() {
        var input = ""
        var args = Array(CommandLine.arguments.dropFirst())
        while let arg = args.first {
            args.removeFirst()
            if arg == "--out", let value = args.first {
                args.removeFirst()
                _ = value
            } else if arg == "--help" {
                print("usage: qtake-ocr IMAGE")
                exit(0)
            } else if input.isEmpty {
                input = arg
            }
        }
        guard !input.isEmpty,
              let image = NSImage(contentsOfFile: input),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { emit(["error": "image not readable"], code: 1) }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.004
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            emit(["error": "Vision: \(error)"], code: 1)
        }

        // Render a top-left-origin RGBA copy for sampling the ink color of
        // timecode text.  QTAKE draws timecode white (LTC OK) or yellow
        // (LTC loss); Vision reports the text but not its color.
        let width = cgImage.width
        let height = cgImage.height
        let pixelCount = width * height * 4
        let pixels = UnsafeMutablePointer<UInt8>.allocate(capacity: pixelCount)
        pixels.initialize(repeating: 0, count: pixelCount)
        defer { pixels.deallocate() }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        let samplingContext = CGContext(
            data: pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )
        samplingContext?.translateBy(x: 0, y: CGFloat(height))
        samplingContext?.scaleBy(x: 1, y: -1)
        samplingContext?.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        func inkForBox(_ box: CGRect) -> String {
            guard let context = samplingContext, context.width == width else { return "unknown" }
            let x0 = max(0, Int(box.minX * CGFloat(width)))
            let x1 = min(width, Int(box.maxX * CGFloat(width)))
            // The bitmap produced by the flipped draw above is addressed in
            // the same bottom-origin coordinates as Vision's boxes.
            let y0 = max(0, Int(box.minY * CGFloat(height)))
            let y1 = min(height, Int(box.maxY * CGFloat(height)))
            guard x1 > x0, y1 > y0 else { return "unknown" }
            var bright = 0
            var yellow = 0
            var white = 0
            for y in y0..<y1 {
                for x in x0..<x1 {
                    let offset = (y * width + x) * 4
                    let r = Int(pixels[offset])
                    let g = Int(pixels[offset + 1])
                    let b = Int(pixels[offset + 2])
                    let high = max(r, max(g, b))
                    let low = min(r, min(g, b))
                    guard high > 85 else { continue }
                    bright += 1
                    if g > Int(0.55 * Double(r)), b < Int(0.80 * Double(min(r, g))) {
                        yellow += 1
                    } else if high - low < 48, low > 80 {
                        white += 1
                    }
                }
            }
            guard bright >= 8 else { return "unknown" }
            let yellowRatio = Double(yellow) / Double(bright)
            let whiteRatio = Double(white) / Double(bright)
            if yellowRatio >= 0.25 {
                return "yellow"
            }
            if whiteRatio >= 0.30 {
                return "white"
            }
            return "other"
        }

        var observations: [[String: Any]] = []
        for observation in request.results ?? [] {
            guard let best = observation.topCandidates(1).first else { continue }
            let box = observation.boundingBox
            var item: [String: Any] = [
                "text": best.string,
                "confidence": best.confidence,
                "x": box.minX,
                "y": box.minY,
                "w": box.width,
                "h": box.height
            ]
            let timecodePattern = "\\d{2}:\\d{2}:\\d{2}[:;]\\d{2}"
            if let regex = try? NSRegularExpression(pattern: timecodePattern),
               let match = regex.firstMatch(
                   in: best.string,
                   range: NSRange(best.string.startIndex..., in: best.string)
               ),
               let matchRange = Range(match.range, in: best.string) {
                // Sample only the timecode digits, not the white "时间码"
                // label next to them.  QTAKE can leave the label white while
                // turning the timecode digits yellow on LTC loss.
                let inkBox = (try? best.boundingBox(for: matchRange))?.boundingBox ?? box
                item["ink"] = inkForBox(inkBox)
            }
            // Sample the colour of the Chinese "时间码" label separately.
            // QTAKE turns this label orange on LTC loss while the digits can
            // stay white; the label itself is the pixel evidence.
            for labelCandidate in ["时间码", "时间"] {
                let ns = best.string as NSString
                let labelRange = ns.range(of: labelCandidate)
                guard labelRange.location != NSNotFound,
                      let range = Range(labelRange, in: best.string),
                      let labelBox = (try? best.boundingBox(for: range))?.boundingBox
                else { continue }
                item["label_ink"] = inkForBox(labelBox)
                break
            }
            observations.append(item)
        }
        emit(observations)
    }
}
