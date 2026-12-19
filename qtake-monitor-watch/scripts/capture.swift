import Foundation
import AppKit
import ScreenCaptureKit

func emit(_ object: [String: Any], code: Int32 = 0) -> Never {
    let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data([0x0A]))
    exit(code)
}

@main
struct QtakeCapture {
    static func main() async {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        var output = "/tmp/qtake-monitor-watch/capture.png"
        var args = Array(CommandLine.arguments.dropFirst())
        while let arg = args.first {
            args.removeFirst()
            if arg == "--out", let value = args.first {
                output = value
                args.removeFirst()
            } else if arg == "--help" {
                print("usage: qtake-capture [--out PATH]")
                exit(0)
            }
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            let candidates = content.windows.filter { window in
                let name = window.owningApplication?.applicationName ?? ""
                let bundle = window.owningApplication?.bundleIdentifier ?? ""
                return (bundle == "com.in2core.qtakeMonitor" || name == "QTAKE Monitor")
                    && window.windowLayer == 0
                    && window.frame.width >= 300
                    && window.frame.height >= 200
            }
            guard let target = candidates.max(by: { lhs, rhs in
                lhs.frame.width * lhs.frame.height < rhs.frame.width * rhs.frame.height
            }) else {
                emit(["ok": false, "error": "QTAKE Monitor window not found"])
            }

            let scale = max(2.0, NSScreen.screens.first?.backingScaleFactor ?? 2.0)
            let filter = SCContentFilter(desktopIndependentWindow: target)
            let config = SCStreamConfiguration()
            config.width = Int(target.frame.width * scale)
            config.height = Int(target.frame.height * scale)
            config.showsCursor = false
            config.captureResolution = .best

            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let outURL = URL(fileURLWithPath: output)
            try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard let representation = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                emit(["ok": false, "error": "PNG encoding failed"])
            }
            try representation.write(to: outURL)

            emit([
                "ok": true,
                "path": output,
                "window_id": target.windowID,
                "window_width": target.frame.width,
                "window_height": target.frame.height,
                "pixel_width": image.width,
                "pixel_height": image.height,
                "on_screen": target.isOnScreen
            ])
        } catch {
            emit(["ok": false, "error": "\(error)"], code: 1)
        }
    }
}
