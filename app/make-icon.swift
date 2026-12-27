// Draws the app icon: three bars on dark glass. Run by build.sh.
import SwiftUI

struct IconView: View {
    private let plate = RoundedRectangle(cornerRadius: 186, style: .continuous)
    private let bars: [(Color, Double)] = [
        (Color(red: 1, green: 0.36, blue: 0.32), 456), (Color(red: 1, green: 0.82, blue: 0.3), 456), (Color(red: 0.55, green: 0.9, blue: 0.77), 286)]

    var body: some View {
        ZStack {
            plate.fill(LinearGradient(colors: [Color(white: 0.21), Color(white: 0.085), Color(white: 0.045)], startPoint: .top, endPoint: .bottom))
            // Light falling on the glass from above, and a faint glow of the bars from inside.
            plate.fill(RadialGradient(colors: [.white.opacity(0.2), .clear], center: .init(x: 0.26, y: -0.08), startRadius: 0, endRadius: 620))
            stack.blur(radius: 80).opacity(0.36)
            stack
            plate.strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.07), .white.opacity(0.03), .white.opacity(0.2)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 5)
        }
        .frame(width: 824, height: 824)
        .clipShape(plate)
        .compositingGroup()
        .shadow(color: .black.opacity(0.3), radius: 14, y: 10)
        .frame(width: 1024, height: 1024)
    }

    private var stack: some View {
        VStack(alignment: .leading, spacing: 62) {
            ForEach(bars.indices, id: \.self) { i in
                Capsule().fill(bars[i].0)
                    .overlay(Capsule().fill(LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: .top, endPoint: .center)))
                    .frame(width: bars[i].1, height: 84)
            }
        }
        .frame(width: 456, alignment: .leading)
    }
}

@main enum MakeIcon {
    @MainActor static func main() throws {
        let out = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let r = ImageRenderer(content: IconView())
                r.scale = Double(size * scale) / 1024
                let rep = NSBitmapImageRep(cgImage: r.cgImage!)
                try rep.representation(using: .png, properties: [:])!
                    .write(to: out.appendingPathComponent("icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
            }
        }
    }
}
