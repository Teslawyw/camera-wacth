import AppKit
import CoreGraphics
import ScreenCaptureKit
import CameraWacthCore

struct CapturedQTAKEFrame {
    var image: CGImage
    var pngData: Data
    var windowTitle: String
    var windowSize: CGSize
    var pixelWidth: Int
    var pixelHeight: Int
    var capturedAt: Date
}

enum ScreenCaptureError: LocalizedError {
    case permissionRequired
    case windowNotFound
    case pngEncodingFailed

    var errorDescription: String? {
        switch self {
        case .permissionRequired:
            return "需要「屏幕录制」权限。请在系统设置 › 隐私与安全性 › 屏幕录制 中允许 Camera Wacth，然后重新打开 App。"
        case .windowNotFound:
            return "没有找到 QTAKE Monitor 窗口。请启动 QTAKE Monitor，保持窗口模式并连接到实时画面。"
        case .pngEncodingFailed:
            return "QTAKE 截图编码失败。"
        }
    }
}

enum ScreenCaptureService {
    static var hasPermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    static func requestPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    /// Captures the largest standard QTAKE Monitor window through
    /// ScreenCaptureKit. No files are written here; the PNG stays in memory and
    /// is only persisted when a local rule produces evidence.
    static func captureQTAKE() async throws -> CapturedQTAKEFrame {
        guard hasPermission else { throw ScreenCaptureError.permissionRequired }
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
        }) else { throw ScreenCaptureError.windowNotFound }

        let scale = max(2.0, NSScreen.screens.first?.backingScaleFactor ?? 2.0)
        let filter = SCContentFilter(desktopIndependentWindow: target)
        let config = SCStreamConfiguration()
        config.width = Int(target.frame.width * scale)
        config.height = Int(target.frame.height * scale)
        config.showsCursor = false
        config.captureResolution = .best

        let image: CGImage
        do {
            image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            throw ScreenCaptureError.windowNotFound
        }
        guard let representation = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw ScreenCaptureError.pngEncodingFailed
        }
        return CapturedQTAKEFrame(
            image: image,
            pngData: representation,
            windowTitle: "QTAKE Monitor",
            windowSize: target.frame.size,
            pixelWidth: image.width,
            pixelHeight: image.height,
            capturedAt: Date()
        )
    }
}
