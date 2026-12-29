import SwiftUI

extension NSEvent {
    /// Return alone saves, so Shift and Return makes a new line.
    @MainActor func insertNewLine() -> Bool {
        guard let field = window?.firstResponder as? NSTextView, !field.hasMarkedText() else { return false }
        field.insertNewlineIgnoringFieldEditor(nil)
        return true
    }
}

struct PanelLayout: Equatable {
    var style = PanelStyle.edge
    var edge = Edge.trailing
    /// The panel itself, without the hollow corners.
    var size = CGSize(width: 384, height: 718)
    /// The camera housing the top panel grows out of. Zero on screens without one.
    var notch = CGSize.zero
    /// At the top of a screen without a camera housing: a card of its own, not grown together with the menu bar.
    var floating: Bool { edge == .top && notch == .zero && !centered }
    /// Called up in the middle of the screen, with no edge to hang from.
    var centered = false
}

/// Whether the panel is out, and the pointer on its plate. Kept apart from the model, which every row listens to:
/// opening must move the panel and not work out the whole list again.
@MainActor
final class Fold: ObservableObject {
    @Published var isOpen = false
    @Published var tabHover = false
}

/// What the panel is showing right now. Nothing here is saved.
@MainActor
final class PanelModel: ObservableObject {
    enum Tab { case tasks, ideas }

    let fold = Fold()
    var isOpen: Bool {
        get { fold.isOpen }
        set {
            fold.isOpen = newValue
            // Only real changes: each one makes the whole list draw again.
            if newValue { Store.shared.refreshDay() } else {
                if dayFor != nil { dayFor = nil }
                if swipe.id != nil { swipe.close() }
                if draft.isEmpty, draftWhen != .today { draftWhen = .today }
            }
        }
    }
    var tabHover: Bool {
        get { fold.tabHover }
        set { if fold.tabHover != newValue { fold.tabHover = newValue } }
    }
    @Published var tab = Tab.tasks { didSet { if tab != oldValue { editing = nil; swipe.close() }; note.drop(); if showCalendar { showCalendar = false } } }
    /// The big window shows the calendar in place of a list. Choosing any list leaves it.
    @Published var showCalendar = false { didSet { if showCalendar { note.drop(); editing = nil; adding = false; search = ""; swipe.close(); swipe.hovered = nil } } }
    /// The topic the list is narrowed to. Nil shows every idea.
    @Published var topic: UUID? { didSet { draftTopic = topic } }
    /// The project the list is narrowed to. Nil shows every task.
    @Published var project: UUID? { didSet { draftProject = project } }
    /// Only the big window has a search field.
    @Published var search = ""
    /// Raised to move the keyboard to the search field.
    @Published var searching = 0
    /// The field for a new task or idea has the keyboard.
    @Published var adding = false
    /// It got the keyboard by itself, not by a click, so an empty one does not keep the panel open.
    var idleField = false
    @Published var draft = "" {
        didSet {
            guard draft != oldValue else { return }
            highlight = 0
            dismissed = dismissed.filter { $0 < draft.count }
        }
    }
    /// The project suggestion that Return picks.
    @Published var highlight = 0
    /// Places in the text where the person did not want a suggestion.
    @Published private var dismissed: Set<Int> = []
    @Published var draftProject: UUID?
    @Published var draftTopic: UUID?
    @Published var draftWhen = When.today
    @Published var showDone = false
    @Published var showLimits = false
    @Published var editing: UUID?
    /// Open form for a topic, or for a project when `editsProject` is set.
    @Published var topicEditor: Topic? { didSet { if topicEditor == nil { editsProject = false; projectTask = nil } } }
    @Published private(set) var editsProject = false
    /// The task that gets the project once it is created.
    private(set) var projectTask: UUID?
    enum DayTarget: Equatable { case task(UUID), draft }
    /// What the open calendar picks a day for.
    @Published var dayFor: DayTarget?
    @Published var leaving: Set<UUID> = []
    @Published var fresh: UUID?
    @Published var toast: String?
    @Published var dragging: UUID? { didSet { if dragging != nil, oldValue == nil { watchDrag() } } }
    @Published var layout = PanelLayout()
    let swipe = SwipeState()
    let calendar = CalendarState()
    let note = NoteState()
    private var toastTask: Task<Void, Never>?

    var show: () -> Void = {}
    var hide: () -> Void = {}
    var openSettings: (SettingsPage) -> Void = { _ in }
    var openWindow: () -> Void = {}
    var openCalendar: () -> Void = {}

    /// True while something is being typed, so the panel does not hide under the person's hands.
    var isBusy: Bool { adding && (!draft.isEmpty || !idleField) || editing != nil || topicEditor != nil || dayFor != nil }

    func editProject(_ project: Project) { topicEditor = project; editsProject = true }
    func newTopic() { topicEditor = Topic(name: "", color: ProjectMatch.freeColor(Store.shared.library.topics)) }
    func newProject(for task: UUID? = nil) {
        editProject(Project(name: "", color: ProjectMatch.freeColor(Store.shared.library.projects)))
        projectTask = task
    }

    /// Projects whose name is being typed at the end of a new task. Once one is chosen only "#" asks again.
    var suggestions: [ProjectHit] {
        guard tab == .tasks, adding, dayFor == nil, topicEditor == nil, !draft.isEmpty else { return [] }
        let hits = ProjectMatch.find(draft, Store.shared.library.projects, plain: Store.shared.project(draftProject) == nil)
        return Array(hits.filter { !dismissed.contains($0.start) }.prefix(5))
    }

    func choose(_ hit: ProjectHit) {
        switch hit.target {
        case .existing(let p): draftProject = p.id
        case .create(let name):
            draftProject = Store.shared.saveProject(Project(name: name, color: ProjectMatch.freeColor(Store.shared.library.projects)))
        }
        draft = ProjectMatch.remove(hit, from: draft)
        Caret.toEnd()
    }

    /// Return: a suggested project goes first, then the task is saved.
    func submit() {
        let hits = suggestions
        if hits.isEmpty { add() } else { choose(hits[min(highlight, hits.count - 1)]) }
    }

    /// Adds what is in the field. The field stays ready for the next one, with the same day and in the shown project or topic.
    func add() {
        let store = Store.shared
        guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let project = store.project(draftProject), topic = store.topic(draftTopic)
        withAnimation(.smooth(duration: 0.3)) {
            flash(tab == .tasks ? store.addTask(draft, on: draftWhen, project: project?.id) : store.addIdea(draft, topic: topic?.id))
        }
        draft = ""
        draftProject = self.project; draftTopic = self.topic
        idleField = true
        // In a narrowed list it may not be in sight.
        let shown = tab == .tasks ? store.project(self.project) : store.topic(self.topic), into = tab == .tasks ? project : topic
        if let shown, shown.id != into?.id { say(into.map { "Added to \($0.name)" } ?? "Added without a \(tab == .tasks ? "project" : "topic")") }
    }

    func delete(_ task: TaskItem) {
        withAnimation(.smooth(duration: 0.3)) { Store.shared.deleteTask(task.id) }
        say("Task deleted")
    }
    func delete(_ idea: Idea) {
        withAnimation(.smooth(duration: 0.3)) { Store.shared.deleteIdea(idea.id) }
        say("Idea deleted")
    }

    func matches(_ text: String) -> Bool {
        let wanted = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return wanted.isEmpty || text.range(of: wanted, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    /// Keys that work the same in the panel and in the big window. False passes the key on.
    func key(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask), command = flags.contains(.command)
        let typing = !draft.isEmpty && adding || editing != nil || topicEditor != nil || !search.isEmpty || note.id != nil
        // Half-typed Chinese, Japanese and the like needs Return, Delete and the arrows itself.
        let composing = (event.window?.firstResponder as? NSTextView)?.hasMarkedText() == true
        let hits = composing || !flags.isDisjoint(with: [.command, .option, .control, .shift]) ? [] : suggestions
        switch event.keyCode {
        case 36 where !hits.isEmpty, 76 where !hits.isEmpty: submit()
        case 125 where !hits.isEmpty: highlight = (highlight + 1) % hits.count
        case 126 where !hits.isEmpty: highlight = (highlight + hits.count - 1) % hits.count
        // Holding Delete to clear the text must not take the project along.
        case 51 where adding && tab == .tasks && draft.isEmpty && draftProject != nil && !event.isARepeat && !composing: draftProject = nil
        case 6 where command && !flags.contains(.shift) && !typing:
            guard Store.shared.canUndo else { return false }
            withAnimation(.smooth(duration: 0.3)) { undo() }
        case 45 where command: if showCalendar { tab = .tasks }; note.close(); idleField = false; adding = true
        case 18 where command: tab = .tasks
        case 19 where command: tab = .ideas
        case 36 where flags.contains(.shift) && (adding || editing != nil):
            return event.insertNewLine()
        default: return false
        }
        return true
    }

    var pickedWhen: When {
        switch dayFor {
        case .task(let id): Store.shared.library.tasks.first { $0.id == id }.map { Days.place($0, today: Store.shared.dayKey) } ?? .today
        default: draftWhen
        }
    }
    func pickDay(_ when: When) {
        switch dayFor {
        case .task(let id): withAnimation(.smooth(duration: 0.3)) { Store.shared.updateTask(id) { $0.put(when, today: Store.shared.dayKey) } }
        case .draft: draftWhen = when
        case nil: break
        }
        dayFor = nil
    }

    /// A drag can end anywhere, so wait for the button to come up and clear the state.
    private func watchDrag() {
        Task { [weak self] in
            repeat { try? await Task.sleep(for: .milliseconds(150)) } while NSEvent.pressedMouseButtons & 1 == 1
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(.smooth(duration: 0.2)) { self?.dragging = nil }
        }
    }

    func say(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    func undo() {
        Store.shared.undo()
        toast = nil
    }

    func complete(_ task: TaskItem) {
        guard !leaving.contains(task.id) else { return }
        leaving.insert(task.id)
        Task {
            try? await Task.sleep(for: .milliseconds(420))
            withAnimation(.smooth(duration: 0.3)) {
                Store.shared.updateTask(task.id) { $0.doneAt = Date() }
            }
            leaving.remove(task.id)
        }
    }

    func flash(_ id: UUID?) {
        fresh = id
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            if fresh == id { fresh = nil }
        }
    }

    /// Escape closes one thing at a time. Returns false when there was nothing left to close.
    func escape() -> Bool {
        if calendar.cancel() {}
        else if note.expanded, dayFor == nil, topicEditor == nil { note.close() }
        else if dayFor != nil { dayFor = nil }
        else if topicEditor != nil { topicEditor = nil }
        else if editing != nil { editing = nil }
        else if !suggestions.isEmpty { dismissed.formUnion(suggestions.map(\.start)) }
        else if swipe.id != nil { swipe.close() }
        else if showLimits { showLimits = false }
        // What was typed stays in the field.
        else if adding, !draft.isEmpty { adding = false }
        else { return false }
        return true
    }
}
