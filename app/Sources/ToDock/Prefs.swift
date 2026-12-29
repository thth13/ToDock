import SwiftUI
import Carbon.HIToolbox

enum PanelStyle: String, Codable, CaseIterable { case edge, island, glass }
enum Side: String, Codable, CaseIterable { case left, right }
enum Height: String, Codable, CaseIterable { case top, middle, bottom }
enum HideWhen: String, Codable, CaseIterable { case never, clickElsewhere, pointerLeaves }
enum OpenOn: String, Codable, CaseIterable { case click, hover }
enum Landscape: String, Codable, CaseIterable { case auto, morning, day, sunset, night }
enum ClockStyle: String, Codable, CaseIterable { case system, h24, h12 }

struct Shortcut: Codable, Equatable {
    var key: Int
    var modifiers: Int
}

struct Prefs: Codable, Equatable {
    /// Raised when a default changes and stored settings have to follow.
    var version = 2
    // Look
    var style = PanelStyle.edge
    var edgeSide = Side.right
    var glassSide = Side.left
    var position = Height.middle
    var panelHeight = 718.0
    var textScale = 1.0
    var compactRows = false
    var landscape = Landscape.auto
    var showCard = true
    var clock = ClockStyle.system
    var showDate = true
    var showWeekly = true
    var showReset = true
    var showPlayer = true
    var showClaude = true
    var showChatGPT = true
    var menuBarCount = true
    // Behaviour
    var openOn = OpenOn.hover
    var hideWhen = HideWhen.pointerLeaves
    var followPointer = false
    var overFullScreen = false
    var removeDoneAfter = 0
    // Shortcuts
    var toggleKey: Shortcut? = Shortcut(key: kVK_ANSI_T, modifiers: optionKey)
    var addKey: Shortcut? = Shortcut(key: kVK_ANSI_N, modifiers: optionKey)
    var ideaKey: Shortcut?
    var centerKey: Shortcut? = Shortcut(key: kVK_ANSI_C, modifiers: optionKey)
    var windowKey: Shortcut?

    var side: Side { style == .glass ? glassSide : edgeSide }
}

@MainActor
final class Settings: ObservableObject {
    static let shared = Settings()
    private static let key = "prefs"

    @Published var p: Prefs {
        didSet {
            guard p != oldValue, let data = try? JSONEncoder().encode(p) else { return }
            Place.defaults.set(data, forKey: Self.key)
        }
    }

    private init() {
        // Stored values go over the defaults, so settings survive when new ones are added.
        var merged = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(Prefs()))) as? [String: Any] ?? [:]
        if let data = Place.defaults.data(forKey: Self.key),
           let stored = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            merged.merge(stored) { $1 }
            // A shortcut the person removed is stored as a missing key.
            for name in ["toggleKey", "addKey"] where stored[name] == nil { merged[name] = nil }
            Self.update(&merged, from: stored)
        }
        let data = try? JSONSerialization.data(withJSONObject: merged)
        p = data.flatMap { try? JSONDecoder().decode(Prefs.self, from: $0) } ?? Prefs()
    }

    /// Settings saved before version 2: pointing replaced clicking as the way to open and hide the panel.
    static func update(_ merged: inout [String: Any], from stored: [String: Any]) {
        guard (stored["version"] as? Int ?? 1) < 2 else {
            if stored["centerKey"] == nil { merged["centerKey"] = nil }
            return
        }
        if stored["openOn"] as? String == OpenOn.click.rawValue { merged["openOn"] = OpenOn.hover.rawValue }
        if stored["hideWhen"] as? String == HideWhen.clickElsewhere.rawValue { merged["hideWhen"] = HideWhen.pointerLeaves.rawValue }
        // The new shortcut must not take keys the person already uses here.
        let center = merged["centerKey"] as? NSDictionary
        if ["toggleKey", "addKey", "ideaKey"].contains(where: { stored[$0] as? NSDictionary == center }) { merged["centerKey"] = nil }
    }
}
