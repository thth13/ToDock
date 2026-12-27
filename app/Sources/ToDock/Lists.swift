import SwiftUI
import UniformTypeIdentifiers

struct TasksList: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    @Environment(\.theme) private var theme
    @State private var hover = false

    var body: some View {
        let sections = Days.sections(store.tasks(in: project?.id), today: store.dayKey)
        VStack(alignment: .leading, spacing: 6) {
            if !store.library.projects.isEmpty { ProjectChips() }
            ForEach(sections) { section in
                heading(section.title, section.tasks.count, section.when)
                if section.tasks.isEmpty {
                    Text(emptyText).text(15).foregroundStyle(theme.mute)
                        .padding(.horizontal, 10).padding(.vertical, 10)
                }
                ForEach(section.tasks) { TaskRow(task: $0) }
            }
            if model.dragging != nil, sections.last?.when != .later { heading("Later", 0, .later) }
            if !finished.isEmpty { done }
        }
        .onHover { hover = $0 }
    }

    /// Nil when every task is shown.
    private var project: Project? { store.project(model.project) }
    private var finished: [TaskItem] { store.done(in: project?.id) }

    private var emptyText: String {
        if store.library.tasks.isEmpty { return "Add your first task with the + button" }
        if let project, store.tasks(in: project.id).isEmpty { return "No tasks in \(project.name) yet" }
        return finished.isEmpty ? "Nothing for today" : "All done for today"
    }

    private func heading(_ title: String, _ count: Int, _ when: When) -> some View {
        HStack(spacing: 8) {
            Text(title)
            if count > 0 { Text("\(count)").opacity(0.75) }
            Spacer()
            // Without projects there is no chip row, so the first one starts here, only while the pointer is over the list.
            if when == .today, store.library.projects.isEmpty {
                Button("New project") { model.newProject() }.buttonStyle(.plain).opacity(hover ? 1 : 0)
            }
        }
        .text(13).foregroundStyle(theme.mute)
        .padding(.horizontal, 10).padding(.top, 12)
        .contentShape(Rectangle())
        .onDrop(of: [.text], delegate: SectionDrop(when: when, model: model))
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var done: some View {
        HStack {
            Button { withAnimation(.smooth(duration: 0.3)) { model.showDone.toggle() } } label: {
                HStack(spacing: 6) {
                    Text("Done: \(finished.count)")
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(model.showDone ? 90 : 0))
                }
                .frame(minHeight: 40).contentShape(Rectangle())
            }
            Spacer()
            if model.showDone {
                Button("Clear") {
                    let n = finished.count
                    withAnimation(.smooth(duration: 0.3)) { store.clearDone(in: project?.id) }
                    model.showDone = false
                    model.say(n == 1 ? "1 task deleted" : "\(n) tasks deleted")
                }
            }
        }
        .buttonStyle(.plain)
        .text(13).foregroundStyle(theme.mute).padding(.horizontal, 10)
        if model.showDone { ForEach(finished) { TaskRow(task: $0) } }
    }
}

struct TaskRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var settings: Settings
    @Environment(\.theme) private var theme
    let task: TaskItem
    @State private var hover = false
    @State private var overBox = false

    private var leaving: Bool { model.leaving.contains(task.id) }
    private var checked: Bool { task.isDone || leaving || overBox }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                if task.isDone { withAnimation(.smooth(duration: 0.3)) { store.updateTask(task.id) { $0.doneAt = nil } } }
                else { model.complete(task) }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .fill(leaving ? Color(hex: 0x16090f) : task.isDone ? theme.mute : checked ? theme.ink : .clear)
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .strokeBorder(theme.box, lineWidth: checked ? 0 : 1.6)
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(leaving || theme.glass ? .white : .black)
                        .opacity(checked ? 1 : 0)
                }
                .frame(width: 22, height: 22)
                .frame(width: 50).frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(Pressable(scale: 0.88))
            .onHover { overBox = $0 && !task.isDone }
            .accessibilityLabel(task.isDone ? "Reopen: \(task.title)" : "Complete: \(task.title)")

            if model.editing == task.id {
                InlineEditor(text: task.title) { text in
                    if let text { store.updateTask(task.id) { $0.title = text } }
                    model.editing = nil
                }
                .padding(.trailing, 14)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title)
                        .strikethrough(task.isDone || leaving, color: leaving ? Color(hex: 0x16090f) : theme.box)
                        .fixedSize(horizontal: false, vertical: true)
                    if let from = Days.from(task, today: store.dayKey) { Text(from).text(12).foregroundStyle(quiet) }
                }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { model.editing = task.id }
                ZStack(alignment: .trailing) {
                    if let project = store.project(task.project), store.project(model.project) == nil {
                        AtMost(width: 104) { Text(project.name).lineLimit(1) }
                            .text(12).foregroundStyle(quiet)
                            .padding(.leading, 10).padding(.trailing, 16).opacity(hover ? 0 : 1)
                            .accessibilityLabel("Project \(project.name)")
                    }
                    more.opacity(hover ? 1 : 0)
                }
            }
        }
        .text(15)
        .foregroundStyle(leaving ? Color(hex: 0x16090f) : task.isDone ? theme.mute : theme.ink)
        .frame(minHeight: settings.p.compactRows ? 40 : task.isDone ? 44 : 54)
        .background(background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .opacity(model.dragging == task.id ? 0.35 : 1)
        .animation(.easeOut(duration: 0.18), value: hover)
        .animation(.easeOut(duration: 0.2), value: leaving)
        .animation(.easeOut(duration: 0.5), value: model.fresh)
        .onHover { hover = $0 }
        .contextMenu { menu }
        .onDrag {
            model.dragging = task.id
            return NSItemProvider(object: task.id.uuidString as NSString)
        }
        .onDrop(of: [.text], delegate: TaskDrop(target: task, model: model))
        .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                removal: .offset(x: 24).combined(with: .opacity)))
    }

    private var quiet: Color { leaving ? Color(hex: 0x16090f) : theme.mute }

    private var background: Color {
        if leaving { return Palette.task(task.color) }
        if task.isDone { return hover ? theme.card : .clear }
        if model.fresh == task.id { return theme.glass ? .white : Color(hex: 0x3a3a3e) }
        return hover ? theme.cardHover : theme.card
    }

    private var more: some View {
        Menu { menu } label: { Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden)
            .frame(width: 28, height: 28).padding(.trailing, 8)
            .accessibilityLabel("More actions for \(task.title)")
    }

    @ViewBuilder private var menu: some View {
        Button("Edit") { model.editing = task.id }
        if !task.isDone {
            Menu("Day") {
                DayMenu(when: Days.place(task, today: store.dayKey)) { when in
                    withAnimation(.smooth(duration: 0.3)) { store.updateTask(task.id) { $0.put(when) } }
                } pick: { model.dayFor = .task(task.id) }
            }
        }
        Menu("Project") {
            Picker("Project", selection: Binding(get: { store.project(task.project)?.id }, set: setProject)) {
                ForEach(store.library.projects) { Text($0.name).tag(UUID?.some($0.id)) }
                Text("None").tag(UUID?.none)
            }
            .pickerStyle(.inline).labelsHidden()
            Divider()
            Button("New project…") { model.newProject(for: task.id) }
        }
        Picker("Color", selection: Binding(get: { task.color % Palette.tasks.count },
                                           set: { c in store.updateTask(task.id) { $0.color = c } })) {
            ForEach(Palette.tasks.indices, id: \.self) { Text(Palette.tasks[$0].name).tag($0) }
        }
        Divider()
        Button("Delete", role: .destructive) {
            withAnimation(.smooth(duration: 0.3)) { store.deleteTask(task.id) }
            model.say("Task deleted")
        }
    }

    private func setProject(_ id: UUID?) {
        withAnimation(.smooth(duration: 0.3)) { store.updateTask(task.id) { $0.project = id } }
        // In a narrowed list the task leaves the view, so say where it went.
        if let shown = store.project(model.project), shown.id != id { model.say(store.project(id).map { "Moved to \($0.name)" } ?? "Removed from \(shown.name)") }
    }
}

/// Edits text in place. Return saves, Escape or an empty field leaves it as it was.
struct InlineEditor: View {
    @State var text: String
    let finish: (String?) -> Void
    @FocusState private var focused: Bool
    @State private var ended = false

    var body: some View {
        TextField("", text: $text, axis: .vertical)
            .textFieldStyle(.plain).lineLimit(1...6)
            .focused($focused)
            .onSubmit { end() }
            .onChange(of: focused) { _, now in if !now { end() } }
            .onAppear { DispatchQueue.main.async { focused = true } }
    }
    private func end() {
        guard !ended else { return }
        ended = true
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        finish(value.isEmpty ? nil : value)
    }
}

private struct TaskDrop: DropDelegate {
    let target: TaskItem
    let model: PanelModel
    func dropEntered(info: DropInfo) {
        guard let id = model.dragging, id != target.id, !target.isDone else { return }
        withAnimation(.smooth(duration: 0.25)) { Store.shared.moveTask(id, before: target.id) }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { model.dragging = nil; return true }
}

private struct SectionDrop: DropDelegate {
    let when: When
    let model: PanelModel
    func dropEntered(info: DropInfo) {
        guard let id = model.dragging else { return }
        withAnimation(.smooth(duration: 0.25)) { Store.shared.moveTask(id, to: when) }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { model.dragging = nil; return true }
}

// MARK: Ideas

struct IdeasList: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    @Environment(\.theme) private var theme
    var wide = false

    var body: some View {
        if let topic = store.topic(model.topic) { inside(topic) } else { overview }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: wide ? 3 : 2), spacing: 10) {
                ForEach(store.library.topics) { TopicTile(topic: $0, height: wide ? 112 : 148) }
                Button { model.topicEditor = Topic(name: "", color: nextColor) } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "plus").font(.system(size: 18, weight: .medium))
                        Text("New topic").text(14)
                    }
                    .foregroundStyle(theme.mute)
                    .frame(maxWidth: .infinity)
                    .frame(height: store.library.topics.isEmpty ? 84 : wide ? 112 : 148)
                    .background(theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(Pressable())
            }
            .padding(.top, 12)
            let loose = store.ideas(in: nil)
            Text("No topic").text(13).foregroundStyle(theme.mute).padding(.horizontal, 10).padding(.top, 10)
                .accessibilityAddTraits(.isHeader)
            if loose.isEmpty {
                Text(store.library.ideas.isEmpty ? "Write down your first idea with the + button" : "Every idea has a topic")
                    .text(15).foregroundStyle(theme.mute).padding(.horizontal, 10).padding(.vertical, 6)
            }
            ForEach(loose) { IdeaCard(idea: $0) }
        }
    }

    private var nextColor: Int {
        let used = Set(store.library.topics.map(\.color))
        return Palette.topics.indices.first { !used.contains($0) } ?? store.library.topics.count % Palette.topics.count
    }

    private func inside(_ topic: Topic) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 10) {
                Button { withAnimation(.smooth(duration: 0.25)) { model.topic = nil } } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold))
                        Text(topic.name).text(24, .medium).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("\(topic.name), back to all topics")
                Button { model.topicEditor = topic } label: {
                    Image(systemName: "pencil").font(.system(size: 15, weight: .medium)).frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Edit topic").accessibilityLabel("Edit topic")
            }
            .foregroundStyle(.white)
            .padding(16).frame(height: wide ? 88 : 116)
            .background(Palette.topic(topic.color))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.top, 12)
            let ideas = store.ideas(in: topic.id)
            if ideas.isEmpty {
                Text("No ideas here yet. Add one with the + button").text(15).foregroundStyle(theme.mute).padding(10)
            }
            ForEach(ideas) { IdeaCard(idea: $0) }
        }
    }
}

private struct TopicTile: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    let topic: Topic
    let height: Double
    @State private var hover = false
    @State private var target = false

    var body: some View {
        let ideas = store.ideas(in: topic.id)
        Button { withAnimation(.smooth(duration: 0.25)) { model.topic = topic.id } } label: {
            VStack(alignment: .leading) {
                HStack(alignment: .top) {
                    Text(topic.name).text(18, .medium).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 6)
                    Text("\(ideas.count)").text(18).opacity(0.85)
                }
                Spacer(minLength: 0)
                Text(ideas.first?.text ?? "No ideas yet").text(13).lineLimit(height < 130 ? 2 : 3).multilineTextAlignment(.leading)
                    .opacity(ideas.isEmpty ? 0.75 : 1)
            }
            .foregroundStyle(.white)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading).frame(height: height)
            .background(Palette.topic(topic.color))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white, lineWidth: target ? 2 : 0))
        }
        .buttonStyle(Pressable())
        .scaleEffect(hover || target ? 1.02 : 1)
        .animation(.easeOut(duration: 0.2), value: hover || target)
        .onHover { hover = $0 }
        .onDrop(of: [.text], isTargeted: $target) { _ in
            guard let id = model.dragging else { return false }
            withAnimation(.smooth(duration: 0.3)) { store.updateIdea(id) { $0.topic = topic.id } }
            model.dragging = nil
            return true
        }
        .contextMenu {
            Button("Edit topic") { model.topicEditor = topic }
            Button("Delete topic", role: .destructive) { TopicEditor.delete(topic, model) }
        }
    }
}

struct IdeaCard: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    @Environment(\.theme) private var theme
    let idea: Idea
    @State private var hover = false

    static func day(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.month(.abbreviated).day().locale(Locale(identifier: "en_US")))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                if model.editing == idea.id {
                    InlineEditor(text: idea.text) { text in
                        if let text { store.updateIdea(idea.id) { $0.text = text } }
                        model.editing = nil
                    }
                } else {
                    Text(idea.text).fixedSize(horizontal: false, vertical: true)
                }
                Text(Self.day(idea.created)).text(13).foregroundStyle(theme.mute)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Menu { menu } label: { Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .frame(width: 28, height: 22).opacity(hover ? 1 : 0)
                .accessibilityLabel("More actions for this idea")
        }
        .text(15).foregroundStyle(theme.ink)
        .padding(EdgeInsets(top: 13, leading: 16, bottom: 13, trailing: 8))
        .background(model.fresh == idea.id ? (theme.glass ? .white : Color(hex: 0x3a3a3e)) : hover ? theme.cardHover : theme.card,
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.editing = idea.id }
        .animation(.easeOut(duration: 0.18), value: hover)
        .animation(.easeOut(duration: 0.5), value: model.fresh)
        .onHover { hover = $0 }
        .contextMenu { menu }
        .onDrag {
            model.dragging = idea.id
            return NSItemProvider(object: idea.id.uuidString as NSString)
        }
        .transition(.opacity)
    }

    @ViewBuilder private var menu: some View {
        Button("Edit") { model.editing = idea.id }
        Button("Turn into a task") {
            withAnimation(.smooth(duration: 0.3)) { store.makeTask(from: idea.id) }
            model.say("Moved to Today")
        }
        Picker("Topic", selection: Binding(get: { idea.topic }, set: { t in
            withAnimation(.smooth(duration: 0.3)) { store.updateIdea(idea.id) { $0.topic = t } }
        })) {
            Text("No topic").tag(UUID?.none)
            ForEach(store.library.topics) { Text($0.name).tag(UUID?.some($0.id)) }
        }
        Divider()
        Button("Delete", role: .destructive) {
            withAnimation(.smooth(duration: 0.3)) { store.deleteIdea(idea.id) }
            model.say("Idea deleted")
        }
    }
}

/// Small form for a new or existing topic or project.
struct TopicEditor: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    @Environment(\.theme) private var theme
    @State var topic: Topic
    var project = false
    @FocusState private var focused: Bool

    private var kind: String { project ? "project" : "topic" }
    private var exists: Bool { (project ? store.project(topic.id) : store.topic(topic.id)) != nil }
    private var blank: Bool { topic.name.trimmingCharacters(in: .whitespaces).isEmpty }

    static func delete(_ topic: Topic, _ model: PanelModel) {
        withAnimation(.smooth(duration: 0.3)) { Store.shared.deleteTopic(topic.id) }
        if model.topic == topic.id { model.topic = nil }
        model.topicEditor = nil
        model.say("Topic deleted, its ideas are kept")
    }
    static func deleteProject(_ project: Project, _ model: PanelModel) {
        withAnimation(.smooth(duration: 0.3)) { Store.shared.deleteProject(project.id) }
        if model.project == project.id { model.project = nil }
        model.topicEditor = nil
        model.say("Project deleted, its tasks are kept")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(exists ? "Edit \(kind)" : "New \(kind)").text(17, .medium)
            TextField("Name", text: $topic.name)
                .textFieldStyle(.plain).text(16).focused($focused).onSubmit(save)
                .padding(.horizontal, 14).frame(height: 42)
                .background(theme.glass ? Color.black.opacity(0.07) : Color(hex: 0x2c2c2f), in: Capsule())
            HStack(spacing: 0) {
                ForEach(Palette.topics.indices, id: \.self) { i in
                    Button { topic.color = i } label: {
                        Palette.topic(i).frame(width: 24, height: 24).clipShape(Circle())
                            .padding(3).overlay(Circle().strokeBorder(theme.ink, lineWidth: topic.color == i ? 1.6 : 0))
                    }
                    .buttonStyle(.plain).frame(maxWidth: .infinity)
                    .accessibilityLabel(Palette.topics[i].name)
                    .accessibilityAddTraits(topic.color == i ? .isSelected : [])
                }
            }
            HStack(spacing: 14) {
                if exists { Button("Delete") { project ? Self.deleteProject(topic, model) : Self.delete(topic, model) }.foregroundStyle(theme.mute) }
                Spacer()
                Button("Cancel") { model.topicEditor = nil }.foregroundStyle(theme.mute)
                Button(action: save) {
                    Text(exists ? "Save" : "Create").fontWeight(.medium).foregroundStyle(theme.onAction)
                        .padding(.horizontal, 16).frame(height: 36).background(theme.action, in: Capsule())
                }
                .opacity(blank ? 0.4 : 1).disabled(blank)
            }
            .buttonStyle(.plain).text(14)
        }
        .foregroundStyle(theme.ink)
        .padding(18).frame(width: 316)
        .background(theme.pop, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 26, y: 14)
        .onAppear { DispatchQueue.main.async { focused = true } }
    }

    private func save() {
        guard !blank else { return }
        withAnimation(.smooth(duration: 0.3)) {
            if project {
                let new = !exists, id = store.saveProject(topic, for: model.projectTask)
                if new, model.projectTask == nil { model.project = id }
            } else { store.saveTopic(topic) }
        }
        model.topicEditor = nil
    }
}
