import SwiftUI

struct PanelLayout: Equatable {
    var style = PanelStyle.edge
    var edge = Edge.trailing
    /// The panel itself, without the hollow corners.
    var size = CGSize(width: 384, height: 718)
}

/// What the panel is showing right now. Nothing here is saved.
@MainActor
final class PanelModel: ObservableObject {
    enum Tab { case tasks, ideas }

    @Published var isOpen = false { didSet { if isOpen { Store.shared.refreshDay() } else { dayFor = nil } } }
    @Published var tabHover = false
    @Published var tab = Tab.tasks
    @Published var topic: UUID?
    /// The project the list is narrowed to. Nil shows every task.
    @Published var project: UUID?
    @Published var adding = false { didSet { if !adding { draftWhen = .today } } }
    @Published var draft = ""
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
    private var toastTask: Task<Void, Never>?

    var show: () -> Void = {}
    var hide: () -> Void = {}
    var openSettings: (SettingsPage) -> Void = { _ in }

    /// True while something is being typed, so the panel does not hide under the person's hands.
    var isBusy: Bool { adding && !draft.isEmpty || editing != nil || topicEditor != nil || dayFor != nil }

    func editProject(_ project: Project) { topicEditor = project; editsProject = true }
    func newProject(for task: UUID? = nil) {
        editProject(Project(name: "", color: ProjectMatch.freeColor(Store.shared.library.projects)))
        projectTask = task
    }

    var pickedWhen: When {
        switch dayFor {
        case .task(let id): Store.shared.library.tasks.first { $0.id == id }.map { Days.place($0, today: Store.shared.dayKey) } ?? .today
        default: draftWhen
        }
    }
    func pickDay(_ when: When) {
        switch dayFor {
        case .task(let id): withAnimation(.smooth(duration: 0.3)) { Store.shared.updateTask(id) { $0.put(when) } }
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
        if dayFor != nil { dayFor = nil }
        else if topicEditor != nil { topicEditor = nil }
        else if editing != nil { editing = nil }
        else if adding { adding = false; draft = "" }
        else if showLimits { showLimits = false }
        else { return false }
        return true
    }
}
