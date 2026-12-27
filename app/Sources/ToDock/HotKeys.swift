import AppKit
import Carbon.HIToolbox

/// System-wide shortcuts. Carbon hot keys need no accessibility permission.
@MainActor
final class HotKeys: ObservableObject {
    static let shared = HotKeys()
    /// Shortcuts macOS refused because something else owns them.
    @Published private(set) var refused: Set<Int> = []

    private var refs: [EventHotKeyRef] = []
    private var actions: [Int: () -> Void] = [:]
    private var installed = false

    func set(_ list: [(Shortcut?, () -> Void)]) {
        install()
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        actions = [:]
        var bad: Set<Int> = []
        for (index, (shortcut, action)) in list.enumerated() {
            guard let shortcut else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x5441_4944, id: UInt32(index))
            let status = RegisterEventHotKey(UInt32(shortcut.key), UInt32(shortcut.modifiers), id,
                                             GetEventDispatcherTarget(), 0, &ref)
            if status == noErr, let ref { refs.append(ref); actions[index] = action } else { bad.insert(index) }
        }
        refused = bad
    }

    fileprivate func fire(_ id: Int) { actions[id]?() }

    private func install() {
        guard !installed else { return }
        installed = true
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let number = Int(id.id)
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKeys.shared.fire(number) } }
            return noErr
        }, 1, &type, nil, nil)
    }
}

extension Shortcut {
    init(event: NSEvent) {
        var flags = 0
        if event.modifierFlags.contains(.command) { flags |= cmdKey }
        if event.modifierFlags.contains(.option) { flags |= optionKey }
        if event.modifierFlags.contains(.control) { flags |= controlKey }
        if event.modifierFlags.contains(.shift) { flags |= shiftKey }
        self.init(key: Int(event.keyCode), modifiers: flags)
    }

    var label: String {
        var text = ""
        if modifiers & controlKey != 0 { text += "⌃" }
        if modifiers & optionKey != 0 { text += "⌥" }
        if modifiers & shiftKey != 0 { text += "⇧" }
        if modifiers & cmdKey != 0 { text += "⌘" }
        return text + keyName
    }

    private var keyName: String {
        let named = [kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_Escape: "⎋",
                     kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
                     kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
                     kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
        if let name = named[key] { return name }
        // Latin letters even when a Cyrillic layout is active.
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        data.withUnsafeBytes { bytes in
            _ = UCKeyTranslate(bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(key),
                               UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                               OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &chars)
        }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }
}
