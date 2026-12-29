import SwiftUI
import ServiceManagement

enum SettingsPage: String, CaseIterable, Identifiable {
    case look, behaviour, projects, topics, limits, shortcuts, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .look: "Appearance"
        case .behaviour: "Behavior"
        case .projects: "Projects"
        case .topics: "Topics"
        case .limits: "Limits"
        case .shortcuts: "Shortcuts"
        case .about: "About"
        }
    }
    var icon: String {
        switch self {
        case .look: "paintbrush.fill"
        case .behaviour: "sidebar.right"
        case .projects: "folder.fill"
        case .topics: "square.grid.2x2.fill"
        case .limits: "circle.dashed"
        case .shortcuts: "keyboard.fill"
        case .about: "info.circle.fill"
        }
    }
}

@MainActor
final class SettingsState: ObservableObject { @Published var page: SettingsPage? = .look }

struct SettingsView: View {
    @EnvironmentObject var state: SettingsState
    @EnvironmentObject var settings: Settings

    var body: some View {
        let theme = Theme(glass: settings.p.style == .glass)
        HStack(spacing: 0) {
            side(theme).frame(width: 200)
            Group {
                switch state.page ?? .look {
                case .look: LookPage()
                case .behaviour: BehaviourPage()
                case .projects: GroupsPage(topics: false)
                case .topics: GroupsPage(topics: true)
                case .limits: LimitsPage()
                case .shortcuts: ShortcutsPage()
                case .about: AboutPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .modifier(SettingsLook(theme: theme))
        .ignoresSafeArea()
    }

    private func side(_ theme: Theme) -> some View {
        VStack(spacing: 2) {
            ForEach(SettingsPage.allCases) { SideLine(page: $0) }
            Spacer(minLength: 0)
        }
        // Room for the window buttons.
        .padding(EdgeInsets(top: 50, leading: 10, bottom: 10, trailing: 10))
        .background(theme.ink.opacity(0.045))
    }
}

/// Colours and background, the same as in the big window.
struct SettingsLook: ViewModifier {
    let theme: Theme
    func body(content: Content) -> some View {
        content.foregroundStyle(theme.ink)
            .background { if theme.glass { Frost(radius: 0) } else { Color(hex: 0x0c0c0d) } }
            .environment(\.theme, theme).environment(\.colorScheme, theme.glass ? .light : .dark)
    }
}

private struct SideLine: View {
    @EnvironmentObject var state: SettingsState
    @Environment(\.theme) private var theme
    let page: SettingsPage
    @State private var hover = false

    var body: some View {
        let on = (state.page ?? .look) == page
        Button { state.page = page } label: {
            HStack(spacing: 10) {
                Image(systemName: page.icon).font(.system(size: 13, weight: .medium)).foregroundStyle(on ? theme.ink : theme.mute).frame(width: 18)
                Text(page.title)
                Spacer(minLength: 0)
            }
            .text(14).padding(.horizontal, 10).frame(height: 34)
            .background(theme.ink.opacity(on ? 0.13 : hover ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct LookPage: View {
    @EnvironmentObject var settings: Settings
    @Environment(\.theme) private var theme

    var body: some View {
        Page(title: "Appearance") {
            Block("Panel") {
                HStack(spacing: 18) {
                    ForEach(PanelStyle.allCases, id: \.self) { style in
                        StyleChoice(style: style, on: settings.p.style == style) { settings.p.style = style }
                    }
                }
                .padding(.vertical, 8)
                if settings.p.style != .island {
                    Choice("Side of the screen", settings.p.style == .glass ? $settings.p.glassSide : $settings.p.edgeSide, [("Left", .left), ("Right", .right)])
                    Choice("Position", $settings.p.position, [("Top", .top), ("Middle", .middle), ("Bottom", .bottom)])
                    LabeledContent("Height") {
                        Slider(value: $settings.p.panelHeight, in: 480...1000) { Text("Height") } minimumValueLabel: { Text("Short") } maximumValueLabel: { Text("Tall") }
                            .labelsHidden().font(.system(size: 13)).foregroundStyle(theme.mute).tint(theme.mute).frame(width: 260)
                    }
                }
            }
            Block("Show in the panel", note: "Limits are drawn on the clock picture. The player shows whatever macOS shows as Now Playing: music apps, YouTube and other sites.") {
                Toggle("Clock and picture", isOn: $settings.p.showCard)
                Toggle("Claude limits", isOn: $settings.p.showClaude).disabled(!settings.p.showCard)
                Toggle("ChatGPT and Codex limits", isOn: $settings.p.showChatGPT).disabled(!settings.p.showCard)
                Toggle("Music player", isOn: $settings.p.showPlayer)
            }
            Block("Text and lists") {
                Choice("Text size", $settings.p.textScale, [("Small", 0.9), ("Regular", 1.0), ("Large", 1.15)])
                Toggle("Compact rows", isOn: $settings.p.compactRows)
            }
            Block("Clock and picture") {
                Choice("Landscape", $settings.p.landscape, menu: true, [("Follows the time of day", .auto), ("Morning", .morning), ("Day", .day), ("Sunset", .sunset), ("Night", .night)])
                Choice("Clock", $settings.p.clock, [("Same as macOS", .system), ("24-hour", .h24), ("12-hour", .h12)])
                Toggle("Show the date", isOn: $settings.p.showDate)
            }
            .disabled(!settings.p.showCard)
            Block("Menu bar") { Toggle("Show the number of tasks for today", isOn: $settings.p.menuBarCount) }
        }
    }
}

/// Miniature of a screen with the panel in place.
private struct StyleChoice: View {
    let style: PanelStyle
    let on: Bool
    let action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack(alignment: style == .edge ? .trailing : style == .island ? .top : .leading) {
                    LinearGradient(colors: [Color(hex: 0x3a1078), Color(hex: 0xd0206a), Color(hex: 0xff6a3d)], startPoint: .topLeading, endPoint: .bottom)
                    switch style {
                    case .edge:
                        mini(card: .black, tile: .white.opacity(0.2)).padding(4).frame(width: 40, height: 66)
                            .background(.black, in: UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 8))
                    case .island:
                        HStack(spacing: 4) {
                            LandscapeView(phase: .sunset).frame(width: 26).clipShape(RoundedRectangle(cornerRadius: 4))
                            VStack(spacing: 3) { ForEach(0..<4) { _ in Capsule().fill(.white.opacity(0.2)).frame(height: 6) } }
                        }
                        .padding(5).frame(width: 90, height: 46)
                        .background(.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9))
                    case .glass:
                        mini(card: .white.opacity(0.8), tile: .white).frame(width: 36, height: 66).padding(.leading, 6)
                    }
                }
                .frame(height: 86)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.ink, lineWidth: on ? 2 : 0).padding(-4))
                Text(["edge": "Side", "island": "Top", "glass": "Glass"][style.rawValue]!).fontWeight(on ? .medium : .regular).foregroundStyle(on ? theme.ink : theme.mute)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).frame(maxWidth: .infinity)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func mini(card: Color, tile: Color) -> some View {
        VStack(spacing: 3) {
            LandscapeView(phase: .sunset).frame(height: 18).clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(spacing: 3) { ForEach(0..<4) { _ in Capsule().fill(tile).frame(height: 6) } }
                .padding(style == .glass ? 3 : 0).background(card, in: RoundedRectangle(cornerRadius: 4))
            Spacer(minLength: 0)
        }
    }
}

private struct BehaviourPage: View {
    @EnvironmentObject var settings: Settings
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Page(title: "Behavior") {
            Block("Showing and hiding") {
                Choice("Open the panel", $settings.p.openOn, [("On hover", .hover), ("On click", .click)])
                Choice("Hide it by itself", $settings.p.hideWhen, menu: true,
                       [("When the pointer leaves", .pointerLeaves), ("When I click elsewhere", .clickElsewhere), ("Never", .never)])
                Choice("Screen", $settings.p.followPointer, [("Main screen", false), ("Where the pointer is", true)])
                Toggle("Show over full-screen apps", isOn: $settings.p.overFullScreen)
            }
            Block("Completed tasks", note: "Checked each time the panel opens.") {
                Choice("Delete them", $settings.p.removeDoneAfter, menu: true, [("Never", 0), ("After a day", 1), ("After a week", 7), ("After a month", 30)])
            }
            Block("App") {
                Toggle("Open at login", isOn: Binding(get: { login }, set: setLogin))
                if let loginError { Text(loginError).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading) }
                LabeledContent("Your lists") {
                    Button("Show in Finder") {
                        let file = Place.folder.appendingPathComponent("library.json")
                        NSWorkspace.shared.activateFileViewerSelecting([FileManager.default.fileExists(atPath: file.path) ? file : Place.folder])
                    }
                }
                LabeledContent("ToDock") { Button("Quit") { NSApp.terminate(nil) } }
            }
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = "macOS did not allow this: \(error.localizedDescription)" }
        login = SMAppService.mainApp.status == .enabled
    }
}

/// Projects, or topics: rename, recolour, reorder, delete.
struct GroupsPage: View {
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var theme
    let topics: Bool
    @State private var name = ""
    @State private var deleting: Topic?
    @State private var dragging: UUID?

    private var kind: String { topics ? "topic" : "project" }
    private var groups: [Topic] { topics ? store.library.topics : store.library.projects }

    var body: some View {
        Page(title: topics ? "Topics" : "Projects") {
            Block(note: topics ? "Topics group your ideas. Drag to change the order." : "Projects group your tasks. Drag to change the order.") {
                if groups.isEmpty {
                    Text("No \(kind)s yet. Add the first one below.").foregroundStyle(theme.mute).frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(groups) { group in
                    GroupLine(group: group, topics: topics) { deleting = group }
                        .opacity(dragging == group.id ? 0.4 : 1)
                        .onDrag { dragging = group.id; return NSItemProvider(object: group.id.uuidString as NSString) }
                        .onDrop(of: [.text], delegate: Reorder(target: group.id, topics: topics, dragging: $dragging))
                }
                HStack(spacing: 12) {
                    Image(systemName: "plus").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.mute).frame(width: 22).accessibilityHidden(true)
                    TextField("", text: $name, prompt: Text("New \(kind)").foregroundStyle(theme.mute)).textFieldStyle(.plain).onSubmit(add)
                        .accessibilityLabel("New \(kind)")
                    Button("Add", action: add).buttonStyle(SoftButton(strong: true)).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .id(topics)
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete \(kind)", role: .destructive) { if let deleting { topics ? store.deleteTopic(deleting.id) : store.deleteProject(deleting.id) } }
        } message: { Text(topics ? "Its ideas are kept without a topic." : "Its tasks are kept without a project.") }
    }

    private func add() {
        let new = Topic(name: name, color: ProjectMatch.freeColor(groups))
        if (topics ? store.saveTopic(new) : store.saveProject(new)) != nil { name = "" }
    }

    private struct Reorder: DropDelegate {
        let target: UUID, topics: Bool
        @Binding var dragging: UUID?
        func dropEntered(info: DropInfo) {
            let store = Store.shared, list = topics ? store.library.topics : store.library.projects
            guard let dragging, dragging != target, let from = list.firstIndex(where: { $0.id == dragging }), let to = list.firstIndex(where: { $0.id == target }) else { return }
            withAnimation(.smooth(duration: 0.2)) {
                let place = to > from ? to + 1 : to
                if topics { store.moveTopics(from: [from], to: place) } else { store.moveProjects(from: [from], to: place) }
            }
        }
        func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
        func performDrop(info: DropInfo) -> Bool { dragging = nil; return true }
    }
}

private struct GroupLine: View {
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var theme
    let group: Topic, topics: Bool
    let delete: () -> Void
    @State private var name = ""
    @State private var coloring = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Button { coloring = true } label: { Palette.topic(group.color).frame(width: 22, height: 22).clipShape(Circle()).contentShape(Circle()) }
                .buttonStyle(Pressable()).help("Color").accessibilityLabel("Color of \(group.name)")
                .popover(isPresented: $coloring, arrowEdge: .bottom) {
                    HStack(spacing: 8) {
                        ForEach(Palette.topics.indices, id: \.self) { i in
                            Button { var g = group; g.color = i; save(g); coloring = false } label: {
                                Palette.topic(i).frame(width: 24, height: 24).clipShape(Circle())
                                    .padding(3).overlay(Circle().strokeBorder(.primary, lineWidth: group.color == i ? 1.6 : 0))
                            }
                            .buttonStyle(.plain).accessibilityLabel(Palette.topics[i].name)
                        }
                    }
                    .padding(12)
                }
            TextField("Name", text: $name).labelsHidden().textFieldStyle(.plain).focused($focused)
                .onSubmit(rename).onChange(of: focused) { _, now in if !now { rename() } }
            let count = topics ? store.ideas(in: group.id).count : store.library.tasks.filter { $0.project == group.id && !$0.isDone }.count
            Text("\(count) \(topics ? "idea" : "task")\(count == 1 ? "" : "s")").text(13).foregroundStyle(theme.mute).fixedSize()
            Button(action: delete) { Image(systemName: "trash").font(.system(size: 13)).foregroundStyle(theme.mute).frame(width: 26, height: 26).contentShape(Rectangle()) }
                .buttonStyle(Pressable()).help("Delete \(topics ? "topic" : "project")").accessibilityLabel("Delete \(group.name)")
        }
        .contentShape(Rectangle())
        .onAppear { name = group.name }
        .onChange(of: group.name) { _, now in name = now }
    }

    @discardableResult private func save(_ new: Topic) -> UUID? { topics ? store.saveTopic(new) : store.saveProject(new) }
    private func rename() {
        // The row may already be gone when its field loses focus.
        guard var new = topics ? store.topic(group.id) : store.project(group.id) else { return }
        new.name = name
        if save(new) == nil { name = group.name }
    }
}

struct LimitsPage: View {
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var limits: Limits
    @Environment(\.theme) private var theme
    @State private var connection = ClaudeStatus.connection()
    @State private var failure: String?

    var body: some View {
        Page(title: "Limits") {
            Block("Claude", note: claudeNote) {
                Toggle("Show Claude", isOn: $settings.p.showClaude)
                status(limits.claude)
                LabeledContent("Claude Code") {
                    switch connection {
                    case .off: Button("Connect") { run(ClaudeStatus.connect) }
                    case .on: Button("Disconnect") { run(ClaudeStatus.disconnect) }
                    case .otherStatusLine: Text("Has its own status line").foregroundStyle(theme.mute)
                    case .unreadable: Text("Its settings file could not be read").foregroundStyle(theme.mute)
                    }
                }
                if let failure { Text(failure).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading) }
            }
            Block("ChatGPT and Codex", note: "Read from the Codex logs on this Mac. They update each time you use Codex.") {
                Toggle("Show ChatGPT and Codex", isOn: $settings.p.showChatGPT)
                status(limits.chatgpt)
            }
            Block("Rings") {
                Toggle("Show the weekly limit as an outer ring of seven dashes", isOn: $settings.p.showWeekly)
                Toggle("Show the time until the 5-hour limit resets", isOn: $settings.p.showReset)
            }
        }
        .onAppear { limits.refresh(); connection = ClaudeStatus.connection() }
    }

    private var claudeNote: String {
        switch connection {
        case .on: return "Connected. Limits update when you use Claude Code in the terminal with a Pro or Max plan."
        case .otherStatusLine: return "Claude Code shares limits only through its status line, and yours already runs another command. Remove it from ~/.claude/settings.json to connect."
        case .unreadable: return "Check ~/.claude/settings.json for a typing mistake, then open this page again."
        case .off: return "Claude Code shares limits only through its status line. Connect adds this app as that status line in ~/.claude/settings.json. Limits then update when you use Claude Code in the terminal."
        }
    }

    private func status(_ data: ServiceLimits?) -> some View {
        LabeledContent("Left now") {
            if let data {
                let now = Date()
                VStack(alignment: .trailing, spacing: 2) {
                    Text([data.fiveHour.map { "\($0.left(at: now))% for 5 hours" }, data.week.map { "\($0.left(at: now))% for the week" }]
                        .compactMap { $0 }.joined(separator: ", "))
                    Text("Updated \(data.updated.formatted(.relative(presentation: .named).locale(Locale(identifier: "en_US"))))").text(12.5).foregroundStyle(theme.mute)
                }
            } else { Text("No data yet").foregroundStyle(theme.mute) }
        }
    }

    private func run(_ action: () throws -> Void) {
        do { try action(); failure = nil } catch { failure = "Could not change the file: \(error.localizedDescription)" }
        connection = ClaudeStatus.connection()
    }
}

struct ShortcutsPage: View {
    @EnvironmentObject var settings: Settings
    @Environment(\.theme) private var theme
    @ObservedObject private var keys = HotKeys.shared

    var body: some View {
        Page(title: "Shortcuts") {
            Block("Anywhere on your Mac", note: "Click a shortcut and press the new keys. Delete removes it.") {
                line("Show or hide the panel", $settings.p.toggleKey, 0)
                line("Show the panel in the center", $settings.p.centerKey, 3)
                line("Open the big window", $settings.p.windowKey, 4)
                line("Quick add a task", $settings.p.addKey, 1)
                line("Quick add an idea", $settings.p.ideaKey, 2)
            }
            Block("In the panel") {
                fixed("New task or idea", "⌘N")
                fixed("Choose a project for a task", "Type its name or #, then ↩")
                fixed("New line in an idea", "⇧↩")
                fixed("Tasks, ideas", "⌘1, ⌘2")
                fixed("Edit or delete", "Swipe a row with two fingers")
                fixed("Edit a task or idea", "Double-click")
                fixed("Undo", "⌘Z")
                fixed("Close or hide", "Esc")
            }
        }
    }
    private func fixed(_ title: String, _ key: String) -> some View { LabeledContent(title) { Text(key).foregroundStyle(theme.mute) } }
    private func line(_ title: String, _ value: Binding<Shortcut?>, _ index: Int) -> some View {
        LabeledContent {
            ShortcutField(value: value)
        } label: {
            Text(title)
            if keys.refused.contains(index) { Text("Another app already uses these keys").text(12.5).foregroundStyle(.red) }
        }
    }
}

private struct ShortcutField: View {
    @Binding var value: Shortcut?
    @State private var monitor: Any?

    var body: some View {
        Button { monitor == nil ? start() : stop() } label: {
            Text(monitor != nil ? "Press keys" : value?.label ?? "None").frame(minWidth: 62)
        }
        .onDisappear(perform: stop)
    }
    private func start() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in
            if event.type == .leftMouseDown { DispatchQueue.main.async { stop() }; return event }
            if event.keyCode == 53 { stop(); return nil }
            if event.keyCode == 51 { value = nil; stop(); return nil }
            let pressed = Shortcut(event: event)
            // Plain letters would be taken away from every app, so at least one of these is needed.
            guard !event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { NSSound.beep(); return nil }
            value = pressed
            stop()
            return nil
        }
    }
    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

struct AboutPage: View {
    @Environment(\.theme) private var theme
    var body: some View {
        Page(title: "About") {
            Block {
                VStack(spacing: 0) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 88, height: 88).accessibilityHidden(true)
                    Text("ToDock").font(.system(size: 28, weight: .light)).padding(.top, 8)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 18)
                .overlay(alignment: .bottomTrailing) { ByHutoFlow().foregroundStyle(theme.mute) }
            }
            UpdateSection()
        }
    }
}

private struct UpdateSection: View {
    @ObservedObject private var updater = Updater.shared
    @Environment(\.theme) private var theme

    var body: some View {
        Block("Updates", note: updater.isAvailable ? "New versions download quietly and are installed while you are away from the Mac." : nil) {
            if updater.isAvailable { Toggle("Update automatically", isOn: $updater.automatic) }
            LabeledContent {
                switch updater.state {
                case .ready: Button("Restart and update") { updater.install() }.buttonStyle(SoftButton(strong: true))
                case .waiting: Button("Update…") { updater.check() }.buttonStyle(SoftButton(strong: true))
                case .checking, .downloading: ProgressView().controlSize(.small)
                default: Button("Check now") { updater.check() }.disabled(!updater.isAvailable)
                }
            } label: {
                Text("Version \(Updater.version)")
                Text(status).text(12.5).foregroundStyle(updater.state == .failed ? .red : theme.mute)
            }
        }
    }

    private var status: String {
        guard updater.isAvailable else { return "This copy was built without updates" }
        switch updater.state {
        case .idle: return updater.automatic ? "Checked once a day" : "Checked only when you ask"
        case .checking: return "Checking…"
        case .latest: return "This is the latest version"
        case .downloading(let v): return "Downloading \(v)…"
        case .ready(let v): return "\(v) is ready"
        case .waiting(let v): return "\(v) is available"
        case .failed: return "Could not check for updates. Try again later."
        }
    }
}
