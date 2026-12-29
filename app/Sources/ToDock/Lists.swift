import SwiftUI
import UniformTypeIdentifiers

struct TasksList: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    @Environment(\.theme) private var theme
    /// The big window has its own list of projects at the side.
    var chips = true

    var body: some View {
        let sections = Days.sections(store.tasks(in: project?.id).filter { model.matches($0.title) }, today: store.dayKey)
        VStack(alignment: .leading, spacing: 6) {
            if chips, !store.library.projects.isEmpty { GroupChips() }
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
    }

    /// Nil when every task is shown.
    private var project: Project? { store.project(model.project) }
    private var finished: [TaskItem] { store.done(in: project?.id).filter { model.matches($0.title) } }

    private var emptyText: String {
        if !model.search.isEmpty { return "Nothing found for today" }
        if store.library.tasks.isEmpty { return "Your tasks will be here. Add the first one above" }
        if let project, store.tasks(in: project.id).isEmpty { return "No tasks in \(project.name) yet" }
        return finished.isEmpty ? "Nothing for today" : "All done for today"
    }

    private func heading(_ title: String, _ count: Int, _ when: When) -> some View {
        HStack(spacing: 8) {
            Text(title)
            if count > 0 { Text("\(count)").opacity(0.75) }
            Spacer()
            // Without projects there is no chip row, so the first one starts here.
            if chips, when == .today, store.library.projects.isEmpty {
                Button("New project") { model.newProject() }.buttonStyle(.plain)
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
            if model.showDone, model.search.isEmpty {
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
                    else if let start = task.start, !task.isDone { Text(Days.span(start, task.minutes, settings.p.clock)).text(12).monospacedDigit().foregroundStyle(quiet) }
                }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { model.editing = task.id }
                if let project, store.project(model.project) == nil {
                    AtMost(width: 104) { Text(project.name).lineLimit(1) }
                        .text(12, .medium).foregroundStyle(leaving ? quiet : task.isDone ? theme.mute : Palette.label(project.color, theme))
                        .padding(.leading, 10).padding(.trailing, 16)
                        .accessibilityLabel("Project \(project.name)")
                }
            }
        }
        .text(15)
        .foregroundStyle(leaving ? Color(hex: 0x16090f) : task.isDone ? theme.mute : theme.ink)
        .frame(minHeight: settings.p.compactRows ? 40 : task.isDone ? 44 : 54)
        .overlay(alignment: .trailing) {
            if model.editing != task.id, !leaving {
                RowTools(name: task.title, edit: { model.editing = task.id }, delete: { model.delete(task) }) { menu }
                    .padding(.leading, 6).padding(.trailing, 8)
                    // Covers the end of the text under it.
                    .background(background.opacity(hover ? 1 : 0))
                    .opacity(hover ? 1 : 0)
            }
        }
        .background(background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay { if theme.glass, !task.isDone { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.line, lineWidth: 0.75) } }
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
        .modifier(Swipeable(id: task.id, edit: { model.editing = task.id }, delete: { model.delete(task) }))
        .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                removal: .offset(x: 24).combined(with: .opacity)))
    }

    private var quiet: Color { leaving ? Color(hex: 0x16090f) : theme.mute }

    private var project: Project? { store.project(task.project) }

    private var background: Color {
        if leaving { return store.color(of: task) }
        if task.isDone { return hover ? theme.card : .clear }
        if model.fresh == task.id { return theme.fresh }
        if let project { return Palette.tint(project.color, theme, hover: hover) }
        return hover ? theme.cardHover : theme.card
    }

    private var menu: some View { TaskMenu(task: task) }
}

/// Everything that can be done with a task, for its row and its place in the calendar.
struct TaskMenu: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    let task: TaskItem

    private var project: Project? { store.project(task.project) }

    @ViewBuilder var body: some View {
        Button("Edit") { model.editing = task.id }
        if !task.isDone {
            Menu("Day") {
                DayMenu(when: Days.place(task, today: store.dayKey)) { when in
                    withAnimation(.smooth(duration: 0.3)) { store.updateTask(task.id) { $0.put(when, today: store.dayKey) } }
                } pick: { model.dayFor = .task(task.id) }
            }
            if task.start != nil {
                Button("Remove time") { withAnimation(.smooth(duration: 0.3)) { store.updateTask(task.id) { $0.start = nil } } }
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
        // With a project the project's colour is shown.
        if project == nil {
            Picker("Color", selection: Binding(get: { task.color % Palette.tasks.count },
                                               set: { c in store.updateTask(task.id) { $0.color = c } })) {
                ForEach(Palette.tasks.indices, id: \.self) { Text(Palette.tasks[$0].name).tag($0) }
            }
        }
        Divider()
        Button("Delete", role: .destructive) { model.delete(task) }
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
    var lines = 6
    let finish: (String?) -> Void
    @FocusState private var focused: Bool
    @State private var ended = false

    var body: some View {
        TextField("", text: $text, axis: .vertical)
            .textFieldStyle(.plain).lineLimit(1...lines)
            .focused($focused)
            .onSubmit { end() }
            .onChange(of: focused) { _, now in if !now { end() } }
            .onAppear { DispatchQueue.main.async { focused = true; Caret.toEnd() } }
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

/// Every idea in one list, each in the colour of its topic.
struct IdeasList: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    @Environment(\.theme) private var theme
    /// The big window has its own list of topics at the side.
    var chips = true
    /// More than one only in the big window, where long ideas are shown whole.
    var columns = 1

    var body: some View {
        let topic = store.topic(model.topic)
        let ideas = store.library.ideas.filter { (topic == nil || $0.topic == topic?.id) && model.matches($0.text) }
        VStack(alignment: .leading, spacing: 6) {
            if chips {
                if store.library.topics.isEmpty {
                    HStack(spacing: 8) {
                        Text("Ideas").accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button("New topic") { model.newTopic() }.buttonStyle(.plain)
                    }
                    .text(13).foregroundStyle(theme.mute).padding(.horizontal, 10).padding(.top, 12)
                } else { GroupChips(topics: true).padding(.bottom, 2) }
            }
            if ideas.isEmpty {
                Text(empty(topic)).text(15).foregroundStyle(theme.mute).padding(.horizontal, 10).padding(.vertical, 10)
            }
            if columns == 1 { ForEach(ideas) { IdeaCard(idea: $0, whole: !chips) } }
            else {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(0..<columns, id: \.self) { column in
                        VStack(spacing: 10) {
                            ForEach(Array(ideas.enumerated()).filter { $0.offset % columns == column }.map(\.element)) { IdeaCard(idea: $0, whole: true) }
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
            }
        }
    }

    private func empty(_ topic: Topic?) -> String {
        if !model.search.isEmpty { return "Nothing found" }
        return topic.map { "No ideas in \($0.name) yet" } ?? "Your ideas will be here. Write the first one above"
    }
}

struct IdeaCard: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    @Environment(\.theme) private var theme
    let idea: Idea
    /// Long ideas are not shortened.
    var whole = false
    @State private var hover = false
    @State private var unfolded = false

    static func day(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.month(.abbreviated).day().locale(Locale(identifier: "en_US")))
    }

    private var topic: Topic? { store.topic(idea.topic) }
    /// About seven lines in the panel.
    private var long: Bool { !whole && (idea.text.count > 260 || idea.text.filter(\.isNewline).count > 6) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.editing == idea.id {
                InlineEditor(text: idea.text, lines: 16) { text in
                    if let text { store.updateIdea(idea.id) { $0.text = text } }
                    model.editing = nil
                }
            } else {
                Text(idea.text).lineLimit(long && !unfolded ? 6 : nil).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                if let topic {
                    AtMost(width: 140) { Text(topic.name).lineLimit(1) }.fontWeight(.medium).foregroundStyle(Palette.label(topic.color, theme))
                        .accessibilityLabel("Topic \(topic.name)")
                }
                Text(Self.day(idea.created))
                if long, model.editing != idea.id {
                    Button(unfolded ? "Show less" : "Show all") { withAnimation(.smooth(duration: 0.25)) { unfolded.toggle() } }
                        .buttonStyle(.plain).underline()
                }
            }
            .text(12).foregroundStyle(theme.mute)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .text(15).foregroundStyle(theme.ink)
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 11, trailing: 16))
        .overlay(alignment: .bottomTrailing) {
            if model.editing != idea.id {
                RowTools(name: "this idea", edit: edit, delete: { model.delete(idea) }) { menu }
                    .padding(.trailing, 8).padding(.bottom, 4).opacity(hover ? 1 : 0)
            }
        }
        .background(background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay { if theme.glass { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.line, lineWidth: 0.75) } }
        .contentShape(Rectangle())
        .onTapGesture(count: whole ? 1 : 2, perform: edit)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(NoteState.space)) } action: { if whole { model.note.frames[idea.id] = $0 } }
        .onDisappear { model.note.frames[idea.id] = nil }
        .animation(.easeOut(duration: 0.18), value: hover)
        .animation(.easeOut(duration: 0.5), value: model.fresh)
        .onHover { hover = $0 }
        .contextMenu { menu }
        .onDrag {
            model.dragging = idea.id
            return NSItemProvider(object: idea.id.uuidString as NSString)
        }
        .modifier(Swipeable(id: idea.id, edit: edit, delete: { model.delete(idea) }))
        .transition(.opacity)
    }

    /// The big window has room for a whole page.
    private func edit() { if whole { model.note.open(idea) } else { model.editing = idea.id } }

    private var background: Color {
        if model.fresh == idea.id { return theme.fresh }
        if let topic { return Palette.tint(topic.color, theme, hover: hover) }
        return hover ? theme.cardHover : theme.card
    }

    @ViewBuilder private var menu: some View {
        Button("Edit", action: edit)
        Button("Turn into a task") {
            withAnimation(.smooth(duration: 0.3)) { store.makeTask(from: idea.id) }
            model.say("Moved to Today")
        }
        Picker("Topic", selection: Binding(get: { topic?.id }, set: { t in
            withAnimation(.smooth(duration: 0.3)) { store.updateIdea(idea.id) { $0.topic = t } }
        })) {
            Text("No topic").tag(UUID?.none)
            ForEach(store.library.topics) { Text($0.name).tag(UUID?.some($0.id)) }
        }
        Divider()
        Button("Delete", role: .destructive) { model.delete(idea) }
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
                .background(theme.glass ? Color.black.opacity(0.08) : Color(hex: 0x2c2c2f), in: Capsule())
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
            } else {
                let new = !exists, id = store.saveTopic(topic)
                if new { model.topic = id }
            }
        }
        model.topicEditor = nil
    }
}
