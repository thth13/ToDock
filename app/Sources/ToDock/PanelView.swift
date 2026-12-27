import SwiftUI

struct PanelRoot: View {
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var settings: Settings

    var body: some View {
        Group {
            if model.layout.style == .glass { GlassPanel() } else { InkPanel() }
        }
        .environment(\.theme, Theme(glass: model.layout.style == .glass))
        .environment(\.textScale, settings.p.textScale)
        .environment(\.colorScheme, model.layout.style == .glass ? .light : .dark)
        // Zero minimums keep content pinned to the edge when the window shrinks to the plate.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: Alignment(model.layout.edge))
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
    static let open = Animation.smooth(duration: 0.46)
    static let close = Animation.smooth(duration: 0.38)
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
            ForEach(tasks) { mark(Palette.task($0.color)) }
        }
        .animation(.smooth, value: tasks.map(\.id))
    }
    private func mark(_ color: Color) -> some View {
        Capsule().fill(color).frame(width: horizontal ? 9 : 8, height: horizontal ? 4 : 4)
            .overlay { if glass { Capsule().strokeBorder(.black.opacity(0.25), lineWidth: 0.5) } }
    }
}

/// Edge and island: a single black shape that shrinks into the plate.
private struct InkPanel: View {
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let open = model.isOpen, edge = model.layout.edge, top = edge == .top
        let body = model.layout.size
        let ear = open ? Metrics.ear : Metrics.tabEar
        let thick = Metrics.tab.width + (model.tabHover ? 7 : 0), long = Metrics.tab.height + (model.tabHover ? 8 : 0)
        let shape = EdgeShape(edge: edge, ear: ear, radius: open ? 36 : 10)
        let size = open
            ? CGSize(width: body.width + (top ? 2 * ear : 0), height: body.height + (top ? 0 : 2 * ear))
            : CGSize(width: top ? long + 2 * ear : thick, height: top ? thick : long + 2 * ear)

        ZStack {
            PanelContent()
                .frame(width: body.width, height: body.height)
                .opacity(open ? 1 : 0)
                .allowsHitTesting(open)
                .accessibilityHidden(!open)
                .frame(width: size.width, height: size.height, alignment: inner(edge))
            if !open {
                TabMarks(horizontal: top)
                    .transition(.opacity.animation(.easeOut(duration: 0.2)))
            }
        }
        .frame(width: size.width, height: size.height)
        .background(shape.fill(.black))
        .clipShape(shape)
        .contentShape(shape)
        .onTapGesture { if !model.isOpen { model.show() } }
        .accessibilityElement(children: .contain)
        .modifier(TabAccessibility(open: open, count: store.today.count) { model.show() })
        .animation(still ? .easeOut(duration: 0.12) : open ? Metrics.open : Metrics.close, value: open)
        .animation(.snappy(duration: 0.22), value: model.tabHover)
    }

    /// Content stays with the moving side of the shape, so it slides out of the edge.
    private func inner(_ edge: Edge) -> Alignment {
        switch edge {
        case .trailing: return .leading
        case .leading: return .trailing
        case .top: return .bottom
        case .bottom: return .top
        }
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
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var listHeight = 400.0

    var body: some View {
        let open = model.isOpen, edge = model.layout.edge
        ZStack(alignment: Alignment(edge)) {
            VStack(spacing: 10) {
                if settings.p.showCard {
                    Card().frame(height: 194).clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous)).modifier(away(0))
                }
                ScrollView {
                    PanelList().padding(.horizontal, 12).padding(.bottom, 14)
                        .onGeometryChange(for: Double.self) { $0.size.height } action: { listHeight = $0 }
                }
                .scrollIndicators(.never)
                .frame(maxHeight: listHeight)
                .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                .background(Frost(radius: 30))
                .modifier(away(1))
                if settings.p.showPlayer { PlayerView().modifier(away(2)) }
                PanelBar().modifier(away(3))
            }
            .frame(width: 360)
            .overlay(alignment: .center) { PanelOverlays() }
            .overlay(alignment: edge == .leading ? .trailing : .leading) {
                HideHandle(vertical: true).offset(x: edge == .leading ? Metrics.glassHandle : -Metrics.glassHandle)
                    .opacity(open ? 1 : 0)
            }
            .padding(edge == .leading ? .leading : .trailing, Metrics.glassGap)
            .frame(maxHeight: model.layout.size.height)
            .allowsHitTesting(open)
            .accessibilityHidden(!open)

            TabMarks(glass: true)
                .frame(width: Metrics.tab.width + (model.tabHover ? 5 : 0), height: Metrics.tab.height + (model.tabHover ? 8 : 0))
                .background(Frost(radius: 10))
                .contentShape(Rectangle())
                .onTapGesture { model.show() }
                .modifier(TabAccessibility(open: open, count: store.today.count) { model.show() })
                .padding(edge == .leading ? .leading : .trailing, 5)
                .offset(x: open ? (edge == .leading ? -40 : 40) : 0)
                .animation(.smooth(duration: 0.3).delay(open ? 0 : 0.22), value: open)
                .animation(.snappy(duration: 0.22), value: model.tabHover)
        }
        .foregroundStyle(Theme(glass: true).ink)
    }

    private func away(_ order: Int) -> Away {
        Away(open: model.isOpen, distance: model.layout.edge == .leading ? -400 : 400, delay: still ? 0 : Double(order) * 0.045, still: still)
    }
    private struct Away: ViewModifier {
        let open: Bool, distance: Double, delay: Double, still: Bool
        func body(content: Content) -> some View {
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
        .overlay(alignment: edge == .top ? .bottom : edge == .trailing ? .leading : .trailing) { HideHandle(vertical: edge != .top) }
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
        ScrollView {
            PanelList().padding(EdgeInsets(top: 4, leading: 12, bottom: 12, trailing: 12))
        }
        .scrollIndicators(.never)
    }
}

private struct PanelList: View {
    @EnvironmentObject var model: PanelModel
    var body: some View {
        switch model.tab {
        case .tasks: TasksList()
        case .ideas: IdeasList(wide: model.layout.style == .island)
        }
    }
}

/// Things that float above the panel: limits, the topic and project form, the calendar and messages.
private struct PanelOverlays: View {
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

/// Settings, the Tasks / Ideas switch and the add button. Adding turns the whole bar into a field.
private struct PanelBar: View {
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var theme
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            if model.adding { field.transition(.opacity) } else { buttons.transition(.opacity) }
        }
        .frame(height: 46)
        .animation(.snappy(duration: 0.22), value: model.adding)
    }

    @ViewBuilder private func plate(_ shape: some Shape, radius: Double) -> some View {
        if theme.glass { Frost(radius: radius) } else { shape.fill(theme.card) }
    }

    private var buttons: some View {
        HStack {
            Button { model.openSettings(.look) } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 15, weight: .medium))
                    .frame(width: 46, height: 46).background(plate(Circle(), radius: 23)).contentShape(Circle())
            }
            .help("Settings").accessibilityLabel("Settings")
            Spacer()
            HStack(spacing: 0) {
                segment("Tasks", .tasks)
                segment("Ideas", .ideas)
            }
            .padding(3).background(plate(Capsule(), radius: 23))
            Spacer()
            Button { model.adding = true } label: {
                Image(systemName: "plus").font(.system(size: 18, weight: .medium)).foregroundStyle(theme.onAction)
                    .frame(width: 46, height: 46).background(theme.action, in: Circle()).contentShape(Circle())
            }
            .help(model.tab == .tasks ? "New task" : "New idea")
            .accessibilityLabel(model.tab == .tasks ? "New task" : "New idea")
        }
        .buttonStyle(Pressable())
        .foregroundStyle(theme.ink)
    }

    private func segment(_ title: String, _ tab: PanelModel.Tab) -> some View {
        let on = model.tab == tab
        return Button {
            withAnimation(.snappy(duration: 0.22)) { model.tab = tab; model.topic = nil; model.editing = nil }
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

    private var field: some View {
        HStack(spacing: 8) {
            TextField("", text: $model.draft, prompt: Text(prompt).foregroundStyle(theme.mute))
                .textFieldStyle(.plain).font(.system(size: 16)).focused($focused).onSubmit(add)
            if model.tab == .tasks {
                Menu {
                    DayMenu(when: model.draftWhen) { model.draftWhen = $0; focused = true } pick: { model.dayFor = .draft }
                } label: {
                    Text(Days.short(model.draftWhen, today: store.dayKey)).font(.system(size: 14))
                        .foregroundStyle(model.draftWhen == .today ? theme.mute : theme.ink)
                        .padding(.horizontal, 8).frame(height: 38).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("Day").accessibilityLabel("Day: \(Days.short(model.draftWhen, today: store.dayKey))")
            }
            Button(action: add) {
                Image(systemName: "arrow.up").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.onAction)
                    .frame(width: 38, height: 38).background(theme.action, in: Circle())
            }
            .buttonStyle(Pressable()).accessibilityLabel("Add")
        }
        .foregroundStyle(theme.ink)
        .padding(.leading, 18).padding(.trailing, 4).frame(height: 46)
        .background(plate(Capsule(), radius: 23))
        .onAppear { DispatchQueue.main.async { focused = true } }
        .onChange(of: focused) { _, now in if !now, model.draft.isEmpty, model.dayFor == nil { model.adding = false } }
        .onChange(of: model.dayFor) { _, now in if now == nil { DispatchQueue.main.async { focused = true; Caret.toEnd() } } }
    }

    private var prompt: String {
        if model.tab == .tasks { return store.project(model.project).map { "New task in \($0.name)" } ?? "What needs doing?" }
        return store.topic(model.topic).map { "New idea in \($0.name)" } ?? "What’s on your mind?"
    }

    /// Stays open after adding, so several can go in one after another.
    private func add() {
        let text = model.draft
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { model.adding = false; model.draft = ""; return }
        withAnimation(.smooth(duration: 0.3)) {
            model.flash(model.tab == .tasks ? store.addTask(text, on: model.draftWhen, project: store.project(model.project)?.id) : store.addIdea(text, topic: model.topic))
        }
        model.draft = ""
        DispatchQueue.main.async { focused = true }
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
