import SwiftUI

/// macOS selects the whole text when a field gets the keyboard back, and the next letter would replace it.
@MainActor
enum Caret {
    static func toEnd() {
        Task {
            try? await Task.sleep(for: .milliseconds(40))
            guard let field = NSApp.windows.first(where: \.isKeyWindow)?.firstResponder as? NSTextView, field.isEditable, !field.hasMarkedText() else { return }
            field.setSelectedRange(NSRange(location: (field.string as NSString).length, length: 0))
        }
    }
}

@MainActor
final class QuickModel: ObservableObject {
    @Published var idea = false
    @Published var text = "" {
        didSet {
            guard text != oldValue else { return }
            highlight = 0
            dismissed = dismissed.filter { $0 < text.count }
        }
    }
    @Published var when = When.today
    @Published var project: UUID?
    @Published var topic: UUID?
    @Published var shown = false
    /// The calendar is open.
    @Published var picking = false
    @Published var highlight = 0
    /// Places in the text where the person did not want a suggestion.
    @Published private var dismissed: Set<Int> = []
    /// Closes the window; false forgets what was typed.
    var close: (Bool) -> Void = { _ in }
    var added: () -> Void = {}

    func toggleKind() { idea.toggle(); topic = nil; picking = false }

    func reset() {
        text = ""; when = .today; project = nil; topic = nil; picking = false; dismissed = []
    }

    /// Projects offered for the end of the text. Once one is chosen only "#" asks again.
    var suggestions: [ProjectHit] {
        guard !idea, !picking else { return [] }
        let hits = ProjectMatch.find(text, Store.shared.library.projects, plain: Store.shared.project(project) == nil)
        return Array(hits.filter { !dismissed.contains($0.start) }.prefix(5))
    }

    func choose(_ hit: ProjectHit) {
        switch hit.target {
        case .existing(let p): project = p.id
        case .create(let name):
            project = Store.shared.saveProject(Project(name: name, color: ProjectMatch.freeColor(Store.shared.library.projects)))
        }
        text = ProjectMatch.remove(hit, from: text)
        Caret.toEnd()
    }

    /// Return: a suggestion goes first, then the task is saved.
    func submit() {
        let hits = suggestions
        if hits.isEmpty { send() } else { choose(hits[min(highlight, hits.count - 1)]) }
    }

    /// Keys that mean something here before the field sees them. False passes the key on.
    func key(_ code: UInt16) -> Bool {
        let hits = suggestions
        switch code {
        case 53:
            if picking { picking = false }
            else if !hits.isEmpty { dismissed.formUnion(hits.map(\.start)) }
            else { close(false) }
        case 48: toggleKind()
        case 36 where !hits.isEmpty, 76 where !hits.isEmpty: submit()
        case 125 where !hits.isEmpty: highlight = (highlight + 1) % hits.count
        case 126 where !hits.isEmpty: highlight = (highlight + hits.count - 1) % hits.count
        case 51 where !idea && !picking && text.isEmpty && project != nil: project = nil
        default: return false
        }
        return true
    }

    func send() {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if idea { Store.shared.addIdea(text, topic: topic) }
        else { Store.shared.addTask(text, on: when, project: Store.shared.project(project)?.id) }
        close(false)
        added()
    }
}

struct QuickView: View {
    @EnvironmentObject var model: QuickModel
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    @FocusState private var focused: Bool

    var body: some View {
        let theme = Theme(glass: settings.p.style == .glass)
        let hits = model.suggestions
        VStack(spacing: 14) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().strokeBorder(Color(hex: 0xff5a4e), lineWidth: 2).opacity(model.idea ? 0 : 1)
                        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(hex: 0xffc400))
                            .rotationEffect(.degrees(45)).scaleEffect(0.8).opacity(model.idea ? 1 : 0)
                    }
                    .frame(width: 24, height: 24)
                    TextField("", text: $model.text,
                              prompt: Text(model.idea ? "What’s on your mind?" : "What needs doing?").foregroundStyle(theme.mute))
                        .textFieldStyle(.plain).font(.system(size: 23, weight: .light))
                        .focused($focused).onSubmit { model.submit() }
                    if !model.idea, let project = store.project(model.project) { chosen(project) }
                }
                .padding(.horizontal, 18).frame(height: 66)
                if !hits.isEmpty {
                    VStack(spacing: 2) {
                        ForEach(Array(hits.enumerated()), id: \.offset) { i, hit in suggestion(hit, i == min(model.highlight, hits.count - 1), theme) }
                    }
                    .padding(.horizontal, 4).padding(.bottom, 6)
                    .transition(.opacity)
                }
                HStack(spacing: 8) {
                    HStack(spacing: 0) {
                        kind("Task", false, theme)
                        kind("Idea", true, theme)
                    }
                    .padding(3).background(theme.glass ? Color.black.opacity(0.08) : theme.card, in: Capsule())
                    ScrollView(.horizontal) {
                        HStack(spacing: 4) {
                            if model.idea {
                                ForEach(store.library.topics) { t in
                                    chip(t.name, model.topic == t.id, theme) { model.topic = model.topic == t.id ? nil : t.id }
                                }
                                if store.library.topics.isEmpty {
                                    Text("Topics you create show up here").font(.system(size: 14)).foregroundStyle(theme.mute).padding(.leading, 8)
                                }
                            } else {
                                let tomorrow = When.day(Days.add(1, to: store.dayKey))
                                // A draft can wait past midnight, so its day is read again.
                                let title = Days.short(model.when, today: store.dayKey), other = !["Today", "Tomorrow", "Later"].contains(title)
                                chip("Today", title == "Today", theme) { model.when = .today }
                                chip("Tomorrow", title == "Tomorrow", theme) { model.when = tomorrow }
                                chip(other ? title : "Pick a day", other, theme) { model.picking.toggle() }
                                    .accessibilityHint("Opens a calendar")
                                chip("Later", title == "Later", theme) { model.when = .later }
                            }
                        }
                        .padding(.horizontal, 3)
                    }
                    .scrollIndicators(.never)
                    Button { model.send() } label: {
                        Text("Add").font(.system(size: 15, weight: .medium)).foregroundStyle(theme.onAction)
                            .padding(.horizontal, 20).frame(height: 46).background(theme.action, in: Capsule())
                    }
                    .buttonStyle(Pressable())
                }
                .padding(4)
            }
            .padding(8)
            .background { if theme.glass { Frost(radius: 30) } else { RoundedRectangle(cornerRadius: 30, style: .continuous).fill(.black) } }
            .shadow(color: .black.opacity(0.45), radius: 34, y: 18)
            if model.picking {
                DayPop(today: store.dayKey, selected: model.when) { model.when = $0; model.picking = false }
                    .transition(.opacity)
            } else {
                HStack(spacing: 18) {
                    if !hits.isEmpty {
                        if hits.count > 1 { tip("↑↓", "move") }
                        tip("Esc", "keep as text")
                    } else { tip("Tab", "task or idea"); tip("Esc", "close") }
                }
                .font(.system(size: 13)).foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 5)
            }
        }
        .foregroundStyle(theme.ink)
        .environment(\.theme, theme)
        .environment(\.colorScheme, theme.glass ? .light : .dark)
        .frame(width: 700)
        .scaleEffect(model.shown ? 1 : 0.95).offset(y: model.shown ? 0 : -10).opacity(model.shown ? 1 : 0)
        .animation(.smooth(duration: 0.24), value: model.shown)
        .animation(.snappy(duration: 0.25), value: model.idea)
        .animation(.snappy(duration: 0.18), value: hits.count)
        .animation(.snappy(duration: 0.2), value: model.picking)
        // Hangs from the top, so the field stays put when something opens below it.
        .padding(.top, 64)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: model.picking) { _, now in if !now { DispatchQueue.main.async { focused = true; Caret.toEnd() } } }
        .onChange(of: model.shown) { _, now in if now { DispatchQueue.main.async { focused = true; Caret.toEnd() } } }
    }

    private func suggestion(_ hit: ProjectHit, _ on: Bool, _ theme: Theme) -> some View {
        Button { model.choose(hit); focused = true } label: {
            HStack(spacing: 6) {
                Text(hit.isNew ? "New project" : "#").foregroundStyle(theme.mute)
                Text(hit.name).lineLimit(1)
                Spacer(minLength: 12)
                if on { Text(hit.isNew ? "↩ create project" : "↩ choose project").font(.system(size: 13)).foregroundStyle(theme.mute) }
            }
            .font(.system(size: 15)).foregroundStyle(theme.ink)
            .padding(.horizontal, 14).frame(height: 38)
            .background { if on { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.glass ? Color.black.opacity(0.08) : theme.cardHover) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hit.isNew ? "Create project \(hit.name)" : "Choose project \(hit.name)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func chosen(_ project: Project) -> some View {
        Button { model.project = nil; focused = true } label: {
            HStack(spacing: 7) {
                AtMost(width: 170) { Text(project.name).lineLimit(1) }
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).opacity(0.75)
            }
            .font(.system(size: 14)).foregroundStyle(.white)
            .padding(.horizontal, 13).frame(height: 32)
            .background(Palette.topic(project.color)).clipShape(Capsule()).contentShape(Capsule())
        }
        .buttonStyle(Pressable()).help("Remove the project")
        .accessibilityLabel("Project \(project.name), remove").accessibilityAddTraits(.isSelected)
        .transition(.opacity)
    }

    private func kind(_ title: String, _ idea: Bool, _ theme: Theme) -> some View {
        let on = model.idea == idea
        return Button { if !on { model.toggleKind() }; focused = true } label: {
            Text(title).font(.system(size: 15)).foregroundStyle(on ? .white : theme.mute)
                .padding(.horizontal, 16).frame(height: 40)
                .background { if on { Capsule().fill(theme.selected) } }.contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func chip(_ title: String, _ on: Bool, _ theme: Theme, _ action: @escaping () -> Void) -> some View {
        Button { action(); focused = true } label: {
            Text(title).font(.system(size: 14)).foregroundStyle(on ? theme.ink : theme.mute).lineLimit(1)
                .padding(.horizontal, 12).frame(height: 40)
                .overlay { if on { RoundedRectangle(cornerRadius: 19).inset(by: 1).stroke(theme.box.opacity(0.8), lineWidth: 1.5) } }.contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func tip(_ key: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Text(key).padding(.horizontal, 7).padding(.vertical, 2).background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 7))
            Text(text)
        }
    }
}

@MainActor
final class QuickAdd {
    let model = QuickModel()
    private let window = FloatingPanel()
    private var monitors: [Any] = []
    private var closing: Task<Void, Never>?
    /// What the last shortcut asked for, and whether the text is waiting for the next time.
    private var asked = false, kept = false

    init() {
        window.level = .modalPanel
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.title = "Quick add"
        window.contentView = PanelHost(rootView: AnyView(QuickView()
            .environmentObject(model).environmentObject(Store.shared).environmentObject(Settings.shared)))
        model.close = { [weak self] in self?.close(keep: $0) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, event.window === self.window else { return event }
                // Half-typed Chinese, Japanese and the like needs these keys itself.
                if (self.window.firstResponder as? NSTextView)?.hasMarkedText() == true { return event }
                // Holding Delete to clear the text must not take the project along.
                if event.keyCode == 51, event.isARepeat { return event }
                return self.model.key(event.keyCode) ? nil : event
            }
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }) { monitors.append(m) }
    }

    /// The same shortcut opens and closes it.
    func toggle(idea: Bool = false) {
        if model.shown, asked == idea || model.idea == idea { close() } else { open(idea: idea) }
    }

    private func open(idea: Bool) {
        closing?.cancel()
        Store.shared.refreshDay()
        if model.shown { if model.idea != idea { model.toggleKind() } }
        else if kept, !model.text.trimmingCharacters(in: .whitespaces).isEmpty { if idea { model.idea = true } }
        else { model.reset(); model.idea = idea }
        asked = idea
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.screens.first
        guard let area = screen?.visibleFrame else { return }
        let size = CGSize(width: min(800, area.width), height: 620)
        window.setFrame(CGRect(x: area.midX - size.width / 2, y: area.maxY - area.height * 0.24 - size.height + 60,
                               width: size.width, height: size.height).integral, display: true)
        window.makeKeyAndOrderFront(nil)
        model.shown = true
    }

    /// Closing by a click elsewhere or by the shortcut keeps the text for the next time.
    func close(keep: Bool = true) {
        guard model.shown else { return }
        kept = keep
        model.picking = false
        model.shown = false
        closing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(240))
            if !Task.isCancelled { self?.window.orderOut(nil) }
        }
    }
}
