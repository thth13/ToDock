import SwiftUI

/// Settings page for projects, a twin of the Topics page.
struct ProjectsPage: View {
    @EnvironmentObject var store: Store
    @State private var name = ""
    @State private var deleting: Project?

    var body: some View {
        Form {
            Section {
                if store.library.projects.isEmpty { Text("No projects yet. Add the first one below.").foregroundStyle(.secondary) }
                List {
                    ForEach(store.library.projects) { project in ProjectLine(project: project) { deleting = project } }
                        .onMove { store.moveProjects(from: $0, to: $1) }
                }
                HStack {
                    TextField("New project", text: $name, prompt: Text("New project")).labelsHidden().onSubmit(add)
                    Button("Add", action: add).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                Text("Projects group your tasks. Drag to change the order.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete project", role: .destructive) { if let deleting { store.deleteProject(deleting.id) } }
        } message: { Text("Its tasks are kept without a project.") }
    }

    private func add() {
        if store.saveProject(Project(name: name, color: ProjectMatch.freeColor(store.library.projects))) != nil { name = "" }
    }
}

private struct ProjectLine: View {
    @EnvironmentObject var store: Store
    let project: Project
    let delete: () -> Void
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(Palette.topics.indices, id: \.self) { i in
                    Button(Palette.topics[i].name) { var p = project; p.color = i; store.saveProject(p) }
                }
            } label: { Palette.topic(project.color).frame(width: 22, height: 22).clipShape(RoundedRectangle(cornerRadius: 6)) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Color")
                .accessibilityLabel("Color of \(project.name)")
            TextField("Name", text: $name).labelsHidden().textFieldStyle(.plain).focused($focused)
                .onSubmit(rename).onChange(of: focused) { _, now in if !now { rename() } }
            let count = store.library.tasks.filter { $0.project == project.id && !$0.isDone }.count
            Text(count == 1 ? "1 task" : "\(count) tasks").foregroundStyle(.secondary)
            Button(action: delete) { Image(systemName: "trash") }.buttonStyle(.borderless).help("Delete project").accessibilityLabel("Delete \(project.name)")
        }
        .padding(.vertical, 3)
        .onAppear { name = project.name }
        .onChange(of: project.name) { _, now in name = now }
    }
    private func rename() {
        // The row may already be gone when its field loses focus.
        guard store.project(project.id) != nil else { return }
        var p = project
        p.name = name
        if store.saveProject(p) == nil { name = project.name }
    }
}
