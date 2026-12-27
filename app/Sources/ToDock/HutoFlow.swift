import SwiftUI

/// The HutoFlow name, drawn as outlines: no font needed. Same drawing as brand/hutoflow.svg.
/// The file depends on nothing else, so it can be copied into another HutoFlow app as it is.
struct HutoFlowLogo: View {
    var height: CGFloat = 16

    var body: some View {
        Lettering().fill(style: FillStyle(eoFill: true))
            .frame(width: height * 172.2 / 31.3, height: height)
            .accessibilityElement().accessibilityLabel("HutoFlow")
    }

    private struct Lettering: Shape {
        func path(in rect: CGRect) -> Path {
            let s = rect.height / 31.3
            return HutoFlowLogo.letters.applying(CGAffineTransform(a: s, b: 0, c: 0, d: s, tx: rect.minX - 5.6 * s, ty: rect.minY))
        }
    }

    /// Reads the commands the drawing uses: M, L, C and Z.
    private static let letters: Path = {
        var path = Path(), rest = Substring(drawing)
        while let command = rest.popFirst() {
            let end = rest.firstIndex(where: \.isLetter) ?? rest.endIndex
            let n = rest[..<end].split(separator: " ").compactMap { Double($0) }
            rest = rest[end...]
            func point(_ i: Int) -> CGPoint { CGPoint(x: n[i], y: n[i + 1]) }
            switch command {
            case "M": path.move(to: point(0))
            case "L": path.addLine(to: point(0))
            case "Z": path.closeSubpath()
            default: path.addCurve(to: point(4), control1: point(0), control2: point(2))
            }
        }
        return path
    }()
    private static let drawing = "M5.6 0L11.1 0L11.1 11.7L25 11.7L25 0L30.5 0L30.5 19.5C30.5 24.5 33 28.6 37 30.5L35.4 30.5C29.2 30.5 25 25.8 25 19.5L25 16.7L11.1 16.7L11.1 30.5L5.6 30.5ZM33 8.3L38.4 8.3L38.4 20.9C38.4 23.8 40.4 25.9 43.2 25.9C46 25.9 48 23.8 48 20.9L48 8.3L53.4 8.3L53.4 20.3C53.4 26.2 49 30.6 43.2 30.6C37.4 30.6 33 26.2 33 20.3ZM55.5 2.1L60.9 2.1L60.9 8.3L66.9 8.3L66.9 13L60.9 13L60.9 22.4C60.9 24.8 62 26 64.4 26L67.1 26L67.1 30.5L63.9 30.5C58.7 30.5 55.5 27.4 55.5 22.2ZM90.4 19.6C90.4 26.06 85.16 31.3 78.7 31.3C72.24 31.3 67 26.06 67 19.6C67 13.14 72.24 7.9 78.7 7.9C85.16 7.9 90.4 13.14 90.4 19.6ZM85 19.6C85 23.36 82.18 26.4 78.7 26.4C75.22 26.4 72.4 23.36 72.4 19.6C72.4 15.84 75.22 12.8 78.7 12.8C82.18 12.8 85 15.84 85 19.6ZM92.2 30.5L92.2 7C92.2 2.6 95 0 99.2 0L113 0L113 4.4L101 4.4C98.8 4.4 97.8 5.4 97.8 7.6L97.8 12.3L111 12.3L111 17L97.8 17L97.8 30.5ZM114.2 0L119.6 0L119.6 19.5C119.6 24.5 121.9 28.6 125.6 30.5L124.4 30.5C118.3 30.5 114.2 25.8 114.2 19.5ZM144.8 19.6C144.8 26.06 139.56 31.3 133.1 31.3C126.64 31.3 121.4 26.06 121.4 19.6C121.4 13.14 126.64 7.9 133.1 7.9C139.56 7.9 144.8 13.14 144.8 19.6ZM139.4 19.6C139.4 23.36 136.58 26.4 133.1 26.4C129.62 26.4 126.8 23.36 126.8 19.6C126.8 15.84 129.62 12.8 133.1 12.8C136.58 12.8 139.4 15.84 139.4 19.6ZM143.6 8.3L149.3 8.3L153.6 22.6L158 8.3L163.6 8.3L168 22.6L172.2 8.3L177.8 8.3L170.9 30.5L165.2 30.5L160.8 16.4L156.3 30.5L150.6 30.5Z"
}

/// The signature: small and grey, for a corner. The name of the app itself always comes first.
struct ByHutoFlow: View {
    var size: CGFloat = 11

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.36) {
            Text("by").font(.system(size: size))
            HutoFlowLogo(height: size * 0.82).alignmentGuide(.firstTextBaseline) { $0[.bottom] - size * 0.02 }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("by HutoFlow")
    }
}
