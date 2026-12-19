import SwiftUI
import CameraWacthCore

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r, g, b, a: Double
        switch cleaned.count {
        case 8:
            r = Double((value >> 24) & 0xFF) / 255
            g = Double((value >> 16) & 0xFF) / 255
            b = Double((value >> 8) & 0xFF) / 255
            a = Double(value & 0xFF) / 255
        default:
            r = Double((value >> 16) & 0xFF) / 255
            g = Double((value >> 8) & 0xFF) / 255
            b = Double(value & 0xFF) / 255
            a = 1
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    static let cwCanvas = Color(hex: "080A09")
    static let cwSidebar = Color(hex: "0C0F0E")
    static let cwSurface = Color(hex: "151917")
    static let cwSurfaceRaised = Color(hex: "1C211E")
    static let cwText = Color(hex: "F3F1EA")
    static let cwTextSecondary = Color(hex: "A7ADA5")
    static let cwTextTertiary = Color(hex: "727971")
    static let cwAmber = Color(hex: "F5BD59")
    static let cwAmberDeep = Color(hex: "D18B2F")
    static let cwCyan = Color(hex: "5CD8D0")
    static let cwGreen = Color(hex: "7DE2AA")
    static let cwRed = Color(hex: "FF7C73")
    static let cwViolet = Color(hex: "B2A2FF")
    static let cwBlue = Color(hex: "73B9FF")
    static let cwStroke = Color.white.opacity(0.075)
    static let cwStrokeStrong = Color.white.opacity(0.14)
    static let cwInk = Color(hex: "111512")
}

extension Font {
    static func cwDisplay(_ size: CGFloat, weight: Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static func cwBody(_ size: CGFloat = 13, weight: Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    static func cwMono(_ size: CGFloat, weight: Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

enum CWMetrics {
    static let pagePadding: CGFloat = 28
    static let cardRadius: CGFloat = 22
    static let sidebarWidth: CGFloat = 218
}

struct AppBackground: View {
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.cwCanvas
                RadialGradient(
                    colors: [Color.cwAmber.opacity(0.115), .clear],
                    center: UnitPoint(x: 0.08, y: 0.02),
                    startRadius: 10,
                    endRadius: max(geometry.size.width * 0.62, 520)
                )
                RadialGradient(
                    colors: [Color.cwCyan.opacity(0.075), .clear],
                    center: UnitPoint(x: 0.95, y: 0.9),
                    startRadius: 20,
                    endRadius: max(geometry.size.width * 0.55, 480)
                )
                LinearGradient(
                    colors: [Color.black.opacity(0.02), Color.black.opacity(0.18)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                GridTexture()
                    .opacity(0.3)
            }
            .ignoresSafeArea()
        }
    }
}

private struct GridTexture: View {
    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 54
            var path = Path()
            var x: CGFloat = 0
            while x <= size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += spacing
            }
            var y: CGFloat = 0
            while y <= size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += spacing
            }
            context.stroke(path, with: .color(.white.opacity(0.035)), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
    }
}

struct GlassCard<Content: View>: View {
    var padding: CGFloat = 18
    var radius: CGFloat = CWMetrics.cardRadius
    var fill: Bool = true
    var highlighted: Bool = false
    var glow: Color?
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: fill ? .infinity : nil, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(hex: "1B201D").opacity(0.96),
                                Color(hex: "121613").opacity(0.97)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                highlighted ? Color.cwAmber.opacity(0.65) : Color.white.opacity(0.13),
                                highlighted ? Color.cwAmber.opacity(0.18) : Color.white.opacity(0.04)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: highlighted ? 1.2 : 0.8
                    )
            }
            .shadow(color: (glow ?? .black).opacity(glow == nil ? 0.32 : 0.22), radius: glow == nil ? 22 : 28, x: 0, y: 12)
    }
}

extension View {
    func subCard(radius: CGFloat = 14, accent: Color? = nil) -> some View {
        self
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.white.opacity(0.034))
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(accent?.opacity(0.35) ?? Color.white.opacity(0.055), lineWidth: 0.8)
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct CWEyebrow: View {
    var text: String
    var color: Color = .cwTextTertiary

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
            .tracking(1.6)
            .foregroundStyle(color)
    }
}

struct SeverityBadge: View {
    var severity: Severity
    var compact: Bool = false

    private var color: Color {
        switch severity {
        case .info: return .cwCyan
        case .warning: return .cwAmber
        case .critical: return .cwRed
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: severity.symbol)
                .font(.system(size: compact ? 8 : 9, weight: .bold))
            Text(severity.label)
                .font(.system(size: compact ? 9 : 10, weight: .bold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 3 : 4)
        .background(Capsule().fill(color.opacity(0.12)))
        .overlay(Capsule().strokeBorder(color.opacity(0.22), lineWidth: 0.7))
    }
}

struct ChipLabel: View {
    var text: String
    var color: Color = .cwTextSecondary
    var icon: String?

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon).font(.system(size: 9, weight: .semibold))
            }
            Text(text).font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.white.opacity(0.045)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.065), lineWidth: 0.7))
    }
}

struct StatusDot: View {
    var color: Color
    var pulsing: Bool = false
    @State private var dim = false

    var body: some View {
        ZStack {
            if pulsing {
                Circle()
                    .fill(color.opacity(0.22))
                    .frame(width: 18, height: 18)
                    .scaleEffect(dim ? 1.2 : 0.8)
                    .opacity(dim ? 0.25 : 0.85)
            }
            Circle().fill(color).frame(width: 7, height: 7)
        }
        .frame(width: 18, height: 18)
        .onAppear {
            guard pulsing else { return }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { dim = true }
        }
    }
}

struct PrimaryCapsuleButtonStyle: ButtonStyle {
    var color: Color = .cwAmber
    var compact: Bool = false
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11.5 : 12.5, weight: .bold))
            .foregroundStyle(color == .cwAmber ? Color.cwInk : Color.white)
            .padding(.horizontal, compact ? 11 : 15)
            .padding(.vertical, compact ? 7 : 9)
            .background(
                Capsule(style: .continuous)
                    .fill(color.opacity(configuration.isPressed ? 0.78 : (hovering ? 1 : 0.92)))
            )
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7))
            .shadow(color: color.opacity(0.18), radius: 12, y: 4)
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

struct GhostCapsuleButtonStyle: ButtonStyle {
    var color: Color = .cwTextSecondary
    var compact: Bool = false
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11 : 12, weight: .semibold))
            .foregroundStyle(hovering ? Color.cwText : color)
            .padding(.horizontal, compact ? 10 : 13)
            .padding(.vertical, compact ? 6 : 8)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(hovering ? 0.085 : 0.045))
            )
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 0.7))
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

struct IconCapsuleButtonStyle: ButtonStyle {
    var color: Color = .cwTextSecondary
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(hovering ? Color.cwText : color)
            .frame(width: 30, height: 30)
            .background(Circle().fill(Color.white.opacity(hovering ? 0.09 : 0.045)))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7))
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

struct Sparkline: View {
    var values: [Double]
    var color: Color
    var lineWidth: CGFloat = 1.5

    var body: some View {
        GeometryReader { geometry in
            let points = normalizedPoints(in: geometry.size)
            ZStack {
                if points.count > 1 {
                    Path { path in
                        path.move(to: points[0])
                        for point in points.dropFirst() { path.addLine(to: point) }
                    }
                    .stroke(
                        LinearGradient(colors: [color.opacity(0.35), color], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                    )
                    Path { path in
                        path.move(to: CGPoint(x: points[0].x, y: geometry.size.height))
                        for point in points { path.addLine(to: point) }
                        path.addLine(to: CGPoint(x: points.last?.x ?? geometry.size.width, y: geometry.size.height))
                        path.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [color.opacity(0.16), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                }
            }
        }
    }

    private func normalizedPoints(in size: CGSize) -> [CGPoint] {
        guard !values.isEmpty, size.width > 0, size.height > 0 else { return [] }
        let maxValue = max(values.max() ?? 1, 1)
        let minValue = min(values.min() ?? 0, maxValue * 0.25)
        let span = max(maxValue - minValue, 1)
        let step = values.count > 1 ? size.width / CGFloat(values.count - 1) : 0
        return values.enumerated().map { index, value in
            CGPoint(
                x: CGFloat(index) * step,
                y: size.height - CGFloat((value - minValue) / span) * size.height
            )
        }
    }
}

struct ThinProgressBar: View {
    var fraction: Double
    var color: Color
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.075))
                Capsule()
                    .fill(LinearGradient(colors: [color.opacity(0.65), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(0, min(1, fraction)) * geometry.size.width)
            }
        }
        .frame(height: height)
    }
}

struct LabeledField<Content: View>: View {
    var label: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            CWEyebrow(text: label)
            content()
        }
    }
}

struct CWTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .font(.system(size: 13))
            .foregroundStyle(Color.cwText)
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.22)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.085), lineWidth: 0.8))
    }
}

struct PageHeader<Trailing: View>: View {
    var eyebrow: String
    var title: String
    var subtitle: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 7) {
                CWEyebrow(text: eyebrow, color: .cwAmber.opacity(0.85))
                Text(title)
                    .font(.cwDisplay(30, weight: .semibold))
                    .foregroundStyle(Color.cwText)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.cwBody(12.5))
                    .foregroundStyle(Color.cwTextSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 16)
            trailing()
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(eyebrow: String, title: String, subtitle: String) {
        self.init(eyebrow: eyebrow, title: title, subtitle: subtitle, trailing: { EmptyView() })
    }
}

struct KeyValuePill: View {
    var label: String
    var value: String
    var valueColor: Color = .cwText
    var icon: String?

    var body: some View {
        HStack(spacing: 7) {
            if let icon {
                Image(systemName: icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.cwTextTertiary)
            }
            Text(label.uppercased())
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .tracking(0.9)
                .foregroundStyle(Color.cwTextTertiary)
            Text(value)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(valueColor)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.white.opacity(0.04)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.065), lineWidth: 0.7))
    }
}
