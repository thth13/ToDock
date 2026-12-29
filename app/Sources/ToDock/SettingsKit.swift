import SwiftUI

// The look of the settings window: the same cards, colours and buttons as in the panel and the big window.

/// One page: its name, then its cards.
struct Page<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(title).text(24, .medium).accessibilityAddTraits(.isHeader).padding(.bottom, -4)
                content
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(EdgeInsets(top: 26, leading: 28, bottom: 32, trailing: 28))
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
        .toggleStyle(SwitchRow()).labeledContentStyle(LineRow()).buttonStyle(SoftButton())
        .text(14)
    }
}

/// A card of rows with a hairline between them, a quiet title above and a note below.
struct Block<Content: View>: View {
    @Environment(\.theme) private var theme
    var title: String?
    var note: String?
    @ViewBuilder let content: Content

    init(_ title: String? = nil, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.note = note; self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).text(13).foregroundStyle(theme.mute).padding(.horizontal, 16).accessibilityAddTraits(.isHeader) }
            _VariadicView.Tree(Rows(line: theme.line)) { content }
                .background(theme.card, in: shape)
                .overlay(shape.strokeBorder(theme.line, lineWidth: theme.glass ? 0.75 : 0.5))
            if let note { Text(note).text(12.5).foregroundStyle(theme.mute).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16) }
        }
    }

    private struct Rows: _VariadicView_UnaryViewRoot {
        let line: Color
        func body(children: _VariadicView.Children) -> some View {
            VStack(spacing: 0) {
                ForEach(children) { child in
                    child.padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 48)
                    if child.id != children.last?.id { line.frame(height: 1).padding(.leading, 16) }
                }
            }
        }
    }
}

private struct LineRow: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) { configuration.label }
            Spacer(minLength: 8)
            configuration.content
        }
    }
}

/// The whole row switches.
private struct SwitchRow: ToggleStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 14) {
                configuration.label
                Spacer(minLength: 8)
                Capsule().fill(on ? theme.action : theme.ink.opacity(0.16)).frame(width: 40, height: 24)
                    .overlay(alignment: on ? .trailing : .leading) {
                        Circle().fill(on ? theme.onAction : theme.glass ? .white : Color(hex: 0xc9c9ce)).padding(3).shadow(color: .black.opacity(0.15), radius: 1.5, y: 0.5)
                    }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).opacity(enabled ? 1 : 0.4)
        .animation(.snappy(duration: 0.2), value: on)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
    }
}

struct SoftButton: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled
    var strong = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: strong ? .medium : .regular)).lineLimit(1)
            .foregroundStyle(strong ? theme.onAction : theme.ink)
            .padding(.horizontal, 14).frame(height: 30)
            .background(strong ? theme.action : theme.ink.opacity(configuration.isPressed ? 0.18 : 0.1), in: Capsule())
            .contentShape(Capsule()).opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A row with a few answers side by side, or in a menu when there are many or they are long.
struct Choice<Value: Hashable>: View {
    @Environment(\.theme) private var theme
    let title: String
    @Binding var value: Value
    let options: [(String, Value)]
    var menu = false

    init(_ title: String, _ value: Binding<Value>, menu: Bool = false, _ options: [(String, Value)]) {
        self.title = title; _value = value; self.menu = menu; self.options = options
    }

    var body: some View {
        HStack(spacing: 14) {
            Text(title).accessibilityHidden(true)
            Spacer(minLength: 8)
            if menu {
                Menu {
                    Picker(title, selection: $value) { ForEach(options, id: \.1) { Text($0.0).tag($0.1) } }.pickerStyle(.inline).labelsHidden()
                } label: {
                    HStack(spacing: 7) {
                        Text(options.first { $0.1 == value }?.0 ?? "").lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(theme.mute)
                    }
                    .font(.system(size: 13)).padding(.horizontal, 13).frame(height: 30)
                    .background(theme.ink.opacity(0.1), in: Capsule()).contentShape(Capsule())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("\(title): \(options.first { $0.1 == value }?.0 ?? "")")
            } else {
                HStack(spacing: 0) {
                    ForEach(options, id: \.1) { name, option in
                        let on = option == value
                        Button { withAnimation(.snappy(duration: 0.2)) { value = option } } label: {
                            Text(name).font(.system(size: 13)).foregroundStyle(on ? .white : theme.mute)
                                .padding(.horizontal, 15).frame(height: 28)
                                .background { if on { Capsule().fill(theme.selected) } }.contentShape(Capsule())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(2).background(theme.ink.opacity(0.07), in: Capsule())
                .accessibilityElement(children: .contain).accessibilityLabel(title)
            }
        }
    }
}
