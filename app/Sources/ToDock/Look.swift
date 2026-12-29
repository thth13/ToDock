import SwiftUI

extension Color {
    init(hex: UInt32, _ opacity: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
                  blue: Double(hex & 255) / 255, opacity: opacity)
    }
}

enum Palette {
    static let tasks: [(name: String, color: Color)] = [
        ("Coral", Color(hex: 0xff5a4e)), ("Yellow", Color(hex: 0xffd24a)), ("Aqua", Color(hex: 0x3fd0e0)),
        ("Violet", Color(hex: 0xa47bff)), ("Blue", Color(hex: 0x5b93ff)), ("Pink", Color(hex: 0xff7ac0)),
    ]
    static func task(_ i: Int) -> Color { tasks[abs(i) % tasks.count].color }

    struct TopicColor { let name: String; let base: UInt32; let glow: UInt32; let corner: UnitPoint }
    static let topics: [TopicColor] = [
        .init(name: "Indigo", base: 0x1d2a9c, glow: 0x7a4dff, corner: .topTrailing),
        .init(name: "Crimson", base: 0x8a1238, glow: 0xd6336c, corner: .bottomLeading),
        .init(name: "Teal", base: 0x0b4760, glow: 0x0c8074, corner: .bottomTrailing),
        .init(name: "Rust", base: 0x7d1f3c, glow: 0xc2500c, corner: .topLeading),
        .init(name: "Forest", base: 0x14492f, glow: 0x4c8a1c, corner: .topTrailing),
        .init(name: "Plum", base: 0x4a1a66, glow: 0xa8328f, corner: .bottomLeading),
        .init(name: "Ocean", base: 0x123f86, glow: 0x1f8bc4, corner: .topLeading),
        .init(name: "Graphite", base: 0x2b2d36, glow: 0x5d6272, corner: .bottomTrailing),
    ]
    private static func mix(_ a: UInt32, _ b: UInt32, _ part: Double) -> Color {
        func channel(_ shift: UInt32) -> Double { (Double(a >> shift & 255) * (1 - part) + Double(b >> shift & 255) * part) / 255 }
        return Color(.sRGB, red: channel(16), green: channel(8), blue: channel(0))
    }
    /// Background of a task or idea that belongs to a project or topic.
    static func tint(_ i: Int, _ theme: Theme, hover: Bool = false) -> Color {
        let c = topics[abs(i) % topics.count]
        return theme.glass ? mix(0xffffff, c.glow, hover ? 0.28 : 0.19) : mix(0x161617, c.glow, hover ? 0.48 : 0.36)
    }
    /// The same colour, readable as text and as a dot.
    static func label(_ i: Int, _ theme: Theme) -> Color {
        let c = topics[abs(i) % topics.count]
        return theme.glass ? mix(c.base, c.glow, 0.25) : mix(c.glow, 0xffffff, 0.55)
    }
    static func dot(_ i: Int) -> Color { mix(topics[abs(i) % topics.count].glow, 0xffffff, 0.15) }
    @ViewBuilder static func topic(_ i: Int) -> some View {
        let c = topics[abs(i) % topics.count]
        GeometryReader { geo in
            Color(hex: c.base).overlay(
                RadialGradient(colors: [Color(hex: c.glow), Color(hex: c.glow, 0)], center: c.corner,
                               startRadius: 0, endRadius: max(geo.size.width, geo.size.height) * 0.95))
        }
    }
}

struct Theme: Equatable {
    var glass = false
    var ink: Color { glass ? Color(hex: 0x210d1b) : .white }
    var mute: Color { glass ? Color(hex: 0x54424d) : Color(hex: 0x9a9aa0) }
    var card: Color { glass ? Color.white.opacity(0.94) : Color(hex: 0x161617) }
    var cardHover: Color { glass ? .white : Color(hex: 0x262628) }
    var box: Color { glass ? Color(hex: 0x7d6574) : Color(hex: 0x77777d) }
    var selected: Color { glass ? Color(hex: 0x210d1b) : Color(hex: 0x333336) }
    var action: Color { glass ? Color(hex: 0x210d1b) : .white }
    var onAction: Color { glass ? .white : .black }
    /// Where text is typed.
    var field: Color { glass ? .white : Color(hex: 0x1d1d1f) }
    /// Hairline around cards and fields.
    var line: Color { glass ? Color(hex: 0x210d1b, 0.13) : .white.opacity(0.09) }
    var fresh: Color { glass ? Color(hex: 0xffe9b8) : Color(hex: 0x3a3a3e) }
    var pop: Color { glass ? .white : Color(hex: 0x1f1f21) }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme() }
private struct ScaleKey: EnvironmentKey { static let defaultValue = 1.0 }
extension EnvironmentValues {
    var theme: Theme { get { self[ThemeKey.self] } set { self[ThemeKey.self] = newValue } }
    var textScale: Double { get { self[ScaleKey.self] } set { self[ScaleKey.self] = newValue } }
}

private struct TextSize: ViewModifier {
    @Environment(\.textScale) private var scale
    let size: Double, weight: Font.Weight
    func body(content: Content) -> some View { content.font(.system(size: size * scale, weight: weight)) }
}
extension View {
    /// Text that follows the size chosen in Settings.
    func text(_ size: Double, _ weight: Font.Weight = .regular) -> some View { modifier(TextSize(size: size, weight: weight)) }
}

/// Light see-through background of the glass style: Liquid Glass, or frosted glass before macOS 26.
/// The white in it keeps text readable over a dark or busy wallpaper.
struct Frost: View {
    var radius: Double
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect(.regular.tint(.white.opacity(0.42)), in: shape)
        } else {
            Blur(radius: radius)
                .overlay(shape.fill(Color(hex: 0xf1edf1, 0.6)))
                .overlay(shape.strokeBorder(.white.opacity(0.55), lineWidth: 1))
                .background {
                    // Only the shadow around the shape, nothing under the glass itself.
                    ZStack {
                        shape.fill(.black).shadow(color: .black.opacity(0.3), radius: 9, y: 3)
                        shape.fill(.black).blendMode(.destinationOut)
                    }
                    .compositingGroup()
                }
        }
    }
    private struct Blur: NSViewRepresentable {
        var radius: Double
        func makeNSView(context: Context) -> NSVisualEffectView {
            let view = NSVisualEffectView()
            view.material = .popover
            view.blendingMode = .behindWindow
            view.state = .active
            view.appearance = NSAppearance(named: .aqua)
            view.wantsLayer = true
            view.layer?.cornerCurve = .continuous
            view.layer?.masksToBounds = true
            return view
        }
        func updateNSView(_ view: NSVisualEffectView, context: Context) { view.layer?.cornerRadius = radius }
    }
}

/// The black panel: rounded on the inside, flowing into the screen edge with hollow corners.
struct EdgeShape: Shape {
    var edge: Edge
    var ear: Double
    var radius: Double
    var animatableData: AnimatablePair<Double, Double> {
        get { .init(ear, radius) }
        set { ear = newValue.first; radius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        // Drawn as if the edge were on the right, then turned.
        let top = edge == .top || edge == .bottom
        let w = top ? rect.height : rect.width, h = top ? rect.width : rect.height
        let e = min(ear, w / 2, h / 4), r = max(0, min(radius, h / 2 - e, w - e)), k = 0.4477
        func p(_ x: Double, _ y: Double) -> CGPoint {
            switch edge {
            case .trailing: return CGPoint(x: rect.minX + x, y: rect.minY + y)
            case .leading: return CGPoint(x: rect.maxX - x, y: rect.minY + y)
            case .top: return CGPoint(x: rect.minX + y, y: rect.maxY - x)
            case .bottom: return CGPoint(x: rect.minX + y, y: rect.minY + x)
            }
        }
        var path = Path()
        path.move(to: p(w, 0))
        path.addCurve(to: p(w - e, e), control1: p(w, e * (1 - k)), control2: p(w - e * k, e))
        path.addLine(to: p(r, e))
        path.addCurve(to: p(0, e + r), control1: p(r * k, e), control2: p(0, e + r * k))
        path.addLine(to: p(0, h - e - r))
        path.addCurve(to: p(r, h - e), control1: p(0, h - e - r * k), control2: p(r * k, h - e))
        path.addLine(to: p(w - e, h - e))
        path.addCurve(to: p(w, h), control1: p(w - e * k, h - e), control2: p(w, h - e * (1 - k)))
        path.closeSubpath()
        return path
    }
}

struct Pressable: ButtonStyle {
    var scale = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
