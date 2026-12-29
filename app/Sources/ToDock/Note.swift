import SwiftUI

/// The idea that is open like a page of a notebook in the big window.
@MainActor
final class NoteState: ObservableObject {
    /// Set as long as the page is there, also while it grows and shrinks.
    @Published private(set) var id: UUID?
    @Published private(set) var expanded = false
    /// Where each card is, so the page can grow out of its own card and go back into it.
    var frames: [UUID: CGRect] = [:]
    static let space = "ideas"

    private var text = "", saved = ""
    /// The first save of a page can be undone; the later ones belong to it.
    private var joined = false
    private var pause: Task<Void, Never>?

    init() {
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
    }

    private func move(_ change: () -> Void, _ done: @escaping () -> Void = {}) {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(still ? .linear(duration: 0.01) : .smooth(duration: 0.42), completionCriteria: .logicallyComplete, change, completion: done)
    }

    func open(_ idea: Idea) {
        guard id != idea.id else { return }
        drop()
        text = idea.text; saved = idea.text; joined = false
        id = idea.id
        // The page is first drawn in the place of the card.
        DispatchQueue.main.async { self.move { self.expanded = true } }
    }

    func typed(_ new: String) {
        text = new
        pause?.cancel()
        pause = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { self?.save() }
        }
    }

    /// An emptied page leaves the idea as it was last.
    private func save(trimmed: Bool = false) {
        pause?.cancel()
        let bare = text.trimmingCharacters(in: .whitespacesAndNewlines), value = trimmed ? bare : text
        guard let id, !bare.isEmpty, value != saved else { return }
        Store.shared.updateIdea(id, joined: joined) { $0.text = value }
        saved = value; joined = true
    }

    /// Back into the card.
    func close() {
        guard let closing = id, expanded else { return }
        save(trimmed: true)
        // The card gets its new height first.
        DispatchQueue.main.async {
            let gone = { if self.id == closing, !self.expanded { self.id = nil } }
            self.move({ self.expanded = false }, gone)
            // A covered window may not run its movements to the end.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: gone)
        }
    }

    /// Without a movement: another list was chosen, or the window is gone.
    func drop() {
        guard id != nil else { return }
        save(trimmed: true)
        id = nil; expanded = false
    }
}

/// Grows from the card to the whole area. The words keep their final place and the page uncovers them,
/// because breaking the lines anew at every step would make them jump.
struct NotePage: View {
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var theme
    @ObservedObject var note: NoteState

    var body: some View {
        if let id = note.id, let idea = store.library.ideas.first(where: { $0.id == id }) {
            GeometryReader { geo in
                let whole = CGRect(origin: .zero, size: geo.size).inset(by: 16)
                let card = note.frames[id] ?? whole.inset(by: 40)
                let frame = note.expanded ? whole : card
                let shape = RoundedRectangle(cornerRadius: note.expanded ? 26 : 18, style: .continuous)
                ZStack(alignment: .topLeading) {
                    shape.fill(theme.glass ? .white : Color(hex: 0x161617))
                    shape.fill(store.topic(idea.topic).map { Palette.tint($0.color, theme) } ?? theme.card)
                    Text(idea.text).text(15).lineSpacing(2)
                        .padding(EdgeInsets(top: 12, leading: 16, bottom: 0, trailing: 16))
                        .frame(width: card.width, alignment: .topLeading).fixedSize(horizontal: false, vertical: true)
                        .opacity(note.expanded ? 0 : 1).accessibilityHidden(true)
                    NoteSheet(note: note, idea: idea)
                        .frame(width: whole.width, height: whole.height)
                        .opacity(note.expanded ? 1 : 0)
                }
                .frame(width: frame.width, height: frame.height, alignment: .topLeading)
                .clipShape(shape)
                .overlay(shape.strokeBorder(theme.line, lineWidth: 1))
                .shadow(color: .black.opacity(note.expanded ? 0.3 : 0), radius: 20, y: 8)
                .offset(x: frame.minX, y: frame.minY)
            }
            .id(id)
        }
    }
}

private extension CGRect {
    func inset(by d: Double) -> CGRect { insetBy(dx: d, dy: d) }
}

private struct NoteSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var theme
    let note: NoteState, idea: Idea
    @State private var text: String
    @FocusState private var focused: Bool

    init(note: NoteState, idea: Idea) { self.note = note; self.idea = idea; _text = State(initialValue: idea.text) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if let topic = store.topic(idea.topic) { Text(topic.name).fontWeight(.medium).lineLimit(1).foregroundStyle(Palette.label(topic.color, theme)) }
                Text(IdeaCard.day(idea.created)).foregroundStyle(theme.mute)
                Spacer()
                Button { note.close() } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 13, weight: .medium))
                        .frame(width: 34, height: 34).background(theme.ink.opacity(0.09), in: Circle()).contentShape(Circle())
                }
                .buttonStyle(Pressable()).help("Back to all ideas (Esc)").accessibilityLabel("Back to all ideas")
            }
            .text(13).padding(.leading, 28).padding(.trailing, 14).padding(.top, 14)
            // Told directly, not when the view is drawn again: that can come too late for the last letter.
            TextEditor(text: Binding(get: { text }, set: { text = $0; note.typed($0) }))
                .text(17).lineSpacing(5).scrollContentBackground(.hidden).scrollIndicators(.automatic)
                .focused($focused).accessibilityLabel("Idea")
                // The editor adds 5 points of its own.
                .padding(.leading, 23).padding(.trailing, 14).padding(.top, 10).padding(.bottom, 16)
        }
        .foregroundStyle(theme.ink)
        .onAppear { DispatchQueue.main.async { focused = true; Caret.toEnd() } }
    }
}
