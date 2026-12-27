import SwiftUI
import Combine

@main
enum Main {
    @MainActor static func main() {
        if CommandLine.arguments.contains(ClaudeStatus.flag) { ClaudeStatus.runAsStatusLine(); return }
        let app = NSApplication.shared
        #if DEBUG
        if LogicTest.runIfAsked() { return }
        #endif
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private(set) var panel: PanelController!
    private(set) var quick: QuickAdd!
    private(set) var settingsWindow: NSWindow?
    private let settingsState = SettingsState()
    private var status: NSStatusItem!
    private var bag: Set<AnyCancellable> = []
    private var timer: Timer?
    /// Opened straight from the downloaded disk image, or from a place macOS keeps read-only: it could not update itself there.
    private let onDisk = Bundle.main.bundlePath.hasPrefix("/Volumes/") || Bundle.main.bundlePath.contains("/AppTranslocation/")

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()
        if onDisk { askToMove(); return }
        panel = PanelController()
        quick = QuickAdd()
        quick.model.added = { [weak self] in self?.panel.nudge() }
        panel.model.openSettings = { [weak self] page in self?.openSettings(page) }

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = Self.menuBarIcon()
        status.button?.imagePosition = .imageLeading
        status.button?.target = self
        status.button?.action = #selector(statusClicked)
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        Settings.shared.$p.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateStatus() }.store(in: &bag)
        Store.shared.$library.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateStatus() }.store(in: &bag)
        Settings.shared.$p.map { [$0.toggleKey, $0.addKey, $0.ideaKey] }.removeDuplicates().receive(on: RunLoop.main)
            .sink { [weak self] keys in
                HotKeys.shared.set([(keys[0], { self?.panel.toggle() }), (keys[1], { self?.quick.toggle() }), (keys[2], { self?.quick.toggle(idea: true) })])
            }.store(in: &bag)

        if !Place.isTest { ClaudeStatus.repairPath() }
        Limits.shared.refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if self?.panel.model.isOpen == true || self?.settingsWindow?.isVisible == true { Limits.shared.refresh() } }
        }
        Player.shared.start()
        Updater.shared.quiet = { [weak self] in
            guard let self else { return false }
            return !panel.model.isOpen && !quick.model.shown && settingsWindow?.isVisible != true
        }
        Updater.shared.start()
        // The first look is the open panel; after that it waits as a plate.
        if !Place.defaults.bool(forKey: "launched") {
            Place.defaults.set(true, forKey: "launched")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.panel.show(takeKeys: false) }
        }
        #if DEBUG
        SelfTest.runIfAsked(self)
        #endif
    }

    /// Opening the app again shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !onDisk { panel.show(takeKeys: true) }
        return false
    }

    private func askToMove() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Drag ToDock to Applications first"
        alert.informativeText = "Then open it from the Applications folder."
        alert.runModal()
        NSApp.terminate(nil)
    }

    // MARK: Menu bar

    private static func menuBarIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            for (y, w) in [(12.0, 14.0), (7.5, 14.0), (3.0, 9.0)] {
                NSBezierPath(roundedRect: NSRect(x: 2, y: y, width: w, height: 3), xRadius: 1.5, yRadius: 1.5).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private func updateStatus() {
        let n = Store.shared.today.count
        status.button?.title = Settings.shared.p.menuBarCount && n > 0 ? " \(n)" : ""
        status.button?.setAccessibilityLabel("ToDock, \(n) for today")
    }

    @objc private func statusClicked() {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            let menu = NSMenu()
            menu.addItem(item(panel.model.isOpen ? "Hide panel" : "Show panel", #selector(togglePanel)))
            menu.addItem(item("Quick add", #selector(quickAdd)))
            menu.addItem(.separator())
            if let version = Updater.shared.pending { menu.addItem(item("Restart to update to \(version)", #selector(restartToUpdate))) }
            menu.addItem(item("Settings…", #selector(settingsMenu)))
            menu.addItem(item("About ToDock", #selector(about)))
            menu.addItem(item("Quit ToDock", #selector(quit)))
            status.menu = menu
            status.button?.performClick(nil)
            status.menu = nil
        } else { panel.toggle() }
    }

    private func item(_ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }
    @objc private func togglePanel() { panel.toggle() }
    @objc private func quickAdd() { quick.toggle() }
    @objc private func settingsMenu() { if !onDisk { openSettings(nil) } }
    @objc private func about() { if !onDisk { openSettings(.about) } }
    @objc private func restartToUpdate() { Updater.shared.install() }
    @objc private func quit() { NSApp.terminate(nil) }

    /// Never seen for a menu bar app, but it is what makes ⌘C, ⌘V and ⌘Z work in fields.
    private func makeMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let holder = NSMenuItem(), menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            holder.submenu = menu
            main.addItem(holder)
        }
        func std(_ title: String, _ action: String, _ key: String) -> NSMenuItem { NSMenuItem(title: title, action: Selector((action)), keyEquivalent: key) }
        add("ToDock", [item("About ToDock", #selector(about)), .separator(), item("Settings…", #selector(settingsMenu), ","), .separator(), item("Quit ToDock", #selector(quit), "q")])
        add("Edit", [std("Undo", "undo:", "z"), std("Redo", "redo:", "Z"), .separator(), std("Cut", "cut:", "x"), std("Copy", "copy:", "c"),
                     std("Paste", "paste:", "v"), std("Select All", "selectAll:", "a")])
        add("Window", [std("Close", "performClose:", "w"), std("Minimize", "performMiniaturize:", "m")])
        return main
    }

    // MARK: Settings

    func openSettings(_ page: SettingsPage?) {
        if let page { settingsState.page = page }
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView()
                .environmentObject(settingsState).environmentObject(Settings.shared)
                .environmentObject(Store.shared).environmentObject(Limits.shared))
            let window = NSWindow(contentViewController: host)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.setContentSize(NSSize(width: 760, height: 620))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        // A Dock icon while the window is open, so it can be found again.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === settingsWindow { NSApp.setActivationPolicy(.accessory) }
    }
}
