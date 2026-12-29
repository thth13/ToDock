import SwiftUI

/// The field above the list, always in sight: type, press Return, done.
/// Day, project and topic appear below it once it is in use.
struct Composer: View {
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var theme
    @FocusState private var focused: Bool

    private var tasks: Bool { model.tab == .tasks }
    private var blank: Bool { model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var inUse: Bool { model.adding || !model.draft.isEmpty || model.dayFor == .draft }

    var body: some View {
        let hits = model.suggestions
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 10) {
                TextField("", text: $model.draft, prompt: Text(prompt).foregroundStyle(theme.mute), axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...(tasks ? 4 : 9)).text(15)
                    .focused($focused).onSubmit(submit)
                    .padding(.vertical, 12)
                    .accessibilityLabel(prompt)
                Button(action: add) {
                    Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(theme.onAction)
                        .frame(width: 30, height: 30).background(theme.action, in: Circle()).padding(.vertical, 7).contentShape(Rectangle())
                }
                .buttonStyle(Pressable()).disabled(blank).opacity(blank ? 0 : 1)
                .help("Add").accessibilityLabel("Add")
            }
            .padding(.leading, 42).padding(.trailing, 7)
            // Level with the first line, however many there are.
            .overlay(alignment: .topLeading) {
                Image(systemName: "plus").font(.system(size: 14, weight: .medium)).foregroundStyle(theme.mute)
                    .frame(width: 18, height: 44).padding(.leading, 14).accessibilityHidden(true)
            }
            if !hits.isEmpty {
                VStack(spacing: 2) {
                    ForEach(Array(hits.enumerated()), id: \.offset) { i, hit in
                        SuggestionRow(hit: hit, on: i == min(model.highlight, hits.count - 1), size: 14) { model.choose(hit); resume() }
                    }
                }
                .padding(.horizontal, 6).padding(.bottom, 8)
                .transition(.opacity)
            }
            if inUse { options.transition(.opacity) }
        }
        .foregroundStyle(theme.ink)
        .background(theme.field, in: shape)
        .overlay(shape.strokeBorder(model.adding ? theme.ink.opacity(0.38) : theme.line, lineWidth: 1))
        .contentShape(shape)
        .onTapGesture { model.idleField = false; focused = true }
        .animation(.snappy(duration: 0.2), value: inUse)
        .animation(.easeOut(duration: 0.12), value: blank)
        .animation(.snappy(duration: 0.18), value: hits.count)
        .onAppear { if model.adding { DispatchQueue.main.async { focused = true } } }
        .onChange(of: focused) { _, now in
            guard now != model.adding else { return }
            // Focus that nobody asked for in code came from a click.
            if now { model.idleField = false }
            model.adding = now
        }
        .onChange(of: model.adding) { _, now in if focused != now { DispatchQueue.main.async { focused = now; if now { Caret.toEnd() } } } }
        .onChange(of: model.dayFor) { old, now in if now == nil, old == .draft { resume() } }
        .onChange(of: model.topicEditor?.id) { _, now in if now == nil, !blank { resume() } }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 20, style: .continuous) }

    private var prompt: String {
        if tasks { return store.project(model.project).map { "Add a task to \($0.name)" } ?? "Add a task" }
        return store.topic(model.topic).map { "Add an idea to \($0.name)" } ?? "Add an idea"
    }

    private var options: some View {
        HStack(spacing: 6) {
            if tasks {
                Menu {
                    DayMenu(when: model.draftWhen) { model.draftWhen = $0 } pick: { model.dayFor = .draft }
                } label: { chip("calendar", Days.short(model.draftWhen, today: store.dayKey), on: model.draftWhen != .today) }
                    .accessibilityLabel("Day: \(Days.short(model.draftWhen, today: store.dayKey))")
                group("Project", store.library.projects, $model.draftProject) { model.newProject() }
            } else {
                group("Topic", store.library.topics, $model.draftTopic) { model.newTopic() }
            }
            Spacer(minLength: 4)
            if !tasks || store.project(model.draftProject) == nil { Text(tasks ? "# project" : "⇧↩ new line").font(.system(size: 12)).foregroundStyle(theme.mute).lineLimit(1).fixedSize().accessibilityHidden(true) }
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .padding(EdgeInsets(top: 0, leading: 8, bottom: 8, trailing: 12))
    }

    private func group(_ kind: String, _ list: [Topic], _ selection: Binding<UUID?>, new: @escaping () -> Void) -> some View {
        let chosen = list.first { $0.id == selection.wrappedValue }
        return Menu {
            Picker(kind, selection: selection) {
                ForEach(list) { Text($0.name).tag(UUID?.some($0.id)) }
                Text("No \(kind.lowercased())").tag(UUID?.none)
            }
            .pickerStyle(.inline).labelsHidden()
            Divider()
            Button("New \(kind.lowercased())…", action: new)
        } label: { chip(tasks ? "folder" : "tag", chosen?.name ?? kind, on: chosen != nil, dot: chosen?.color) }
            .accessibilityLabel(chosen.map { "\(kind): \($0.name)" } ?? "Choose a \(kind.lowercased())")
    }

    private func chip(_ icon: String, _ title: String, on: Bool, dot: Int? = nil) -> some View {
        HStack(spacing: 6) {
            if let dot { Circle().fill(Palette.dot(dot)).frame(width: 8, height: 8) } else { Image(systemName: icon).font(.system(size: 11, weight: .medium)) }
            AtMost(width: 120) { Text(title).lineLimit(1) }
        }
        .font(.system(size: 13)).foregroundStyle(on ? theme.ink : theme.mute)
        .padding(.horizontal, 10).frame(height: 28)
        .background(theme.ink.opacity(on ? 0.13 : 0.07), in: Capsule()).contentShape(Capsule())
        .fixedSize()
    }

    private func resume() { DispatchQueue.main.async { focused = true; Caret.toEnd() } }

    private func submit() {
        model.submit()
        DispatchQueue.main.async { focused = true }
    }

    /// Stays open after adding, so several can go in one after another.
    private func add() {
        model.add()
        DispatchQueue.main.async { focused = true }
    }
}
