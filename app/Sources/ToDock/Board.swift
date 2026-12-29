import SwiftUI

/// The big window: every task and idea with room to read, search, sort and edit.
@MainActor
final class Board: NSObject, NSWindowDelegate {
    let model = PanelModel()
    var closed: () -> Void = {}
    private var window: NSWindow?
    private var monitor: Any?

    /// Also true while it is minimized.
    var isVisible: Bool { window.map { $0.isVisible || $0.isMiniaturized } ?? false }

    func toggle() { if window?.isKeyWindow == true { window?.performClose(nil) } else { show() } }

    /// Opens on the same list the panel was showing.
    func show(like other: PanelModel? = nil, calendar: Bool = false) {
        if let other {
            model.tab = other.tab; model.project = other.project; model.topic = other.topic
            if !other.draft.isEmpty {
                model.draft = other.draft; model.draftWhen = other.draftWhen
                model.draftProject = other.draftProject; model.draftTopic = other.draftTopic
                other.draft = ""
            }
        }
        if calendar { model.showCalendar = true }
        let window = window ?? make()
        Store.shared.removeDone(olderThan: Settings.shared.p.removeDoneAfter)
        model.isOpen = true
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
    }

    private func make() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Tasks and ideas"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        // The view draws the background: black, or glass that shows what is behind the window.
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentMinSize = NSSize(width: 720, height: 460)
        window.delegate = self
        let host = NSHostingView(rootView: BoardView()
            .environmentObject(model).environmentObject(Settings.shared).environmentObject(Store.shared).environmentObject(Limits.shared))
        host.sizingOptions = []
        window.contentView = host
        window.center()
        if !Place.isTest { window.setFrameAutosaveName("board") }
        model.hide = { [weak window] in window?.performClose(nil) }
        model.swipe.watch(window)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, event.window === self.window else { return event }
                return self.key(event) ? nil : event
            }
        }
        self.window = window
        return window
    }

    private func key(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53:
            // Escape never closes a real window.
            withAnimation(.snappy(duration: 0.2)) {
                if !model.escape() { if !model.search.isEmpty { model.search = "" } else { model.adding = false } }
            }
        case 3 where event.modifierFlags.contains(.command) && !model.showCalendar: model.note.close(); model.searching += 1
        case 20 where event.modifierFlags.contains(.command): model.showCalendar = true
        default: return model.key(event)
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        window?.endEditing(for: nil)
        model.note.drop()
        model.adding = false; model.editing = nil; model.topicEditor = nil; model.search = ""
        model.isOpen = false
        closed()
    }
}

struct BoardView: View {
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings

    var body: some View {
        let theme = Theme(glass: settings.p.style == .glass)
        HStack(spacing: 0) {
            BoardSide().frame(width: 220)
            if model.showCalendar { CalendarView(state: model.calendar) } else { BoardMain(note: model.note) }
        }
        // Tasks go from the list at the side into the calendar.
        .overlay(alignment: .topLeading) { FloatingLabel(state: model.calendar, pointer: model.calendar.pointer) }
        .coordinateSpace(name: CalendarView.space)
        .overlay { PanelOverlays() }
        .foregroundStyle(theme.ink)
        .background {
            if theme.glass { Frost(radius: 0) } else { Color(hex: 0x0c0c0d) }
        }
        .ignoresSafeArea()
        .environment(\.theme, theme)
        .environment(\.textScale, settings.p.textScale)
        .environment(\.colorScheme, theme.glass ? .light : .dark)
    }
}

/// Every list there is: tasks by project, ideas by topic.
private struct BoardSide: View {
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var theme

    var body: some View {
        let open = store.library.tasks.filter { !$0.isDone }
        VStack(spacing: 0) {
            BoardRow(title: "Calendar", icon: "calendar", on: model.showCalendar) { model.showCalendar = true }.padding(.horizontal, 10).padding(.top, 6)
            if model.showCalendar {
                // Its lists make room for the tasks themselves.
                VStack(spacing: 2) {
                    BoardLine(group: nil, topics: false, title: "All tasks", count: open.count)
                    BoardLine(group: nil, topics: true, title: "All ideas", count: store.library.ideas.count)
                }
                .padding(.horizontal, 10).padding(.top, 2).padding(.bottom, 6)
                Rectangle().fill(theme.line).frame(height: 1).padding(.horizontal, 16)
                CalendarTray(state: model.calendar)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        BoardLine(group: nil, topics: false, title: "All tasks", count: open.count)
                        ForEach(store.library.projects) { p in BoardLine(group: p, topics: false, title: p.name, count: open.filter { $0.project == p.id }.count) }
                        new("New project") { model.tab = .tasks; model.newProject() }
                        Color.clear.frame(height: 18)
                        BoardLine(group: nil, topics: true, title: "All ideas", count: store.library.ideas.count)
                        ForEach(store.library.topics) { t in BoardLine(group: t, topics: true, title: t.name, count: store.ideas(in: t.id).count) }
                        new("New topic") { model.tab = .ideas; model.newTopic() }
                    }
                    .padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 6)
                }
                .scrollIndicators(.never)
            }
            Button { model.openSettings(.look) } label: {
                Label("Settings", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
            }
            .buttonStyle(.plain).text(14).foregroundStyle(theme.mute).padding(10)
        }
        // Room for the window buttons.
        .padding(.top, 44)
        .background(theme.ink.opacity(0.045))
    }

    private func new(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: "plus").font(.system(size: 11, weight: .medium)).frame(width: 14)
                Text(title)
                Spacer(minLength: 0)
            }
            .text(14).foregroundStyle(theme.mute).padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct BoardLine: View {
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var store: Store
    let group: Topic?, topics: Bool, title: String, count: Int

    var body: some View {
        let shown = topics ? store.topic(model.topic) : store.project(model.project)
        let on = !model.showCalendar && (model.tab == .ideas) == topics && shown?.id == group?.id
        BoardRow(title: title, icon: topics ? "lightbulb" : "checklist", dot: group?.color, count: count, on: on) {
            withAnimation(.smooth(duration: 0.2)) {
                model.tab = topics ? .ideas : .tasks
                if topics { model.topic = group?.id } else { model.project = group?.id }
            }
        }
        .modifier(GroupDrop(group: group?.id, topics: topics, radius: 10))
        .contextMenu { if let group { GroupMenu(group: group, topics: topics) } }
    }
}

/// One line at the side: an icon or a project's dot, a name and how many are in it.
private struct BoardRow: View {
    @Environment(\.theme) private var theme
    let title: String, icon: String
    var dot: Int?
    var count = 0
    let on: Bool, action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Group {
                    if let dot { Circle().fill(Palette.dot(dot)).frame(width: 9, height: 9) }
                    else { Image(systemName: icon).font(.system(size: 13, weight: .medium)) }
                }
                .frame(width: 14)
                Text(title).lineLimit(1).fontWeight(dot == nil ? .medium : .regular)
                Spacer(minLength: 4)
                if count > 0 { Text("\(count)").foregroundStyle(theme.mute).monospacedDigit() }
            }
            .text(14).padding(.horizontal, 10).frame(height: 34)
            .background(theme.ink.opacity(on ? 0.13 : hover ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct BoardMain: View {
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var theme
    @ObservedObject var note: NoteState
    @FocusState private var searching: Bool

    var body: some View {
        let tasks = model.tab == .tasks
        let group = tasks ? store.project(model.project) : store.topic(model.topic)
        GeometryReader { geo in
            // Lines of text get hard to read when they are too long.
            let width = min(geo.size.width - 48, tasks ? 780 : 1240)
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text(group?.name ?? (tasks ? "All tasks" : "All ideas")).text(24, .medium).lineLimit(1).accessibilityAddTraits(.isHeader)
                    if let group {
                        Button { tasks ? model.editProject(group) : (model.topicEditor = group) } label: {
                            Image(systemName: "pencil").font(.system(size: 14, weight: .medium)).foregroundStyle(theme.mute).frame(width: 30, height: 30).contentShape(Rectangle())
                        }
                        .buttonStyle(Pressable()).help(tasks ? "Edit project" : "Edit topic").accessibilityLabel(tasks ? "Edit project" : "Edit topic")
                    }
                    Spacer(minLength: 12)
                    search(tasks)
                }
                .padding(.top, 26).padding(.bottom, 14)
                Composer()
                ScrollView {
                    Group {
                        if tasks { TasksList(chips: false) } else { IdeasList(chips: false, columns: max(1, Int(width / 310))).padding(.top, 14) }
                    }
                    .frame(width: width).padding(.bottom, 28).frame(maxWidth: .infinity)
                }
                .scrollIndicators(.never)
                // Scrolls from the empty sides too.
                .frame(width: geo.size.width)
            }
            .frame(width: width).frame(maxWidth: .infinity)
        }
        .opacity(note.expanded ? 0 : 1).scaleEffect(note.expanded ? 0.98 : 1)
        .allowsHitTesting(note.id == nil).accessibilityHidden(note.expanded)
        .overlay { NotePage(note: note) }
        .coordinateSpace(name: NoteState.space)
        .onChange(of: model.searching) { _, _ in searching = true }
    }

    private func search(_ tasks: Bool) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(theme.mute).accessibilityHidden(true)
            TextField("", text: $model.search, prompt: Text(tasks ? "Search tasks" : "Search ideas").foregroundStyle(theme.mute))
                .textFieldStyle(.plain).font(.system(size: 14)).focused($searching)
            if !model.search.isEmpty {
                Button { model.search = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 13)).foregroundStyle(theme.mute).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12).frame(width: 210, height: 34)
        .background(theme.field, in: Capsule()).overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
    }
}
