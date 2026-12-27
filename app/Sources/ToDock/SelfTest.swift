#if DEBUG
import SwiftUI

/// Debug builds only: TAI_TEST=<folder> walks through the app and saves pictures of its own windows.
/// Needs TAI_DATA too, so it can never touch real lists.
@MainActor
enum SelfTest {
    private static var failed = 0
    private static func check(_ name: String, _ ok: Bool) {
        if !ok { failed += 1 }
        print(ok ? "ok   " : "FAIL ", name)
    }
    private static func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    static func runIfAsked(_ app: AppDelegate) {
        guard let path = ProcessInfo.processInfo.environment["TAI_TEST"], Place.isTest else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        let out = URL(fileURLWithPath: path)
        Task { if ProcessInfo.processInfo.environment["TAI_QUICK"] != nil { await quickAdd(app) } else if ProcessInfo.processInfo.environment["TAI_LIVE"] != nil { await motion(app, out) } else { await run(app, out) }
             print("failed: \(failed)"); NSApp.terminate(nil) }
    }

    private static func window(_ title: String) -> NSWindow? { NSApp.windows.first { $0.title == title && $0.contentView != nil } }

    /// Draws the window over a stand-in wallpaper.
    private static func shot(_ window: NSWindow?, _ name: String, _ out: URL) {
        guard let window, let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return check("picture \(name)", false) }
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: view.bounds.size)
        image.lockFocus()
        NSGradient(colors: [NSColor(red: 0.25, green: 0.1, blue: 0.5, alpha: 1), NSColor(red: 0.8, green: 0.15, blue: 0.4, alpha: 1)])!.draw(in: view.bounds, angle: -60)
        rep.draw(in: view.bounds)
        image.unlockFocus()
        if let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: out.appendingPathComponent(name + ".png"))
        }
    }

    /// What the screen really shows for this window, animations and glass included.
    private static func live(_ window: NSWindow, _ name: String, _ out: URL) async {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-l\(window.windowNumber)", out.appendingPathComponent(name + ".png").path]
        await withCheckedContinuation { done in
            p.terminationHandler = { _ in done.resume() }
            do { try p.run() } catch { done.resume() }
        }
    }

    /// TAI_QUICK=1: quick add eight times, next to the real clicks and keys that happened meanwhile.
    private static func quickAdd(_ app: AppDelegate) async {
        func input() -> UInt32 {
            [CGEventType.leftMouseDown, .rightMouseDown, .keyDown].map { CGEventSource.counterForEventType(.hidSystemState, eventType: $0) }.reduce(0, +)
        }
        let quick = window("Quick add")!
        await wait(1000)
        for i in 1...8 {
            let before = input(), count = Store.shared.ideas(in: nil).count
            app.quick.toggle(); await wait(500)
            press(17, "t", quick); press(0, "a", quick); await wait(250)
            press(48, "\t", quick); await wait(400); press(36, "\r", quick); await wait(600)
            let ok = Store.shared.ideas(in: nil).count == count + 1 && Store.shared.ideas(in: nil).first?.text == "ta" && !app.quick.model.shown
            print("quick add \(i):", ok ? "saved" : "NOT saved, text '\(app.quick.model.text)', shown \(app.quick.model.shown)", "real input:", input() - before)
            if app.quick.model.shown { app.quick.close(); await wait(400) }
        }
    }

    /// A made-up track with a drawn cover, so tests never touch the real players.
    private static func sample() {
        let art = NSImage(size: NSSize(width: 120, height: 120), flipped: false) { r in
            NSGradient(colors: [.systemTeal, .systemIndigo, .systemOrange])!.draw(in: r, angle: 60)
            NSColor.white.withAlphaComponent(0.85).setFill(); NSBezierPath(ovalIn: r.insetBy(dx: 36, dy: 36)).fill()
            return true
        }
        Player.shared.showSample(.init(id: "1", title: "Slow Morning Light", artist: "Test Artist", length: 240, position: 96, playing: true), art: art)
    }

    /// TAI_LIVE=1: only the folding and unfolding, frame by frame.
    private static func motion(_ app: AppDelegate, _ out: URL) async {
        let settings = Settings.shared, window = window("ToDock")!
        settings.p = Prefs(); settings.p.hideWhen = .never
        await wait(1200)
        sample()
        window.level = .statusBar
        settings.p.showPlayer = true
        for style in PanelStyle.allCases {
            settings.p.style = style; await wait(300)
            app.panel.show(takeKeys: false); await wait(1100)
            await live(window, "\(style)-open", out)
            for t in [10, 90, 170] {
                app.panel.hide(); await wait(t); await live(window, "\(style)-hide-\(t)", out); await wait(900)
                if t == 170 { await live(window, "\(style)-plate", out) }
                app.panel.show(takeKeys: false); await wait(t); await live(window, "\(style)-show-\(t)", out); await wait(900)
            }
            app.panel.hide(); await wait(800)
        }
    }

    private static func press(_ code: UInt16, _ chars: String, _ window: NSWindow, _ flags: NSEvent.ModifierFlags = []) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: window.windowNumber, context: nil, characters: chars,
                                        charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) { NSApp.postEvent(e, atStart: false) }
        }
    }
    private static func click(_ window: NSWindow, _ point: NSPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) }
        }
    }

    private static func run(_ app: AppDelegate, _ out: URL) async {
        let store = Store.shared, settings = Settings.shared, model = app.panel.model
        settings.p = Prefs()
        settings.p.hideWhen = .never
        await wait(900)
        let main = window("ToDock")!
        app.panel.hide(); await wait(800)
        app.panel.show(takeKeys: true); await wait(700)
        shot(main, "01-empty", out)
        sample()

        // Lists
        for t in ["Prepare Thursday’s demo", "Review the payment form", "Reply to Marina about the contract", "Onboarding screen"] { store.addTask(t) }
        store.addTask("Update portfolio", on: .later); store.addTask("Sort App Store reviews", on: .later)
        check("blank task is refused", store.addTask("   ") == nil)
        check("colours rotate", Set(store.library.tasks.map(\.color)).count == 6)
        let first = store.today[0], last = store.today[3]
        store.moveTask(first.id, before: last.id)
        check("drag down lands after", store.today.last?.id == first.id)
        store.moveTask(first.id, before: store.today[0].id)
        check("drag up lands before", store.today.first?.id == first.id)
        store.moveTask(first.id, before: store.later[0].id)
        check("drag to Later changes section", store.later.contains { $0.id == first.id })
        store.undo(); check("undo", store.today.first?.id == first.id)

        let app1 = store.saveTopic(Topic(name: "App", color: 0))!, content = store.saveTopic(Topic(name: "Content", color: 1))!
        store.saveTopic(Topic(name: "Home", color: 2)); let travel = store.saveTopic(Topic(name: "Travel", color: 3))!
        check("blank topic is refused", store.saveTopic(Topic(name: " ", color: 0)) == nil)
        store.addIdea("A done sound like the click of a good pen", topic: app1)
        store.addIdea("One-task mode: hide everything but the current one", topic: app1)
        store.addIdea("A post on why a short list beats a long one", topic: content)
        store.addIdea("Take a train to the sea in spring, no plan", topic: travel)
        store.addIdea("What if mornings started with one line in a journal?", topic: nil)
        await wait(800)
        shot(main, "02-edge-tasks", out)

        // Typing in the panel, with the real key path
        press(45, "n", main, .command); await wait(400)
        check("⌘N opens the field", model.adding)
        for (c, k) in [("m", UInt16(46)), ("i", 34), ("l", 37), ("k", 40)] { press(k, c, main) }
        await wait(300); shot(main, "03-edge-typing", out)
        press(36, "\r", main); await wait(400)
        check("Return adds the typed task", store.today.first?.title == "milk")
        press(53, "\u{1b}", main); await wait(300)
        check("Escape closes the field", !model.adding && model.isOpen)
        press(6, "z", main, .command); await wait(400)
        check("⌘Z takes the task back", store.today.first?.title == "Onboarding screen")

        // Completing
        model.complete(store.today[0]); await wait(230); shot(main, "04-edge-completing", out); await wait(700)
        check("completed task moves to Done", store.done.count == 1 && store.today.count == 3)
        model.showLimits = true; model.showDone = true; await wait(500); shot(main, "05-edge-limits", out)
        model.showLimits = false; model.tab = .ideas; await wait(400); shot(main, "06-edge-ideas", out)
        model.topic = app1; await wait(400); shot(main, "07-edge-topic", out)
        model.topicEditor = Topic(name: "", color: 4); await wait(500); shot(main, "08-edge-new-topic", out)
        press(53, "\u{1b}", main); await wait(300); check("Escape closes the topic form", model.topicEditor == nil)
        TopicEditor.delete(store.topic(app1)!, model); await wait(400)
        check("deleting a topic keeps its ideas", store.ideas(in: nil).count == 3)
        shot(main, "09-edge-toast", out)
        model.undo(); check("topic comes back", store.ideas(in: app1).count == 2)
        store.makeTask(from: store.ideas(in: nil)[0].id); check("idea becomes a task", store.today[0].title.hasPrefix("What if")); store.undo()
        model.tab = .tasks; model.topic = nil; model.showDone = false; await wait(300)

        // Folding away
        let openFrame = main.frame
        app.panel.hide(); await wait(130); shot(main, "10-edge-folding", out); await wait(700)
        shot(main, "11-edge-plate", out)
        check("window shrinks to the plate", main.frame.width < 60 && main.frame.maxX == openFrame.maxX)
        check("keyboard is given back", !main.isKeyWindow)
        click(main, NSPoint(x: main.frame.width - 8, y: main.frame.height / 2)); await wait(900)
        check("a click on the plate opens the panel", model.isOpen && main.frame == openFrame)
        press(53, "\u{1b}", main); await wait(800); check("Escape hides the panel", !model.isOpen)

        // Other looks
        settings.p.edgeSide = .left; await wait(200); app.panel.show(takeKeys: false); await wait(700); shot(main, "12-left", out)
        check("left side touches the edge", main.frame.minX == NSScreen.screens[0].visibleFrame.minX)
        settings.p.style = .island; settings.p.landscape = .night; await wait(1500); shot(main, "13-island", out)
        check("island hangs from the top", main.frame.maxY == NSScreen.screens[0].visibleFrame.maxY)
        model.showLimits = true; await wait(400); shot(main, "14-island-limits", out); model.showLimits = false
        model.tab = .ideas; await wait(400); shot(main, "15-island-ideas", out); model.tab = .tasks
        app.panel.hide(); await wait(130); shot(main, "16-island-folding", out); await wait(700); shot(main, "17-island-plate", out)
        settings.p.style = .glass; settings.p.landscape = .day; await wait(300); shot(main, "18-glass-plate", out)
        app.panel.show(takeKeys: false); await wait(150); shot(main, "19-glass-opening", out); await wait(1500); shot(main, "20-glass", out)
        settings.p.style = .edge; settings.p.edgeSide = .right; settings.p.textScale = 1.15; settings.p.compactRows = true; settings.p.showCard = false; settings.p.position = .top
        await wait(900); shot(main, "21-large-text-no-card", out)
        app.panel.hide(); settings.p = Prefs(); settings.p.hideWhen = .never; await wait(800)

        // Quick add
        app.quick.toggle(); await wait(500)
        let quick = window("Quick add")!
        press(17, "t", quick); press(0, "a", quick); await wait(250); shot(quick, "22-quick-task", out)
        press(48, "\t", quick); await wait(500); check("Tab switches to idea", app.quick.model.idea)
        shot(quick, "23-quick-idea", out)
        press(36, "\r", quick); await wait(600)
        check("Return saves the idea", store.ideas(in: nil).first?.text == "ta" && !app.quick.model.shown)
        app.quick.toggle(); await wait(300); press(53, "\u{1b}", quick); await wait(500); check("Escape closes quick add", !quick.isVisible)

        // Quick add: projects and days, with real keys
        func type(_ text: String, _ window: NSWindow) async {
            let codes: [Character: UInt16] = ["a": 0, "b": 11, "f": 3, "i": 34, "x": 7, "t": 17, "n": 45, "g": 5, "o": 31, " ": 49, "c": 8]
            for c in text { press(codes[c]!, String(c), window) }
            await wait(300)
        }
        let quickModel = app.quick.model
        let tango = store.saveProject(Project(name: "Tango", color: 0))!, taxi = store.saveProject(Project(name: "Taxi", color: 1))!
        app.quick.toggle(); await wait(500)
        await type("fix ta", quick)
        check("typing suggests projects", quickModel.suggestions.map(\.name) == ["Tango", "Taxi"]); shot(quick, "24-quick-suggestions", out)
        press(125, "\u{F701}", quick); await wait(150); press(36, "\r", quick); await wait(300)
        check("Down and Return pick, nothing is saved yet", quickModel.project == taxi && quickModel.text == "fix " && quickModel.shown)
        await type("bat", quick); check("typing goes on at the end", quickModel.text == "fix bat"); shot(quick, "25-quick-chosen", out)
        press(36, "\r", quick); await wait(600)
        check("the next Return saves", store.today.first?.title == "fix bat" && store.today.first?.project == taxi && !quickModel.shown)

        app.quick.toggle(); await wait(500)
        await type("ta", quick); press(36, "\r", quick); await wait(300)
        check("only a project name", quickModel.project == tango && quickModel.text.isEmpty && quickModel.shown)
        press(51, "\u{7f}", quick); await wait(200); check("Delete takes the project off", quickModel.project == nil)
        await type("fix ta", quick); press(53, "\u{1b}", quick); await wait(200)
        check("Escape drops the suggestion first", quickModel.shown && quickModel.suggestions.isEmpty)
        app.quick.close(); await wait(500); app.quick.toggle(); await wait(500)
        check("text waits after a click elsewhere", quickModel.text == "fix ta" && quickModel.shown)
        await type("x", quick); check("and typing adds to it", quickModel.text == "fix tax")
        quickModel.picking = true; await wait(500); shot(quick, "26-quick-calendar", out)
        press(124, "\u{F703}", quick); await wait(150); press(36, "\r", quick); await wait(500)
        check("arrows and Return pick a day", quickModel.when == .day(Days.add(1, to: store.dayKey)) && !quickModel.picking && quickModel.shown)
        await type("i", quick); check("the field has the keyboard again", quickModel.text == "fix taxi")
        press(36, "\r", quick); await wait(600)
        check("Return after Escape saves the text as it is", store.tasks(on: .day(Days.add(1, to: store.dayKey))).first?.title == "fix taxi" && store.library.tasks.first?.project == nil)
        app.quick.toggle(); await wait(400); await type("bat", quick); press(53, "\u{1b}", quick); await wait(500); app.quick.toggle(); await wait(500)
        check("Escape forgets the text", quickModel.text.isEmpty); press(53, "\u{1b}", quick); await wait(500)

        // The panel with projects and days
        app.panel.show(takeKeys: true); await wait(900); shot(main, "27-projects", out)
        model.project = tango; press(45, "n", main, .command); await wait(500)
        await type("bat", main); model.dayFor = .draft; await wait(500); shot(main, "28-calendar", out)
        press(124, "\u{F703}", main); await wait(150); press(36, "\r", main); await wait(500)
        await type("x", main); press(36, "\r", main); await wait(400)
        check("a day and the shown project for a typed task", store.tasks(on: .day(Days.add(1, to: store.dayKey))).first.map { $0.title == "batx" && $0.project == tango } == true)
        press(53, "\u{1b}", main); await wait(300); model.project = nil; app.panel.hide(); await wait(800)

        // Settings
        for page in SettingsPage.allCases { app.openSettings(page); await wait(700); shot(app.settingsWindow, "3-\(page.rawValue)", out) }
        app.settingsWindow?.close(); await wait(200)
        check("Dock icon goes away", NSApp.activationPolicy() == .accessory)

        // File
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let saved = (try? Data(contentsOf: Place.folder.appendingPathComponent("library.json"))).flatMap { try? decoder.decode(Library.self, from: $0) }
        if ProcessInfo.processInfo.environment["TAI_HOME"] != nil {
            let file = Place.home.appendingPathComponent(".claude/settings.json")
            func json() -> [String: Any] { ((try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:] }
            check("Claude Code starts disconnected", ClaudeStatus.connection() == .off)
            try? ClaudeStatus.connect()
            check("connect keeps other settings", ClaudeStatus.connection() == .on && json()["model"] as? String == "opus")
            try? ClaudeStatus.disconnect()
            check("disconnect removes only the status line", ClaudeStatus.connection() == .off && json().count == 1)
            try? Data(#"{"statusLine":{"type":"command","command":"mine.sh"}}"#.utf8).write(to: file)
            try? ClaudeStatus.connect()
            check("someone else's status line is left alone", (json()["statusLine"] as? [String: Any])?["command"] as? String == "mine.sh")
            try? Data("{oops".utf8).write(to: file)
            try? ClaudeStatus.connect()
            check("broken settings are not overwritten", (try? String(contentsOf: file, encoding: .utf8)) == "{oops")
        }
        let line = NowPlaying.parse(Data(#"{"title":"A","artist":"B","length":90,"position":30,"rate":1,"at":1000,"app":"x","artID":"1"}"#.utf8))
        check("now playing: track", line?.track?.title == "A" && line?.track?.playing == true && line?.track?.position(at: Date(timeIntervalSince1970: 1010)) == 40)
        check("now playing: nothing", NowPlaying.parse(Data("{}".utf8)).map { $0.track == nil } == true)
        check("file matches memory", saved?.tasks.map(\.id) == store.library.tasks.map(\.id) && saved?.ideas.count == store.library.ideas.count)
        check("shortcut names", Prefs().toggleKey?.label == "⌥T" && Prefs().addKey?.label == "⌥N")
        check("shortcuts registered", HotKeys.shared.refused.isEmpty)
        check("ChatGPT limits found", Limits.shared.chatgpt?.fiveHour != nil && Limits.shared.chatgpt?.week != nil)
    }
}
#endif
