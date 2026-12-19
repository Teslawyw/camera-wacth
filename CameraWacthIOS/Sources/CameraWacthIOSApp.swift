import SwiftUI
import CameraWacthCore

@main
struct CameraWacthIOSApp: App {
    var body: some Scene {
        WindowGroup {
            IOSRootView()
                .preferredColorScheme(.dark)
        }
    }
}

extension Color {
    init(iosHex: String) {
        let value = UInt64(iosHex, radix: 16) ?? 0
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }
}

enum IOSPalette {
    static let canvas = Color(iosHex: "111412")
    static let panel = Color(iosHex: "1B1F1C")
    static let elevated = Color(iosHex: "252A26")
    static let text = Color(iosHex: "F2F0E7")
    static let secondary = Color(iosHex: "A5ACA3")
    static let tertiary = Color(iosHex: "6F776F")
    static let amber = Color(iosHex: "F2C14D")
    static let amberDeep = Color(iosHex: "B5852B")
    static let green = Color(iosHex: "7AE3A5")
    static let red = Color(iosHex: "FF7D74")
    static let cyan = Color(iosHex: "5EDAD3")
    static let violet = Color(iosHex: "B2A2FF")
}
