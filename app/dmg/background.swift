// Draws the picture behind the icons of the disk window: background.tiff at 1x and 2x.
import SwiftUI
enum Landscape: String { case auto, morning, day, sunset, night }
extension Color { init(hex: UInt32) { self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) } }

struct Picture: View {
    var body: some View {
        ZStack(alignment: .top) {
            LandscapeView(phase: .morning).frame(width: 800).offset(x: 80).frame(width: 640)
            // Finder writes icon names in black or white by the Mac's theme: this sky carries both.
            LinearGradient(stops: [.init(color: Color(hex: 0xa9b2dc), location: 0), .init(color: Color(hex: 0xa9b2dc).opacity(0.75), location: 0.55), .init(color: .clear, location: 0.8)], startPoint: .top, endPoint: .bottom)
            Text("Drag ToDock to Applications").font(.system(size: 17, weight: .regular)).foregroundStyle(Color(hex: 0x1b1c38)).padding(.top, 44)
            Path { p in
                p.move(to: .init(x: 282, y: 190)); p.addLine(to: .init(x: 356, y: 190))
                p.move(to: .init(x: 344, y: 178)); p.addLine(to: .init(x: 357, y: 190)); p.addLine(to: .init(x: 344, y: 202))
            }.stroke(Color(hex: 0x1b1c38), style: .init(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }.frame(width: 640, height: 400).overlay(alignment: .bottomTrailing) { ByHutoFlow().foregroundStyle(.white.opacity(0.55)).padding(.trailing, 16).padding(.bottom, 14) }.clipped()
    }
}
@main enum Draw {
    @MainActor static func main() {
        for scale in [1.0, 2.0] {
            let r = ImageRenderer(content: Picture()); r.scale = scale
            let rep = NSBitmapImageRep(cgImage: r.cgImage!); rep.size = NSSize(width: 640, height: 400)
            try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/bg\(Int(scale)).png"))
        }
    }
}
