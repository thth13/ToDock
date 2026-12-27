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

    var body: some View {
        NavigationSplitView {
            List(SettingsPage.allCases, selection: $state.page) { page in
                Label(page.title, systemImage: page.icon).tag(page)
            }
            .navigationSplitViewColumnWidth(190)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch state.page ?? .look {
                case .look: LookPage()
                case .behaviour: BehaviourPage()
                case .projects: ProjectsPage()
                case .topics: TopicsPage()
                case .limits: LimitsPage()
                case .shortcuts: ShortcutsPage()
                case .about: AboutPage()
                }
            }
            .formStyle(.grouped)
            .navigationTitle((state.page ?? .look).title)
        }
        .frame(minWidth: 700, minHeight: 520)
    }
}

private struct Note: ViewModifier {
    func body(content: Content) -> some View {
        content.foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LookPage: View {
    @EnvironmentObject var settings: Settings

    var body: some View {
        Form {
            Section("Panel") {
                HStack(spacing: 14) {
                    ForEach(PanelStyle.allCases, id: \.self) { style in
                        StyleChoice(style: style, on: settings.p.style == style) { settings.p.style = style }
                    }
                }
                .padding(.vertical, 6)
                if settings.p.style != .island {
                    Picker("Side of the screen", selection: settings.p.style == .glass ? $settings.p.glassSide : $settings.p.edgeSide) {
                        Text("Left").tag(Side.left); Text("Right").tag(Side.right)
                    }
                    .pickerStyle(.segmented)
                    Picker("Position", selection: $settings.p.position) {
                        Text("Top").tag(Height.top); Text("Middle").tag(Height.middle); Text("Bottom").tag(Height.bottom)
                    }
                    .pickerStyle(.segmented)
                    LabeledContent("Height") {
                        Slider(value: $settings.p.panelHeight, in: 480...1000, step: 20) { Text("Height") } minimumValueLabel: { Text("Short") } maximumValueLabel: { Text("Tall") }
                            .labelsHidden().frame(width: 260)
                    }
                }
            }
            Section("Text and lists") {
                Picker("Text size", selection: $settings.p.textScale) {
                    Text("Small").tag(0.9); Text("Regular").tag(1.0); Text("Large").tag(1.15)
                }
                .pickerStyle(.segmented)
                Toggle("Compact rows", isOn: $settings.p.compactRows)
            }
            Section("Clock and picture") {
                Toggle("Show the clock card", isOn: $settings.p.showCard)
                Group {
                    Picker("Landscape", selection: $settings.p.landscape) {
                        Text("Follows the time of day").tag(Landscape.auto)
                        Divider()
                        Text("Morning").tag(Landscape.morning); Text("Day").tag(Landscape.day)
                        Text("Sunset").tag(Landscape.sunset); Text("Night").tag(Landscape.night)
                    }
                    Picker("Clock", selection: $settings.p.clock) {
                        Text("Same as macOS").tag(ClockStyle.system); Text("24-hour").tag(ClockStyle.h24); Text("12-hour").tag(ClockStyle.h12)
                    }
                    Toggle("Show the date", isOn: $settings.p.showDate)
                }
                .disabled(!settings.p.showCard)
            }
            Section {
                Toggle("Show the music player", isOn: $settings.p.showPlayer)
            } header: { Text("Player") } footer: { Text("Shows whatever macOS shows as Now Playing: music apps, YouTube and other sites.").modifier(Note()) }
            Section("Menu bar") { Toggle("Show the number of tasks for today", isOn: $settings.p.menuBarCount) }
        }
    }
}

/// Miniature of a screen with the panel in place.
private struct StyleChoice: View {
    let style: PanelStyle
    let on: Bool
    let action: () -> Void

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
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.accentColor, lineWidth: on ? 3 : 0).padding(-4))
                Text(["edge": "Side", "island": "Top", "glass": "Glass"][style.rawValue]!).fontWeight(on ? .semibold : .regular)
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
        Form {
            Section("Showing and hiding") {
                Picker("Open the panel", selection: $settings.p.openOn) {
                    Text("When I click the plate").tag(OpenOn.click); Text("When I point at the plate").tag(OpenOn.hover)
                }
                Picker("Hide it by itself", selection: $settings.p.hideWhen) {
                    Text("When I click elsewhere").tag(HideWhen.clickElsewhere)
                    Text("When the pointer leaves").tag(HideWhen.pointerLeaves)
                    Text("Never").tag(HideWhen.never)
                }
                Picker("Screen", selection: $settings.p.followPointer) {
                    Text("Main screen").tag(false); Text("Where the pointer is").tag(true)
                }
                Toggle("Show over full-screen apps", isOn: $settings.p.overFullScreen)
            }
            Section {
                Picker("Delete completed tasks", selection: $settings.p.removeDoneAfter) {
                    Text("Never").tag(0); Text("After a day").tag(1); Text("After a week").tag(7); Text("After a month").tag(30)
                }
            } footer: { Text("Checked each time the panel opens.").modifier(Note()) }
            Section {
                Toggle("Open at login", isOn: Binding(get: { login }, set: setLogin))
                LabeledContent("Your lists") {
                    Button("Show in Finder") {
                        let file = Place.folder.appendingPathComponent("library.json")
                        NSWorkspace.shared.activateFileViewerSelecting([FileManager.default.fileExists(atPath: file.path) ? file : Place.folder])
                    }
                }
                LabeledContent("ToDock") { Button("Quit") { NSApp.terminate(nil) } }
            } footer: { if let loginError { Text(loginError).foregroundStyle(.red) } }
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

private struct TopicsPage: View {
    @EnvironmentObject var store: Store
    @State private var name = ""
    @State private var deleting: Topic?

    var body: some View {
        Form {
            Section {
                if store.library.topics.isEmpty { Text("No topics yet. Add the first one below.").foregroundStyle(.secondary) }
                List {
                    ForEach(store.library.topics) { topic in TopicLine(topic: topic) { deleting = topic } }
                        .onMove { store.moveTopics(from: $0, to: $1) }
                }
                HStack {
                    TextField("New topic", text: $name, prompt: Text("New topic")).labelsHidden().onSubmit(add)
                    Button("Add", action: add).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: { Text("Topics group your ideas. Drag to change the order.").modifier(Note()) }
        }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete topic", role: .destructive) { if let deleting { store.deleteTopic(deleting.id) } }
        } message: { Text("Its ideas are kept without a topic.") }
    }

    private func add() {
        let used = Set(store.library.topics.map(\.color))
        let color = Palette.topics.indices.first { !used.contains($0) } ?? store.library.topics.count % Palette.topics.count
        if store.saveTopic(Topic(name: name, color: color)) != nil { name = "" }
    }
}

private struct TopicLine: View {
    @EnvironmentObject var store: Store
    let topic: Topic
    let delete: () -> Void
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(Palette.topics.indices, id: \.self) { i in
                    Button(Palette.topics[i].name) { var t = topic; t.color = i; store.saveTopic(t) }
                }
            } label: { Palette.topic(topic.color).frame(width: 22, height: 22).clipShape(RoundedRectangle(cornerRadius: 6)) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Color")
            TextField("Name", text: $name).labelsHidden().textFieldStyle(.plain).focused($focused)
                .onSubmit(rename).onChange(of: focused) { _, now in if !now { rename() } }
            let count = store.ideas(in: topic.id).count
            Text(count == 1 ? "1 idea" : "\(count) ideas").foregroundStyle(.secondary)
            Button(action: delete) { Image(systemName: "trash") }.buttonStyle(.borderless).help("Delete topic").accessibilityLabel("Delete \(topic.name)")
        }
        .padding(.vertical, 3)
        .onAppear { name = topic.name }
        .onChange(of: topic.name) { _, now in name = now }
    }
    private func rename() {
        var t = topic
        t.name = name
        if store.saveTopic(t) == nil { name = topic.name }
    }
}

private struct LimitsPage: View {
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var limits: Limits
    @State private var connection = ClaudeStatus.connection()
    @State private var failure: String?

    var body: some View {
        Form {
            Section {
                Toggle("Show Claude", isOn: $settings.p.showClaude)
                status(limits.claude)
                LabeledContent("Claude Code") {
                    switch connection {
                    case .off: Button("Connect") { run(ClaudeStatus.connect) }
                    case .on: Button("Disconnect") { run(ClaudeStatus.disconnect) }
                    case .otherStatusLine: Text("Has its own status line").foregroundStyle(.secondary)
                    case .unreadable: Text("Its settings file could not be read").foregroundStyle(.secondary)
                    }
                }
            } header: { Text("Claude") } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(claudeNote).modifier(Note())
                    if let failure { Text(failure).foregroundStyle(.red) }
                }
            }
            Section {
                Toggle("Show ChatGPT", isOn: $settings.p.showChatGPT)
                status(limits.chatgpt)
            } header: { Text("ChatGPT") } footer: {
                Text("Read from the Codex logs on this Mac. They update each time you use Codex.").modifier(Note())
            }
            Section("Rings") { Toggle("Show the weekly limit as an outer ring of seven dashes", isOn: $settings.p.showWeekly)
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

    @ViewBuilder private func status(_ data: ServiceLimits?) -> some View {
        LabeledContent("Left now") {
            if let data {
                let now = Date()
                VStack(alignment: .trailing, spacing: 2) {
                    Text([data.fiveHour.map { "\($0.left(at: now))% for 5 hours" }, data.week.map { "\($0.left(at: now))% for the week" }]
                        .compactMap { $0 }.joined(separator: ", "))
                    Text("Updated \(data.updated.formatted(.relative(presentation: .named).locale(Locale(identifier: "en_US"))))").font(.callout).foregroundStyle(.secondary)
                }
            } else { Text("No data yet").foregroundStyle(.secondary) }
        }
    }

    private func run(_ action: () throws -> Void) {
        do { try action(); failure = nil } catch { failure = "Could not change the file: \(error.localizedDescription)" }
        connection = ClaudeStatus.connection()
    }
}

private struct ShortcutsPage: View {
    @EnvironmentObject var settings: Settings
    @ObservedObject private var keys = HotKeys.shared

    var body: some View {
        Form {
            Section {
                line("Show or hide the panel", $settings.p.toggleKey, 0)
                line("Quick add a task", $settings.p.addKey, 1)
                line("Quick add an idea", $settings.p.ideaKey, 2)
            } header: { Text("Anywhere on your Mac") } footer: {
                Text("Click a shortcut and press the new keys. Delete removes it.").modifier(Note())
            }
            Section("In the panel") {
                fixed("New task or idea", "⌘N"); fixed("Undo", "⌘Z"); fixed("Edit a task or idea", "Double-click"); fixed("Close or hide", "Esc")
            }
        }
    }
    private func fixed(_ title: String, _ key: String) -> some View { LabeledContent(title) { Text(key).foregroundStyle(.secondary) } }
    private func line(_ title: String, _ value: Binding<Shortcut?>, _ index: Int) -> some View {
        LabeledContent {
            ShortcutField(value: value)
        } label: {
            Text(title)
            if keys.refused.contains(index) { Text("Another app already uses these keys").foregroundStyle(.red) }
        }
    }
}

private struct ShortcutField: View {
    @Binding var value: Shortcut?
    @State private var monitor: Any?

    var body: some View {
        Button { monitor == nil ? start() : stop() } label: {
            Text(monitor != nil ? "Press keys" : value?.label ?? "None").frame(minWidth: 84)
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
    var body: some View {
        Form {
            Section {
                VStack(spacing: 0) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 88, height: 88).accessibilityHidden(true)
                    Text("ToDock").font(.system(size: 28, weight: .light)).padding(.top, 8)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 18)
                .overlay(alignment: .bottomTrailing) { ByHutoFlow().foregroundStyle(.secondary) }
            }
            UpdateSection()
        }
    }
}

private struct UpdateSection: View {
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        Section {
            if updater.isAvailable { Toggle("Update automatically", isOn: $updater.automatic) }
            LabeledContent {
                switch updater.state {
                case .ready: Button("Restart and update") { updater.install() }
                case .waiting: Button("Update…") { updater.check() }
                case .checking, .downloading: ProgressView().controlSize(.small)
                default: Button("Check now") { updater.check() }.disabled(!updater.isAvailable)
                }
            } label: {
                Text("Version \(Updater.version)")
                Text(status).foregroundStyle(updater.state == .failed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
            }
        } header: { Text("Updates") } footer: {
            if updater.isAvailable { Text("New versions download quietly and are installed while you are away from the Mac.").modifier(Note()) }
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
