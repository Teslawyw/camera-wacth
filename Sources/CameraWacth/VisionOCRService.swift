import CoreGraphics
import Foundation
import Vision
import CameraWacthCore

enum VisionOCRServiceError: LocalizedError {
    case unreadableImage
    case vision(String)

    var errorDescription: String? {
        switch self {
        case .unreadableImage: return "无法读取 QTAKE 截图。"
        case .vision(let message): return "Vision OCR 失败：\(message)"
        }
    }
}

enum VisionOCRService {
    /// Recognises Chinese + English QTAKE OSD text and adds the two pixel-colour
    /// samples required for the LTC double-check. The heavy Vision work runs off
    /// the main actor.
    static func recognize(
        _ image: CGImage,
        minimumTextHeight: Float = 0.004
    ) async throws -> [OCRObservation] {
        try await Task.detached(priority: .userInitiated) {
            try recognizeSync(image, minimumTextHeight: minimumTextHeight)
        }.value
    }

    static func recognizeSync(
        _ image: CGImage,
        minimumTextHeight: Float = 0.004
    ) throws -> [OCRObservation] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false
        request.minimumTextHeight = minimumTextHeight
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw VisionOCRServiceError.vision(error.localizedDescription)
        }

        let sampler = try InkSampler(image: image)
        var observations: [OCRObservation] = []
        let timecodePattern = try? NSRegularExpression(pattern: "\\d{2}:\\d{2}:\\d{2}[:;]\\d{2}")
        for observation in request.results ?? [] {
            guard let best = observation.topCandidates(1).first else { continue }
            let text = best.string
            let box = observation.boundingBox
            var ink: String?
            if let timecodePattern {
                let ns = text as NSString
                if let match = timecodePattern.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
                    var inkBox = box
                    if let range = Range(match.range, in: text),
                       let candidateBox = try? best.boundingBox(for: range)?.boundingBox {
                        inkBox = candidateBox
                    }
                    ink = sampler.ink(for: inkBox)
                }
            }

            var labelInk: String?
            for label in ["时间码", "时间"] {
                let ns = text as NSString
                let range = ns.range(of: label)
                guard range.location != NSNotFound,
                      let swiftRange = Range(range, in: text),
                      let labelBox = try? best.boundingBox(for: swiftRange)?.boundingBox
                else { continue }
                labelInk = sampler.ink(for: labelBox)
                break
            }

            observations.append(
                OCRObservation(
                    text: text,
                    confidence: Double(best.confidence),
                    x: Double(box.minX),
                    y: Double(box.minY),
                    w: Double(box.width),
                    h: Double(box.height),
                    ink: ink,
                    labelInk: labelInk
                )
            )
        }
        return observations
    }
}

/// Matches the pixel-ink sampling used by QTAKE Monitor Watch 1209's
/// `qtake-ocr`. It samples the actual glyph pixels, not the white label next to
/// the timecode, so an orange timecode/label can be distinguished from normal
/// white text.
private final class InkSampler {
    private let width: Int
    private let height: Int
    private let pixels: UnsafeMutablePointer<UInt8>
    private let context: CGContext?

    init(image: CGImage) throws {
        width = image.width
        height = image.height
        let count = width * height * 4
        pixels = UnsafeMutablePointer<UInt8>.allocate(capacity: count)
        pixels.initialize(repeating: 0, count: count)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        let ctx = CGContext(
            data: pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )
        ctx?.translateBy(x: 0, y: CGFloat(height))
        ctx?.scaleBy(x: 1, y: -1)
        ctx?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        context = ctx
        if ctx == nil {
            pixels.deallocate()
            throw VisionOCRServiceError.unreadableImage
        }
    }

    deinit {
        pixels.deallocate()
    }

    func ink(for box: CGRect) -> String {
        guard context != nil else { return "unknown" }
        let x0 = max(0, Int(box.minX * CGFloat(width)))
        let x1 = min(width, Int(box.maxX * CGFloat(width)))
        // The flipped draw above keeps buffer rows aligned with Vision's
        // bottom-origin boxes (same approach as qtake-ocr.swift).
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
        if yellowRatio >= 0.25 { return "yellow" }
        if whiteRatio >= 0.30 { return "white" }
        return "other"
    }
}

enum QTAKEFormatExtractor {
    /// Ports the per-pane format crop from QTAKE Monitor Watch 1209. The crop
    /// is scaled 6x before Vision so small "4.6K RAW K445" tokens become legible.
    static func enrich(frame: inout ParsedFrame, image: CGImage) async {
        var cameras = frame.cameras
        for channel in cameras.keys.sorted() {
            guard var camera = cameras[channel],
                  let crop = formatCrop(for: camera, image: image)
            else { continue }
            let scaled = scale(crop, by: 6)
            let observations = try? await VisionOCRService.recognize(scaled, minimumTextHeight: 0.002)
            if let observations, let signature = QTAKEParser.formatSignature(from: observations) {
                camera.format = signature.display
                camera.formatKey = signature.key
                cameras[channel] = camera
            }
        }
        frame.cameras = cameras
    }

    private static func formatCrop(for camera: ParsedCamera, image: CGImage) -> CGImage? {
        guard let statusY = camera.statusY, let fpsY = camera.fpsY else { return nil }
        let diff = fpsY - statusY
        guard diff >= 0.10 else { return nil }
        let high = statusY + 0.75 * diff
        let yTop = max(0.0, min(1.0, 1.0 - high))
        let heightNorm = max(0.02, min(1.0 - yTop, 0.40 * diff))
        let x0 = (camera.statusSide == nil || camera.statusSide == "left") ? 0.0 : 0.5
        let xStart = max(0.0, min(1.0 - 0.16, x0))
        let widthNorm = 0.16
        let pixelX = Int(round(xStart * Double(image.width)))
        let pixelY = Int(round(yTop * Double(image.height)))
        let pixelW = min(image.width - pixelX, max(1, Int(round(widthNorm * Double(image.width)))))
        let pixelH = min(image.height - pixelY, max(1, Int(round(heightNorm * Double(image.height)))))
        guard pixelW > 1, pixelH > 1 else { return nil }
        return image.cropping(to: CGRect(x: pixelX, y: pixelY, width: pixelW, height: pixelH))
    }

    private static func scale(_ image: CGImage, by factor: Int) -> CGImage {
        let width = max(1, image.width * factor)
        let height = max(1, image.height * factor)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }
}
