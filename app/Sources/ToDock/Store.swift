import SwiftUI

struct TaskItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var color: Int
    var later = false
    /// A local calendar day, "yyyy-MM-dd". Nil means Today, or Later when `later` is set.
    var day: String?
    /// Minutes after midnight on `day`. Nil when the task has no time.
    var start: Int?
    /// Minutes it takes in the calendar. Kept when the time is taken away.
    var length: Int?
    var project: UUID?
    var doneAt: Date?
    var created = Date()
    static let usualLength = 60, shortest = 15
    var minutes: Int { length ?? Self.usualLength }
    var isDone: Bool { doneAt != nil }

    /// A task with a time keeps it on another day. For Today it then needs a real day, or it would move on every midnight.
    mutating func put(_ when: When, today: String? = nil) {
        later = when == .later
        switch when {
        case .day(let key): day = key
        case .today: day = start == nil ? nil : today
        case .later: day = nil
        }
        if day == nil { start = nil }
    }

    mutating func schedule(_ key: String, start minute: Int, length minutes: Int) {
        later = false; day = key; start = minute; length = minutes
    }
}

extension TaskItem {
    /// Files from older versions have no day and no project.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        color = try c.decodeIfPresent(Int.self, forKey: .color) ?? 0
        later = try c.decodeIfPresent(Bool.self, forKey: .later) ?? false
        day = (try? c.decodeIfPresent(String.self, forKey: .day)).flatMap { $0 }.flatMap { Days.date($0) == nil ? nil : $0 }
        if day != nil, !later { start = (try? c.decodeIfPresent(Int.self, forKey: .start)).flatMap { $0 }.flatMap { 0...(1440 - Self.shortest) ~= $0 ? $0 : nil } }
        length = (try? c.decodeIfPresent(Int.self, forKey: .length)).flatMap { $0 }.map { min(max($0, Self.shortest), 1440 - (start ?? 0)) }
        project = (try? c.decodeIfPresent(UUID.self, forKey: .project)).flatMap { $0 }
        doneAt = try c.decodeIfPresent(Date.self, forKey: .doneAt)
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
    }
}

struct Idea: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var topic: UUID?
    var created = Date()
}

struct Topic: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var color: Int
}

struct Library: Codable, Equatable {
    var tasks: [TaskItem] = []
    var ideas: [Idea] = []
    var topics: [Topic] = []
    var projects: [Project] = []
}

extension Library {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tasks = try c.decodeIfPresent([TaskItem].self, forKey: .tasks) ?? []
        ideas = try c.decodeIfPresent([Idea].self, forKey: .ideas) ?? []
        topics = try c.decodeIfPresent([Topic].self, forKey: .topics) ?? []
        projects = try c.decodeIfPresent([Project].self, forKey: .projects) ?? []
    }
}

/// Where everything lives. TAI_DATA points test runs at a separate folder.
enum Place {
    static let isTest = ProcessInfo.processInfo.environment["TAI_DATA"] != nil
    static let folder: URL = {
        let url: URL
        if let path = ProcessInfo.processInfo.environment["TAI_DATA"] {
            url = URL(fileURLWithPath: path)
        } else {
            url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("ToDock")
            let old = url.deletingLastPathComponent().appendingPathComponent("Tasks and Ideas")
            if !adopt(old, as: url) { return old }
        }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    static let home: URL = {
        if let path = ProcessInfo.processInfo.environment["TAI_HOME"] { return URL(fileURLWithPath: path) }
        return FileManager.default.homeDirectoryForCurrentUser
    }()
    static let defaults: UserDefaults = {
        if isTest { return UserDefaults(suiteName: "com.hutoflow.todock.test")! }
        let mine = UserDefaults.standard
        // Settings kept under the app's earlier identifiers.
        if mine.object(forKey: "launched") == nil, let old = ["local.todock", "local.tasksandideas"].lazy.compactMap({ mine.persistentDomain(forName: $0) }).first {
            for key in ["prefs", "launched"] { if let value = old[key] { mine.set(value, forKey: key) } }
        }
        return mine
    }()

    /// The app was called Tasks and Ideas before. Its lists are copied once; the old folder stays as it was.
    /// False when they could not be copied: then the old folder has to stay in use.
    static func adopt(_ old: URL, as new: URL) -> Bool {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: new.path), fm.fileExists(atPath: old.path) else { return true }
        // Copied aside first, so a half-done copy is never taken for the real thing.
        let aside = new.deletingLastPathComponent().appendingPathComponent(".ToDock \(UUID().uuidString)")
        do {
            try fm.copyItem(at: old, to: aside)
            try fm.moveItem(at: aside, to: new)
        } catch { try? fm.removeItem(at: aside) }
        return fm.fileExists(atPath: new.path)
    }
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var library = Library()
    /// Set when something needs the person's attention, such as a file that could not be read or saved.
    @Published var problem: String?
    /// The current day. Moves on by itself at midnight, and tasks for the new day join Today.
    @Published private(set) var dayKey: String

    private var history: [Library] = []
    private let file: URL
    /// Tests can set another time.
    var clock: () -> Date = { Date() }

    init(file: URL = Place.folder.appendingPathComponent("library.json")) {
        self.file = file
        dayKey = Days.key(Date())
        load()
        let changed: @Sendable (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.refreshDay() } }
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main, using: changed)
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: changed)
    }

    func refreshDay() {
        let now = Days.key(clock())
        guard now != dayKey else { return }
        dayKey = now
        // The menu bar count listens to the library.
        library = library
    }

    // MARK: Reading

    func tasks(on when: When) -> [TaskItem] { library.tasks.filter { !$0.isDone && Days.place($0, today: dayKey) == when } }
    var today: [TaskItem] { tasks(on: .today) }
    var later: [TaskItem] { tasks(on: .later) }
    var done: [TaskItem] { done(in: nil) }
    /// Nil means every task.
    func tasks(in project: UUID?) -> [TaskItem] { library.tasks.filter { project == nil || $0.project == project } }
    func done(in project: UUID?) -> [TaskItem] {
        tasks(in: project).filter(\.isDone).sorted { $0.doneAt! > $1.doneAt! }
    }
    func project(_ id: UUID?) -> Project? { library.projects.first { $0.id == id } }
    /// A task shows its project's colour, or its own when it has none.
    func color(of task: TaskItem) -> Color { project(task.project).map { Palette.dot($0.color) } ?? Palette.task(task.color) }
    func ideas(in topic: UUID?) -> [Idea] { library.ideas.filter { $0.topic == topic } }
    func topic(_ id: UUID?) -> Topic? { library.topics.first { $0.id == id } }

    // MARK: Changing

    var canUndo: Bool { !history.isEmpty }

    func undo() {
        guard let last = history.popLast() else { return }
        library = last
        save()
    }

    /// With `joined` the change belongs to the one before it, and both are undone together.
    private func change(joined: Bool = false, _ edit: (inout Library) -> Void) {
        let before = library
        var next = library
        edit(&next)
        guard next != before else { return }
        if !joined { history.append(before) }
        if history.count > 50 { history.removeFirst() }
        library = next
        save()
    }

    @discardableResult
    func addTask(_ title: String, on when: When = .today, project: UUID? = nil, start: Int? = nil, length: Int? = nil) -> UUID? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let next = ((library.tasks.max { $0.created < $1.created }?.color ?? -1) + 1) % Palette.tasks.count
        var item = TaskItem(title: title, color: next, project: project)
        item.put(when)
        if case .day(let key) = when, let start { item.schedule(key, start: start, length: length ?? TaskItem.usualLength) }
        change { $0.tasks.insert(item, at: 0) }
        return item.id
    }

    @discardableResult
    func addIdea(_ text: String, topic: UUID?) -> UUID? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let idea = Idea(text: text, topic: topic)
        change { $0.ideas.insert(idea, at: 0) }
        return idea.id
    }

    func updateTask(_ id: UUID, _ edit: (inout TaskItem) -> Void) {
        change { lib in
            guard let i = lib.tasks.firstIndex(where: { $0.id == id }) else { return }
            edit(&lib.tasks[i])
        }
    }

    func updateIdea(_ id: UUID, joined: Bool = false, _ edit: (inout Idea) -> Void) {
        change(joined: joined) { lib in
            guard let i = lib.ideas.firstIndex(where: { $0.id == id }) else { return }
            edit(&lib.ideas[i])
        }
    }

    func deleteTask(_ id: UUID) { change { $0.tasks.removeAll { $0.id == id } } }
    func deleteIdea(_ id: UUID) { change { $0.ideas.removeAll { $0.id == id } } }
    func clearDone(in project: UUID? = nil) { change { $0.tasks.removeAll { $0.isDone && (project == nil || $0.project == project) } } }

    func makeTask(from id: UUID) {
        guard let idea = library.ideas.first(where: { $0.id == id }) else { return }
        change { lib in
            lib.ideas.removeAll { $0.id == id }
            lib.tasks.insert(TaskItem(title: idea.text, color: lib.tasks.count % Palette.tasks.count), at: 0)
        }
    }

    /// Moves a task to a section. One that is already there keeps its own day.
    func moveTask(_ id: UUID, to when: When) {
        updateTask(id) { if Days.place($0, today: dayKey) != when { $0.put(when, today: dayKey) } }
    }

    /// Puts a task right before another one, in that task's section.
    func moveTask(_ id: UUID, before target: UUID) {
        guard id != target else { return }
        change { lib in
            guard let from = lib.tasks.firstIndex(where: { $0.id == id }),
                  let to = lib.tasks.firstIndex(where: { $0.id == target }) else { return }
            var item = lib.tasks.remove(at: from)
            if let when = lib.tasks.first(where: { $0.id == target }).map({ Days.place($0, today: dayKey) }), Days.place(item, today: dayKey) != when { item.put(when, today: dayKey) }
            // Removing an earlier item shifts the target, so dragging down lands after it.
            lib.tasks.insert(item, at: min(to, lib.tasks.count))
        }
    }

    @discardableResult
    func saveTopic(_ topic: Topic) -> UUID? {
        var topic = topic
        topic.name = topic.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !topic.name.isEmpty else { return nil }
        change { lib in
            if let i = lib.topics.firstIndex(where: { $0.id == topic.id }) { lib.topics[i] = topic }
            else { lib.topics.append(topic) }
        }
        return topic.id
    }

    /// The topic goes, its ideas stay without a topic.
    func deleteTopic(_ id: UUID) {
        change { lib in
            lib.topics.removeAll { $0.id == id }
            for i in lib.ideas.indices where lib.ideas[i].topic == id { lib.ideas[i].topic = nil }
        }
    }

    func moveTopics(from: IndexSet, to: Int) { change { $0.topics.move(fromOffsets: from, toOffset: to) } }

    /// Saves a project and, when asked, puts a task into it in the same step.
    @discardableResult
    func saveProject(_ project: Project, for task: UUID? = nil) -> UUID? {
        var project = project
        project.name = project.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !project.name.isEmpty else { return nil }
        change { lib in
            if let i = lib.projects.firstIndex(where: { $0.id == project.id }) { lib.projects[i] = project }
            else { lib.projects.append(project) }
            if let i = lib.tasks.firstIndex(where: { $0.id == task }) { lib.tasks[i].project = project.id }
        }
        return project.id
    }

    /// The project goes, its tasks stay without a project.
    func deleteProject(_ id: UUID) {
        change { lib in
            lib.projects.removeAll { $0.id == id }
            for i in lib.tasks.indices where lib.tasks[i].project == id { lib.tasks[i].project = nil }
        }
    }

    func moveProjects(from: IndexSet, to: Int) { change { $0.projects.move(fromOffsets: from, toOffset: to) } }

    /// Only runs when the person chose automatic clean-up in Settings.
    func removeDone(olderThan days: Int) {
        guard days > 0 else { return }
        let limit = Date().addingTimeInterval(-Double(days) * 86400)
        change { $0.tasks.removeAll { ($0.doneAt ?? .distantFuture) < limit } }
    }

    // MARK: File

    private func load() {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            library = try decoder.decode(Library.self, from: Data(contentsOf: file))
        } catch {
            // Never write over a file we could not read.
            let name = "library-unreadable-\(Int(Date().timeIntervalSince1970)).json"
            try? FileManager.default.moveItem(at: file, to: Place.folder.appendingPathComponent(name))
            problem = "Your list could not be read. The file is kept as \(name)."
        }
    }

    private func save() {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(library).write(to: file, options: .atomic)
        } catch {
            problem = "Changes could not be saved: \(error.localizedDescription)"
        }
    }
}
