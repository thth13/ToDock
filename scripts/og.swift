// The picture people see when a link to the site is shared: og <icon.png> <out.jpg>. Compile together with Scene, SceneData and HutoFlow.
import SwiftUI
enum Landscape: String { case auto, morning, day, sunset, night }
extension Color { init(hex: UInt32) { self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) } }
struct Card: View {
    let icon: NSImage
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(hex: 0x6d2750)
            LandscapeView(phase: .sunset).frame(width: 1260).offset(y: 150).frame(width: 1200, height: 630)
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 20) { Image(nsImage: icon).resizable().frame(width: 96, height: 96); Text("ToDock").font(.system(size: 46, weight: .regular)) }
                Text("A to-do list that folds\ninto the edge of your Mac").font(.system(size: 64, weight: .light)).lineSpacing(2)
            }.padding(64)
        }
        .overlay(alignment: .bottomTrailing) { ByHutoFlow(size: 24).opacity(0.65).padding(40) }
        .foregroundStyle(.white).frame(width: 1200, height: 630).clipped()
    }
}
@main enum Draw { @MainActor static func main() {
    let r = ImageRenderer(content: Card(icon: NSImage(contentsOfFile: CommandLine.arguments[1])!)); r.scale = 1
    try! NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .jpeg, properties: [.compressionFactor: 0.88])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
} }
