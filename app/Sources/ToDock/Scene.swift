import SwiftUI

enum Phase: String { case morning, day, sunset, night
    static func at(_ date: Date, _ choice: Landscape) -> Phase {
        if choice != .auto { return Phase(rawValue: choice.rawValue)! }
        switch Calendar.current.component(.hour, from: date) {
        case 5..<11: return .morning
        case 11..<17: return .day
        case 17..<21: return .sunset
        default: return .night
        }
    }
    var colors: [String: UInt32] {
        let names = ["sky", "sun", "far", "pd", "pl", "sd", "sl", "g1", "t1", "g2", "t2", "g3"]
        let values: [UInt32]
        switch self {
        case .morning: values = [0x5a6aa8, 0xffe0a3, 0x8a83b8, 0x5d5a94, 0xa77fa8, 0xb9b4dc, 0xffe9e0, 0x4a4a80, 0x3b3d6d, 0x30325c, 0x25274a, 0x1b1c38]
        case .day: values = [0x2a6fae, 0xfff0b8, 0x5c97c4, 0x2c5f86, 0x4684a8, 0xb5d2e8, 0xffffff, 0x2b6a66, 0x1f5450, 0x194641, 0x113531, 0x0b2724]
        case .sunset: values = [0x6d2750, 0xffb35c, 0xb8405c, 0x5a2450, 0xa13c5c, 0xc98aa8, 0xffd9c2, 0x4a1f47, 0x3b183b, 0x2f1331, 0x230d26, 0x18081b]
        case .night: values = [0x0f1c3f, 0xf4ecd0, 0x1f3560, 0x172a50, 0x25406e, 0x6f89b3, 0xb9cbe6, 0x142546, 0x0f1d39, 0x0c182f, 0x081124, 0x050b18]
        }
        return Dictionary(uniqueKeysWithValues: zip(names, values))
    }
}

struct LandscapeView: View {
    var phase: Phase

    /// Parsed once: the paths only hold straight lines.
    private static let paths: [(String, Path)] = SceneData.layers.map { name, data in
        var path = Path()
        for part in data.split(separator: "M") {
            let points = part.replacingOccurrences(of: "Z", with: "").split(separator: "L").compactMap { pair -> CGPoint? in
                let xy = pair.split(separator: " ").compactMap { Double($0) }
                return xy.count == 2 ? CGPoint(x: xy[0], y: xy[1]) : nil
            }
            if points.count > 2 { path.addLines(points); path.closeSubpath() }
        }
        return (name, path)
    }
    private static let stars: Path = {
        var path = Path()
        for (x, y) in SceneData.stars { path.addEllipse(in: CGRect(x: x - 0.6, y: y - 0.6, width: 1.2, height: 1.2)) }
        return path
    }()

    private struct Placed: Shape {
        let source: Path
        func path(in rect: CGRect) -> Path {
            // Fills the card and stays on its bottom edge.
            let s = max(rect.width / 360, rect.height / 180)
            return source.applying(CGAffineTransform(a: s, b: 0, c: 0, d: s, tx: rect.midX - 180 * s, ty: rect.maxY - 180 * s))
        }
    }

    private var orb: CGPoint {
        switch phase {
        case .night: return CGPoint(x: 189, y: 87)
        case .day: return CGPoint(x: 190, y: 88)
        default: return CGPoint(x: 194, y: 96)
        }
    }
    private func circle(_ x: Double, _ y: Double, _ r: Double) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }

    var body: some View {
        let c = phase.colors
        ZStack {
            Color(hex: c["sky"]!)
            Placed(source: Self.stars).fill(Color(hex: 0xdfe8ff)).opacity(phase == .night ? 1 : 0)
            ForEach(Array(Self.paths.enumerated()), id: \.offset) { _, layer in
                if layer.0 == "orb" {
                    Placed(source: circle(orb.x, orb.y, 17)).fill(Color(hex: c["sun"]!))
                    Placed(source: circle(orb.x - 8, orb.y - 6, 15)).fill(Color(hex: c["sky"]!)).opacity(phase == .night ? 1 : 0)
                } else {
                    Placed(source: layer.1).fill(Color(hex: c[layer.0]!))
                }
            }
        }
        .animation(.easeInOut(duration: 1.2), value: phase)
        .accessibilityHidden(true)
    }
}
