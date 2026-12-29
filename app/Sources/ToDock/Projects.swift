import SwiftUI

/// A project has what a topic has: a name and a colour. Projects group tasks, topics group ideas.
typealias Project = Topic

/// A project that the end of the typed text could mean.
struct ProjectHit: Equatable {
    enum Target: Equatable { case existing(Project), create(String) }
    let target: Target
    /// The typed piece it stands for, in characters.
    let start: Int, end: Int

    var name: String {
        switch target {
        case .existing(let p): p.name
        case .create(let name): name
        }
    }
    var isNew: Bool { if case .create = target { true } else { false } }
}

enum ProjectMatch {
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// Projects whose name starts with the last word or words of the text. "#" matches from the first character
    /// and offers a new project when there is none. With `plain` off only "#" counts.
    static func find(_ text: String, _ projects: [Project], plain: Bool = true) -> [ProjectHit] {
        let chars = Array(text)
        func starts(_ i: Int) -> Bool { !chars[i].isWhitespace && (i == 0 || chars[i - 1].isWhitespace) }
        func matching(_ typed: String) -> [Project] {
            let hits = projects.filter { fold($0.name).hasPrefix(typed) }
            return hits.filter { fold($0.name) == typed } + hits.filter { fold($0.name) != typed }
        }

        if let hash = chars.indices.last(where: { chars[$0] == "#" && starts($0) }), hash + 1 == chars.count || !chars[hash + 1].isWhitespace {
            let query = String(chars[(hash + 1)...]), typed = fold(query)
            let hits = matching(typed)
            if !hits.isEmpty { return hits.map { ProjectHit(target: .existing($0), start: hash, end: chars.count) } }
            // "#Work call Anna": the name is complete and the task goes on.
            if let p = projects.filter({ typed.hasPrefix(fold($0.name) + " ") }).max(by: { $0.name.count < $1.name.count }) {
                return [ProjectHit(target: .existing(p), start: hash, end: min(chars.count, hash + 1 + p.name.count))]
            }
            // Not for "#12", and not once it reads like a sentence.
            if query.last?.isWhitespace == false, query.contains(where: \.isLetter), query.split(whereSeparator: \.isWhitespace).count <= 3 {
                return [ProjectHit(target: .create(query), start: hash, end: chars.count)]
            }
        }

        guard plain else { return [] }
        var found: [ProjectHit] = []
        for i in chars.indices where starts(i) {
            let piece = String(chars[i...])
            guard piece.trimmingCharacters(in: .whitespaces).count >= 2 else { continue }
            for p in matching(fold(piece)) where !found.contains(where: { $0.target == .existing(p) }) {
                found.append(ProjectHit(target: .existing(p), start: i, end: chars.count))
            }
        }
        return found
    }

    /// The text without the piece that named the project, ready for more typing.
    static func remove(_ hit: ProjectHit, from text: String) -> String {
        let chars = Array(text)
        let before = String(chars[..<hit.start]).trimmingCharacters(in: .whitespaces)
        let after = String(chars[hit.end...]).trimmingCharacters(in: .whitespaces)
        return before.isEmpty ? after : before + " " + after
    }

    /// The first colour no other project has.
    static func freeColor(_ projects: [Project]) -> Int {
        let used = Set(projects.map(\.color))
        return Palette.topics.indices.first { !used.contains($0) } ?? projects.count % Palette.topics.count
    }
}

/// One project offered under the field while its name is typed.
struct SuggestionRow: View {
    @Environment(\.theme) private var theme
    let hit: ProjectHit, on: Bool
    var size = 15.0
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 7) {
                if case .existing(let p) = hit.target { Circle().fill(Palette.dot(p.color)).frame(width: 8, height: 8) }
                else { Text("New project").foregroundStyle(theme.mute) }
                Text(hit.name).lineLimit(1)
                Spacer(minLength: 12)
                if on { Text(hit.isNew ? "↩ create project" : "↩ choose project").font(.system(size: size - 2)).foregroundStyle(theme.mute).fixedSize() }
            }
            .font(.system(size: size)).foregroundStyle(theme.ink)
            .padding(.horizontal, 14).frame(height: size + 21)
            .background { if on { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.ink.opacity(theme.glass ? 0.08 : 0.15)) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hit.isNew ? "Create project \(hit.name)" : "Choose project \(hit.name)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// As wide as its content, up to a limit.
struct AtMost: Layout {
    let width: Double
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        return view.sizeThatFits(.init(width: min(view.sizeThatFits(.unspecified).width, width, max(proposal.width ?? width, 0)), height: proposal.height))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .init(bounds.size))
    }
}

/// Quiet row above a list: All, every project or topic with its colour, and + for a new one.
struct GroupChips: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    @Environment(\.theme) private var theme
    /// Topics above the ideas instead of projects above the tasks.
    var topics = false

    var body: some View {
        let groups = topics ? store.library.topics : store.library.projects, kind = topics ? "topic" : "project"
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    GroupChip(group: nil, topics: topics)
                    ForEach(groups) { GroupChip(group: $0, topics: topics) }
                }
            }
            .scrollIndicators(.never)
            .clipShape(Capsule())
            if let shown = groups.first(where: { $0.id == (topics ? model.topic : model.project) }) {
                small("pencil", "Edit \(shown.name)") { topics ? model.topicEditor = shown : model.editProject(shown) }
            }
            small("plus", "New \(kind)") { topics ? model.newTopic() : model.newProject() }
        }
        .padding(.top, 10)
        .accessibilityElement(children: .contain).accessibilityLabel(topics ? "Topics" : "Projects")
    }

    private func small(_ icon: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.mute)
                .frame(width: 30, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(Pressable()).help(title).accessibilityLabel(title)
    }
}

/// Dropping a task or idea on a project or topic puts it there.
struct GroupDrop: ViewModifier {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    let group: UUID?, topics: Bool, radius: Double
    @Environment(\.theme) private var theme
    @State private var target = false

    func body(content: Content) -> some View {
        content
            .overlay { if target { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(theme.ink, lineWidth: 1.5) } }
            .onDrop(of: [.text], isTargeted: $target) { _ in
                // A task has no topic and an idea has no project, so the other kind changes nothing.
                guard let id = model.dragging else { return false }
                withAnimation(.smooth(duration: 0.3)) {
                    if topics { store.updateIdea(id) { $0.topic = group } } else { store.updateTask(id) { $0.project = group } }
                }
                model.dragging = nil
                return true
            }
    }
}

private struct GroupChip: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    @Environment(\.theme) private var theme
    let group: Topic?, topics: Bool

    var body: some View {
        let on = (topics ? store.topic(model.topic) : store.project(model.project))?.id == group?.id
        Button {
            withAnimation(.smooth(duration: 0.25)) { if topics { model.topic = group?.id } else { model.project = group?.id } }
        } label: {
            HStack(spacing: 6) {
                if let group, !on { Circle().fill(Palette.dot(group.color)).frame(width: 7, height: 7) }
                AtMost(width: 150) { Text(group?.name ?? "All").lineLimit(1) }
            }
            .text(13).foregroundStyle(on ? .white : theme.mute)
            .padding(.horizontal, 11).frame(height: 30)
            .background {
                if on {
                    if let group { Palette.topic(group.color).clipShape(Capsule()) } else { Capsule().fill(theme.selected) }
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(Pressable())
        .accessibilityLabel(group.map { "\(topics ? "Topic" : "Project") \($0.name)" } ?? (topics ? "All ideas" : "All tasks"))
        .accessibilityAddTraits(on ? .isSelected : [])
        .modifier(GroupDrop(group: group?.id, topics: topics, radius: 15))
        .contextMenu { if let group { GroupMenu(group: group, topics: topics) } }
    }
}

struct GroupMenu: View {
    @EnvironmentObject var model: PanelModel
    let group: Topic, topics: Bool
    var body: some View {
        Button("Edit \(topics ? "topic" : "project")") { topics ? model.topicEditor = group : model.editProject(group) }
        Button("Delete \(topics ? "topic" : "project")", role: .destructive) {
            topics ? TopicEditor.delete(group, model) : TopicEditor.deleteProject(group, model)
        }
    }
}
