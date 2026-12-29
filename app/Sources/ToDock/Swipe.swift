import SwiftUI

/// Two fingers sideways on the trackpad move a row aside and uncover its Edit and Delete buttons.
/// One per window, so only one row can be open at a time.
@MainActor
final class SwipeState: ObservableObject {
    static let reveal = 124.0

    @Published private(set) var id: UUID?
    /// How far the open row has moved; positive is to the right.
    @Published private(set) var x = 0.0
    /// The row under the pointer.
    var hovered: UUID?

    private enum Axis { case undecided, across, along }
    private var axis = Axis.along
    private var target: UUID?
    private var raw = 0.0, base = 0.0, last = 0.0
    private var total = CGSize.zero
    /// Events kept back until it is clear which way the fingers go.
    private var held: [NSEvent] = []
    private var monitor: Any?

    func watch(_ window: NSWindow) {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self, weak window] event in
            MainActor.assumeIsolated {
                guard let self, let window, event.window === window else { return event }
                // Fingers, not content: the row follows the hand whatever the scroll direction setting is.
                let sign = event.isDirectionInvertedFromDevice ? 1.0 : -1.0
                let step = CGSize(width: event.scrollingDeltaX * sign, height: event.scrollingDeltaY * sign)
                switch self.take(event.phase, event.momentumPhase, step) {
                case .pass: return event
                case .swallow: return nil
                case .hold: self.held.append(event); return nil
                case .release:
                    let events = self.held + [event]
                    self.held = []
                    events.forEach(window.sendEvent)
                    return nil
                }
            }
        }
    }

    func close() {
        guard id != nil else { return }
        withAnimation(.snappy(duration: 0.24)) { x = 0; id = nil }
    }

    enum Verdict { case pass, swallow, hold, release }

    /// Decides what happens to one scroll event. Separate from the event itself, so it can be tested.
    func take(_ phase: NSEvent.Phase, _ momentum: NSEvent.Phase, _ step: CGSize) -> Verdict {
        if !momentum.isEmpty { return axis == .across ? .swallow : .pass }
        // A plain mouse wheel.
        if phase.isEmpty { close(); return .pass }
        if phase.contains(.mayBegin) { begin(); return axis == .undecided ? .hold : .pass }
        if phase.contains(.began), held.isEmpty { begin() }
        if phase.contains(.ended) || phase.contains(.cancelled) {
            switch axis {
            case .along: return .pass
            case .across: settle(); return .swallow
            case .undecided: axis = .along; held = []; return .swallow
            }
        }
        switch axis {
        case .along: return .pass
        case .across: move(step.width); return .swallow
        case .undecided:
            total.width += step.width; total.height += step.height
            if max(abs(total.width), abs(total.height)) < 2 { return .hold }
            guard abs(total.width) > abs(total.height) else { axis = .along; close(); return .release }
            axis = .across; held = []
            if id != target { id = target; x = 0 }
            move(total.width)
            return .swallow
        }
    }

    private func begin() {
        held = []; total = .zero; last = 0; target = hovered
        axis = target == nil ? .along : .undecided
        base = id == target ? x : 0
        raw = base
    }

    private func move(_ dx: Double) {
        raw += dx
        if dx != 0 { last = dx }
        // Swiping an open row back only closes it.
        if base > 0 { raw = max(0, raw) } else if base < 0 { raw = min(0, raw) }
        let over = max(0, abs(raw) - Self.reveal)
        x = (min(abs(raw), Self.reveal) + over * 0.25) * (raw < 0 ? -1 : 1)
    }

    private func settle() {
        let outward = last * x >= 0
        if abs(x) > (outward ? 28 : Self.reveal * 0.85) {
            withAnimation(.snappy(duration: 0.24)) { x = x < 0 ? -Self.reveal : Self.reveal }
        } else { close() }
    }
}

/// Puts Edit and Delete behind a row.
struct Swipeable: ViewModifier {
    @EnvironmentObject var model: PanelModel
    let id: UUID
    let edit: () -> Void, delete: () -> Void

    func body(content: Content) -> some View {
        SwipeRow(swipe: model.swipe, id: id, edit: edit, delete: delete) { content }
    }
}

private struct SwipeRow<Content: View>: View {
    @ObservedObject var swipe: SwipeState
    @Environment(\.theme) private var theme
    let id: UUID
    let edit: () -> Void, delete: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        let x = swipe.id == id ? swipe.x : 0
        content
            .overlay { if x != 0 { Color.clear.contentShape(Rectangle()).onTapGesture { swipe.close() } } }
            .offset(x: x)
            .background(alignment: x < 0 ? .trailing : .leading) {
                if x != 0 {
                    HStack(spacing: 6) {
                        button("pencil", "Edit", theme.glass ? Color(hex: 0x6d5a67) : Color(hex: 0x4a4a50), edit)
                        button("trash", "Delete", Color(hex: 0xd92d3a), delete)
                    }
                    .frame(width: max(0, abs(x) - 6))
                }
            }
            .onHover { inside in if inside { swipe.hovered = id } else if swipe.hovered == id { swipe.hovered = nil } }
            .onDisappear { if swipe.hovered == id { swipe.hovered = nil } }
    }

    private func button(_ icon: String, _ title: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button { swipe.close(); action() } label: {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                .background(color, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .clipped().contentShape(Rectangle())
        }
        .buttonStyle(Pressable()).help(title).accessibilityLabel(title)
    }
}

/// The same actions for a mouse: they appear at the end of a row under the pointer.
struct RowTools<Items: View>: View {
    let name: String
    let edit: () -> Void, delete: () -> Void
    @ViewBuilder let menu: Items

    var body: some View {
        HStack(spacing: 0) {
            tool("pencil", "Edit", edit)
            tool("trash", "Delete", delete)
            Menu { menu } label: { Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).frame(width: 28, height: 28).contentShape(Rectangle()) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("More").accessibilityLabel("More actions for \(name)")
        }
    }
    private func tool(_ icon: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 13, weight: .medium)).frame(width: 28, height: 28).contentShape(Rectangle()) }
            .buttonStyle(Pressable(scale: 0.88)).help(title).accessibilityLabel("\(title): \(name)")
    }
}
