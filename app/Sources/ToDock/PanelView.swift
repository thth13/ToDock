import SwiftUI

struct PanelRoot: View {
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var settings: Settings

    var body: some View {
        Group {
            if model.layout.centered { CenterPanel() } else if model.layout.style == .glass { GlassPanel() } else { InkPanel() }
        }
        .environment(\.theme, Theme(glass: model.layout.style == .glass))
        .environment(\.textScale, settings.p.textScale)
        .environment(\.colorScheme, model.layout.style == .glass ? .light : .dark)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: model.layout.centered ? .center : Alignment(model.layout.edge))
    }
}

extension Alignment {
    init(_ edge: Edge) {
        switch edge {
        case .leading: self = .leading
        case .trailing: self = .trailing
        case .top: self = .top
        case .bottom: self = .bottom
        }
    }
}

enum Metrics {
    static let ear = 26.0, tabEar = 10.0
    static let glassGap = 14.0, glassHandle = 18.0
    /// The little plate that stays when the panel is away: thickness and length.
    static let tab = CGSize(width: 20, height: 92)
    /// At the top the plate is a small pill below the menu bar, or the camera housing made a little deeper to fit the marks.
    static func topPlate(_ notch: CGSize, hover: Bool) -> CGSize {
        notch.height > 0 ? CGSize(width: notch.width + 2 * notchEar + (hover ? 12 : 4), height: notch.height + (hover ? 13 : 9))
                         : CGSize(width: tab.height + (hover ? 16 : 0), height: hover ? 17 : 13)
    }
    static let notchEar = 6.0
    /// Between the menu bar and a panel that floats below it.
    static let gap = 6.0
    static let open = Animation.smooth(duration: 0.36)
    static let close = Animation.smooth(duration: 0.28)
}

/// One small bar per open task, in the task's colour.
struct TabMarks: View {
    @EnvironmentObject var store: Store
    var horizontal = false
    var glass = false

    var body: some View {
        let tasks = Array(store.today.prefix(5))
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(VStackLayout(spacing: 5))
        layout {
            if tasks.isEmpty { mark(glass ? Color(hex: 0x210d1b, 0.4) : .white.opacity(0.4)) }
            ForEach(tasks) { mark(store.color(of: $0)) }
        }
        .animation(.smooth, value: tasks.map(\.id))
    }
    private func mark(_ color: Color) -> some View {
        Capsule().fill(color).frame(width: horizontal ? 9 : 8, height: horizontal ? 4 : 4)
            .overlay { if glass { Capsule().strokeBorder(.black.opacity(0.25), lineWidth: 0.5) } }
    }
}

/// Edge and island: a single black shape that shrinks into the plate.
/// Keep the content at its full size and reveal it inside the expanding background.
private struct InkPanel: View {
    @EnvironmentObject var fold: Fold
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let open = fold.isOpen, edge = model.layout.edge, top = edge == .top, floating = model.layout.floating
        let body = model.layout.size, notch = model.layout.notch
        let ear = floating ? 0 : open ? Metrics.ear : top ? Metrics.notchEar : Metrics.tabEar
        let shape = PanelShape(floating: floating, edge: EdgeShape(edge: edge, ear: ear, radius: open ? 36 : floating ? 7 : 10))
        let plate = top ? Metrics.topPlate(notch, hover: fold.tabHover)
                        : CGSize(width: Metrics.tab.width + (fold.tabHover ? 7 : 0), height: Metrics.tab.height + (fold.tabHover ? 8 : 0) + 2 * Metrics.tabEar)
        let size = open ? CGSize(width: body.width + (top ? 2 * ear : 0), height: body.height + (top ? notch.height : 2 * ear)) : plate

        ZStack(alignment: Alignment(edge)) {
            Color.black
                .contentShape(shape)
                .onTapGesture { if !model.isOpen { model.show() } }
                .modifier(TabAccessibility(open: open, count: store.today.count) { model.show() })
                .overlay(alignment: Alignment(edge)) {
                    PanelContent()
                        .frame(width: body.width, height: body.height)
                        .padding(.top, notch.height)
                        .opacity(open ? 1 : 0)
                        .animation(open ? .easeOut(duration: 0.18).delay(still ? 0 : 0.09) : .easeOut(duration: 0.08), value: open)
                        .allowsHitTesting(open)
                        .accessibilityHidden(!open)
                }
                .clipShape(shape)
                .overlay { if floating { shape.stroke(.white.opacity(0.14), lineWidth: 1) } }
                .frame(width: size.width, height: size.height)
                .animation(still ? .easeOut(duration: 0.12) : open ? Metrics.open : Metrics.close, value: open)
                .animation(.snappy(duration: 0.22), value: fold.tabHover)
            // Always in the frame of the plate, never of the growing panel: they stay where they are and fade.
            TabMarks(horizontal: top)
                .padding(.bottom, notch.height > 0 ? 4 : 0)
                .frame(width: plate.width, height: plate.height, alignment: notch.height > 0 ? .bottom : .center)
                .animation(.snappy(duration: 0.22), value: fold.tabHover)
                .opacity(open ? 0 : 1).allowsHitTesting(false)
                .animation(.easeOut(duration: open ? 0.07 : 0.12).delay(open || still ? 0 : 0.18), value: open)
        }
        .padding(.top, floating ? Metrics.gap : 0)
        .accessibilityElement(children: .contain)
    }
}

/// Hangs from an edge of the screen, or floats just below the menu bar.
private struct PanelShape: Shape {
    let floating: Bool
    var edge: EdgeShape
    var animatableData: EdgeShape.AnimatableData {
        get { edge.animatableData }
        set { edge.animatableData = newValue }
    }
    func path(in rect: CGRect) -> Path {
        guard floating else { return edge.path(in: rect) }
        return Path(roundedRect: rect, cornerRadius: min(edge.radius, rect.height / 2), style: .continuous)
    }
}

/// The same panel in the middle of the screen, called up by its shortcut.
private struct CenterPanel: View {
    @EnvironmentObject var fold: Fold
    @EnvironmentObject var model: PanelModel
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let open = fold.isOpen, size = model.layout.size, shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        Group {
            if model.layout.style == .glass {
                GlassStack().frame(maxHeight: size.height).foregroundStyle(Theme(glass: true).ink)
            } else {
                PanelContent().frame(width: size.width, height: size.height)
                    .background(shape.fill(.black)).clipShape(shape)
                    .overlay(shape.strokeBorder(.white.opacity(0.1), lineWidth: 1))
                    .shadow(color: .black.opacity(0.5), radius: 26, y: 12)
            }
        }
        .offset(y: open || still ? 0 : -14).opacity(open ? 1 : 0)
        .allowsHitTesting(open).accessibilityHidden(!open)
        .animation(.smooth(duration: 0.22), value: open)
    }
}

/// The plate reads as one button. No branching on `open` here: that would rebuild the panel and kill its animation.
private struct TabAccessibility: ViewModifier {
    let open: Bool, count: Int
    let action: () -> Void
    func body(content: Content) -> some View {
        content.overlay {
            Color.clear
                .accessibilityElement()
                .accessibilityLabel("Show tasks, \(count) for today")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { action() }
                .accessibilityHidden(open)
                .allowsHitTesting(false)
        }
    }
}

/// Glass: separate light cards that slide away one after another.
private struct GlassPanel: View {
    @EnvironmentObject var fold: Fold
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var store: Store

    var body: some View {
        let open = fold.isOpen, edge = model.layout.edge
        ZStack(alignment: Alignment(edge)) {
            GlassStack(slides: true)
                .overlay(alignment: edge == .leading ? .trailing : .leading) {
                    HideHandle(vertical: true).offset(x: edge == .leading ? Metrics.glassHandle : -Metrics.glassHandle)
                        .opacity(open ? 1 : 0)
                }
                .padding(edge == .leading ? .leading : .trailing, Metrics.glassGap)
                .frame(maxHeight: model.layout.size.height)
                .allowsHitTesting(open)
                .accessibilityHidden(!open)

            TabMarks(glass: true)
                .frame(width: Metrics.tab.width + (fold.tabHover ? 5 : 0), height: Metrics.tab.height + (fold.tabHover ? 8 : 0))
                .background(Frost(radius: 10))
                .contentShape(Rectangle())
                .onTapGesture { model.show() }
                .modifier(TabAccessibility(open: open, count: store.today.count) { model.show() })
                .padding(edge == .leading ? .leading : .trailing, 5)
                .offset(x: open ? (edge == .leading ? -40 : 40) : 0)
                .animation(.smooth(duration: 0.24).delay(open ? 0 : 0.14), value: open)
                .animation(.snappy(duration: 0.22), value: fold.tabHover)
        }
        .foregroundStyle(Theme(glass: true).ink)
    }
}

private struct GlassStack: View {
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var settings: Settings
    @Environment(\.accessibilityReduceMotion) private var still
    /// Each card leaves on its own. In the middle of the screen they stay together.
    var slides = false
    @State private var listHeight = 400.0

    var body: some View {
        VStack(spacing: 10) {
            if settings.p.showCard {
                Card().frame(height: 194).clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous)).modifier(away(0))
            }
            VStack(spacing: 0) {
                Composer().padding(EdgeInsets(top: 12, leading: 12, bottom: 0, trailing: 12))
                ScrollView {
                    PanelList().padding(.horizontal, 12).padding(.bottom, 14)
                        .onGeometryChange(for: Double.self) { $0.size.height } action: { listHeight = $0 }
                }
                .scrollIndicators(.never)
                .frame(maxHeight: listHeight)
            }
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .background(Frost(radius: 30))
            .modifier(away(1))
            if settings.p.showPlayer { PlayerView().modifier(away(2)) }
            PanelBar().modifier(away(3))
        }
        .frame(width: 360)
        .overlay(alignment: .center) { PanelOverlays() }
    }

    private func away(_ order: Int) -> Away {
        Away(slides: slides, distance: model.layout.edge == .leading ? -400 : 400, delay: still ? 0 : Double(order) * 0.03, still: still)
    }
    private struct Away: ViewModifier {
        @EnvironmentObject var fold: Fold
        let slides: Bool, distance: Double, delay: Double, still: Bool
        func body(content: Content) -> some View {
            let open = fold.isOpen || !slides
            content.offset(x: open || still ? 0 : distance).opacity(open || !still ? 1 : 0)
                .animation((open ? Metrics.open : Metrics.close).delay(delay), value: open)
        }
    }
}

// MARK: Content

private struct PanelContent: View {
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var settings: Settings

    var body: some View {
        let edge = model.layout.edge
        Group {
            if model.layout.style == .island { island } else { column }
        }
        .foregroundStyle(.white)
        .overlay(alignment: edge == .top ? .bottom : edge == .trailing ? .leading : .trailing) {
            if !model.layout.centered { HideHandle(vertical: edge != .top) }
        }
        .overlay { PanelOverlays() }
    }

    private var column: some View {
        VStack(spacing: 0) {
            if settings.p.showCard {
                Card().frame(height: model.layout.size.height < 560 ? 180 : 194)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .padding(EdgeInsets(top: 12, leading: 12, bottom: 0, trailing: 12))
            }
            list
            if settings.p.showPlayer { PlayerView().padding(EdgeInsets(top: 8, leading: 12, bottom: 0, trailing: 12)) }
            PanelBar().padding(EdgeInsets(top: 10, leading: 14, bottom: 14, trailing: 14))
        }
    }

    private var island: some View {
        HStack(spacing: 0) {
            if settings.p.showCard {
                Card(tall: true).frame(width: 286)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .padding(EdgeInsets(top: 8, leading: 14, bottom: 16, trailing: 0))
            }
            VStack(spacing: 0) {
                list
                if settings.p.showPlayer { PlayerView().padding(EdgeInsets(top: 8, leading: 12, bottom: 0, trailing: 14)) }
                PanelBar().padding(EdgeInsets(top: 10, leading: 14, bottom: 18, trailing: 16))
            }
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            Composer().padding(EdgeInsets(top: 12, leading: 12, bottom: 0, trailing: 12))
            ScrollView {
                PanelList().padding(EdgeInsets(top: 0, leading: 12, bottom: 12, trailing: 12))
            }
            .scrollIndicators(.never)
        }
    }
}

private struct PanelList: View {
    @EnvironmentObject var model: PanelModel
    var body: some View {
        switch model.tab {
        case .tasks: TasksList()
        case .ideas: IdeasList()
        }
    }
}

/// Things that float above the panel: limits, the topic and project form, the calendar and messages.
struct PanelOverlays: View {
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var theme

    var body: some View {
        let island = model.layout.style == .island
        ZStack {
            if model.showLimits || model.topicEditor != nil || model.dayFor != nil {
                Color.black.opacity(model.topicEditor != nil || model.dayFor != nil ? 0.35 : 0.001)
                    .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                    .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { model.showLimits = false; model.topicEditor = nil; model.dayFor = nil } }
                    .transition(.opacity)
            }
            if model.showLimits, settings.p.showCard {
                LimitsPop().frame(width: island ? 278 : 308)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: island ? .bottomLeading : .topTrailing)
                    .padding(island ? EdgeInsets(top: 0, leading: 18, bottom: 138, trailing: 0)
                                    : EdgeInsets(top: 128, leading: 0, bottom: 0, trailing: 12))
                    .transition(.scale(scale: 0.96, anchor: island ? .bottom : .top).combined(with: .opacity))
            }
            if let topic = model.topicEditor {
                TopicEditor(topic: topic, project: model.editsProject).id(topic.id)
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
            }
            if model.dayFor != nil {
                DayPop(today: store.dayKey, selected: model.pickedWhen) { model.pickDay($0) }
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
            }
            if let message = store.problem ?? model.toast {
                HStack(spacing: 14) {
                    Text(message).fixedSize(horizontal: false, vertical: true)
                    if store.problem != nil {
                        Button("OK") { store.problem = nil }.fontWeight(.semibold)
                    } else if store.canUndo {
                        Button("Undo") { withAnimation(.smooth(duration: 0.3)) { model.undo() } }.fontWeight(.semibold)
                    }
                }
                .buttonStyle(.plain).font(.system(size: 14)).foregroundStyle(theme.onAction)
                .padding(.horizontal, 18).padding(.vertical, 11)
                .background(theme.action, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
                .padding(.bottom, 76).padding(.horizontal, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: island ? .bottomTrailing : .bottom)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.22), value: model.topicEditor?.id)
        .animation(.snappy(duration: 0.22), value: model.dayFor)
        .animation(.snappy(duration: 0.25), value: model.toast)
    }
}

/// Settings, the Tasks / Ideas switch and the way to the big window.
private struct PanelBar: View {
    @EnvironmentObject var model: PanelModel
    @Environment(\.theme) private var theme

    var body: some View {
        HStack {
            round("slider.horizontal.3", "Settings") { model.openSettings(.look) }
            Spacer()
            HStack(spacing: 0) {
                segment("Tasks", .tasks)
                segment("Ideas", .ideas)
            }
            .padding(3).background(plate(Capsule(), radius: 23))
            Spacer()
            round("calendar", "Open the calendar") { model.openCalendar() }
            round("arrow.up.left.and.arrow.down.right", "Open the big window") { model.openWindow() }
        }
        .foregroundStyle(theme.ink)
        .frame(height: 46)
    }

    @ViewBuilder private func plate(_ shape: some Shape, radius: Double) -> some View {
        if theme.glass { Frost(radius: radius) } else { shape.fill(theme.card) }
    }

    private func round(_ icon: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
                .frame(width: 46, height: 46).background(plate(Circle(), radius: 23)).contentShape(Circle())
        }
        .buttonStyle(Pressable()).help(title).accessibilityLabel(title)
    }

    private func segment(_ title: String, _ tab: PanelModel.Tab) -> some View {
        let on = model.tab == tab
        return Button {
            withAnimation(.snappy(duration: 0.22)) { model.tab = tab }
        } label: {
            Text(title).font(.system(size: 15))
                .foregroundStyle(on ? .white : theme.mute)
                .padding(.horizontal, 20).frame(height: 40)
                .background { if on { Capsule().fill(theme.selected) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Thin grip on the panel's inner side. Click it to send the panel away.
private struct HideHandle: View {
    @EnvironmentObject var model: PanelModel
    let vertical: Bool
    @State private var hover = false

    var body: some View {
        let glass = model.layout.style == .glass
        Button { model.hide() } label: {
            Capsule().fill((glass ? Color.white : .white).opacity(hover ? 0.95 : glass ? 0.65 : 0.28))
                .frame(width: vertical ? 4 : hover ? 54 : 44, height: vertical ? hover ? 54 : 44 : 4)
                .shadow(color: .black.opacity(glass ? 0.35 : 0), radius: 3)
                .frame(width: vertical ? 12 : 120, height: vertical ? 120 : 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.snappy(duration: 0.18), value: hover)
        .help("Hide the panel").accessibilityLabel("Hide the panel")
    }
}
