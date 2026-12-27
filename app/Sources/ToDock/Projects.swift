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

/// Quiet row above the tasks: All, every project, and + for a new one.
struct ProjectChips: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                ProjectChip(project: nil)
                ForEach(store.library.projects) { ProjectChip(project: $0) }
                Button { model.newProject() } label: {
                    Image(systemName: "plus").font(.system(size: 12, weight: .medium)).foregroundStyle(theme.mute)
                        .frame(width: 32, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(Pressable()).help("New project").accessibilityLabel("New project")
            }
        }
        .scrollIndicators(.never)
        .clipShape(Capsule())
        .padding(.top, 12)
        .accessibilityElement(children: .contain).accessibilityLabel("Projects")
    }
}

private struct ProjectChip: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    @Environment(\.theme) private var theme
    let project: Project?
    @State private var target = false

    var body: some View {
        let on = store.project(model.project)?.id == project?.id
        Button { withAnimation(.smooth(duration: 0.25)) { model.project = project?.id } } label: {
            AtMost(width: 150) { Text(project?.name ?? "All").lineLimit(1) }
                .text(13).foregroundStyle(on ? .white : theme.mute)
                .padding(.horizontal, 12).frame(height: 30)
                .background {
                    if on {
                        if let project { Palette.topic(project.color).clipShape(Capsule()) } else { Capsule().fill(theme.selected) }
                    }
                }
                .overlay { if target { Capsule().strokeBorder(theme.ink, lineWidth: 1.5) } }
                .contentShape(Capsule())
        }
        .buttonStyle(Pressable())
        .accessibilityLabel(project.map { "Project \($0.name)" } ?? "All tasks")
        .accessibilityAddTraits(on ? .isSelected : [])
        .onDrop(of: [.text], isTargeted: $target) { _ in
            guard let id = model.dragging else { return false }
            withAnimation(.smooth(duration: 0.3)) { store.updateTask(id) { $0.project = project?.id } }
            model.dragging = nil
            return true
        }
        .contextMenu {
            if let project {
                Button("Edit project") { model.editProject(project) }
                Button("Delete project", role: .destructive) { TopicEditor.deleteProject(project, model) }
            }
        }
    }
}
