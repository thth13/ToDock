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
        Task { if ProcessInfo.processInfo.environment["TAI_CALENDAR"] != nil { Settings.shared.p = Prefs(); await wait(800); await calendar(app, out) } else if ProcessInfo.processInfo.environment["TAI_QUICK"] != nil { await quickAdd(app) } else if ProcessInfo.processInfo.environment["TAI_FPS"] != nil { await frames(app) } else if ProcessInfo.processInfo.environment["TAI_GLASS"] != nil { await glass(app, out) } else if ProcessInfo.processInfo.environment["TAI_WINDOWS"] != nil { Settings.shared.p = Prefs(); await wait(800); await windows(app, out) } else if ProcessInfo.processInfo.environment["TAI_LIVE"] != nil { await motion(app, out) } else { await run(app, out) }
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

    private static func type(_ text: String, _ window: NSWindow) async {
        let codes: [Character: UInt16] = ["a": 0, "b": 11, "f": 3, "i": 34, "x": 7, "t": 17, "n": 45, "g": 5, "o": 31, " ": 49, "c": 8]
        for c in text { press(codes[c]!, String(c), window) }
        await wait(300)
    }

    /// Counts how long the app keeps the screen waiting between frames.
    @MainActor private final class FrameMeter: NSObject {
        private var link: CADisplayLink?, last = 0.0
        var gaps: [Double] = []
        func start(_ view: NSView) { gaps = []; last = CACurrentMediaTime(); link = view.displayLink(target: self, selector: #selector(tick)); link?.add(to: .main, forMode: .common) }
        func stop() { link?.invalidate(); link = nil }
        @objc private func tick() { let now = CACurrentMediaTime(); gaps.append((now - last) * 1000); last = now }
    }

    /// TAI_FPS=1: how even the frames are while the panel opens and hides, with a full list.
    private static func frames(_ app: AppDelegate) async {
        let store = Store.shared, settings = Settings.shared, main = window("ToDock")!, meter = FrameMeter()
        settings.p = Prefs(); settings.p.openOn = .click; settings.p.hideWhen = .never
        let topics = (0..<3).map { store.saveTopic(Topic(name: "Topic \($0)", color: $0))! }
        for i in 0..<30 { store.addIdea("Idea \(i): a thought that takes about two lines of the panel, no more than that", topic: topics[i % 3]); if i < 12 { store.addTask("Task number \(i)") } }
        sample(); app.panel.model.tab = .ideas; await wait(1500)
        for style in PanelStyle.allCases {
            settings.p.style = style; await wait(900)
            var all: [[Double]] = [[], []]
            for _ in 0..<6 {
                for (i, open) in [true, false].enumerated() {
                    meter.start(main.contentView!)
                    if open { app.panel.show(takeKeys: false) } else { app.panel.hide() }
                    await wait(500); meter.stop(); all[i] += meter.gaps; await wait(450)
                }
            }
            for (name, gaps) in zip(["open", "hide"], all) {
                let sorted = gaps.sorted()
                print("\(style) \(name): frames \(gaps.count / 6) of 30, late \(gaps.filter { $0 > 25 }.count / 6), median \(Int(sorted[sorted.count / 2])) ms, worst \(Int(sorted.last ?? 0)) ms")
                print("   ", gaps.prefix(20).map { String(Int($0)) }.joined(separator: " "))
            }
        }
    }

    /// TAI_GLASS=1: the glass style over a dark and a light stand-in wallpaper, photographed from the screen.
    private static func glass(_ app: AppDelegate, _ out: URL) async {
        let store = Store.shared, settings = Settings.shared
        settings.p = Prefs(); settings.p.style = .glass
        let project = store.saveProject(Project(name: "App", color: 0)), topic = store.saveTopic(Topic(name: "Posts", color: 1))
        store.addTask("Buy lamps", on: .later); store.addTask("Reply to Marina"); store.addTask("Prepare the demo", project: project)
        store.addIdea("One line a day in a journal", topic: nil); store.addIdea("Why a short list beats a long one", topic: topic)
        sample(); await wait(900)
        let area = NSScreen.screens[0].visibleFrame, size = CGSize(width: min(1080, area.width), height: min(800, area.height))
        let rect = CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height).integral
        for dark in [true, false] {
            let back = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
            back.isReleasedWhenClosed = false; back.level = .floating
            back.contentView = NSHostingView(rootView: ZStack {
                LinearGradient(colors: dark ? [Color(hex: 0x10122e), Color(hex: 0x7a1f5c), Color(hex: 0x0b3b52)] : [Color(hex: 0xbfe3ff), .white, Color(hex: 0xffd9b0)], startPoint: .topLeading, endPoint: .bottomTrailing)
                VStack(spacing: 26) { ForEach(0..<12) { _ in Text("Text behind the glass, text behind the glass, text behind").font(.system(size: 30, weight: .bold)).foregroundStyle(dark ? .white : .black) } }
            })
            back.orderFrontRegardless()
            func photo(_ name: String) async {
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                let top = NSScreen.screens[0].frame.maxY - rect.maxY
                p.arguments = ["-x", "-R\(Int(rect.minX)),\(Int(top)),\(Int(rect.width)),\(Int(rect.height))", out.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png").path]
                await withCheckedContinuation { done in p.terminationHandler = { _ in done.resume() }; do { try p.run() } catch { done.resume() } }
            }
            app.center.show(takeKeys: true); await wait(900); await photo("50-glass-center"); app.center.hide(); await wait(500)
            app.board.model.tab = dark ? .tasks : .ideas; app.board.show()
            let board = window("Tasks and ideas")!
            board.level = .floating; board.setFrame(rect.insetBy(dx: 50, dy: 50), display: true); board.orderFrontRegardless()
            await wait(900); check("the center panel stays away", !window("ToDock center")!.isVisible); await photo("51-glass-board"); board.performClose(nil); await wait(300)
            back.orderOut(nil)
        }
    }

    private static func mouse(_ type: NSEvent.EventType, _ window: NSWindow, _ p: NSPoint) {
        if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: type == .mouseMoved ? 0 : 1, pressure: 1) { NSApp.postEvent(e, atStart: false) }
    }

    /// The pointer itself stays where the person has it: only the view hears of the move.
    private static func pointer(at p: NSPoint, _ window: NSWindow) {
        if let e = NSEvent.mouseEvent(with: .mouseMoved, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) { window.contentView?.mouseMoved(with: e) }
    }

    /// Presses at the first point, goes to the last in steps and lets go there, unless `hold` is set.
    private static func drag(_ window: NSWindow, _ from: NSPoint, _ to: NSPoint, hold: Bool = false) async {
        // A window without the focus only takes the first press as a wake-up, so say when someone else has it.
        if !window.isKeyWindow { print("note: the window lost the focus, this drag may not count"); NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil); await wait(300) }
        mouse(.leftMouseDown, window, from); await wait(60)
        for i in 1...10 { let part = Double(i) / 10; mouse(.leftMouseDragged, window, NSPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part)); await wait(25) }
        if !hold { mouse(.leftMouseUp, window, to); await wait(450) }
    }

    /// TAI_CALENDAR=1: only the calendar and the page of an idea in the big window.
    private static func calendar(_ app: AppDelegate, _ out: URL) async {
        let store = Store.shared, today = store.dayKey, tomorrow = Days.add(1, to: today)
        let timed = store.addTask("Prepare the demo")!, plain = store.addTask("Reply to Marina")!, later = store.addTask("Sort old photos", on: .later)!
        store.updateTask(timed) { $0.schedule(today, start: 600, length: 60) }
        func task(_ id: UUID) -> TaskItem { store.library.tasks.first { $0.id == id }! }
        app.panel.show(takeKeys: false); await wait(700); app.panel.model.openCalendar(); await wait(900)
        let board = window("Tasks and ideas")!, model = app.board.model, state = model.calendar
        check("the button opens the calendar", board.isVisible && model.showCalendar && !app.panel.model.isOpen)
        // From today on, so that tomorrow is always in sight.
        state.anchor = today; board.setContentSize(NSSize(width: 860, height: 720)); await wait(400); if !state.days.contains(tomorrow) { state.anchor = tomorrow; await wait(300) }
        func point(_ day: String, _ minutes: Int, _ dy: Double = 0) -> NSPoint {
            let width = (state.viewport.width - CalendarMath.gutter) / Double(state.days.count), column = Double(state.days.firstIndex(of: day) ?? 0)
            return NSPoint(x: state.viewport.minX + CalendarMath.gutter + width * (column + 0.6), y: board.contentView!.bounds.height - (state.top + CalendarMath.y(minutes) + dy))
        }
        func scroll() async { state.scroll(to: CalendarMath.y(480)); await wait(300) }
        await scroll()
        await drag(board, point(today, 600, 20), point(tomorrow, 720, 20))
        check("a task moves to another day and hour", task(timed).day == tomorrow && task(timed).start == 720 && task(timed).minutes == 60)
        await scroll(); await drag(board, point(tomorrow, 780, -3), point(tomorrow, 870, -3))
        check("pulling the lower end makes it longer", task(timed).start == 720 && task(timed).minutes == 150)
        await scroll(); await drag(board, point(tomorrow, 720, 3), point(tomorrow, 660, 3))
        check("pulling the upper end starts it earlier", task(timed).start == 660 && task(timed).minutes == 210)
        store.undo(); await wait(300); check("undo takes one step back", task(timed).start == 720 && task(timed).minutes == 150)
        let height = board.contentView!.bounds.height
        /// The first press on a window without the focus only wakes it up.
        func front() async { if !board.isKeyWindow { print("note: the window lost the focus"); NSApp.activate(ignoringOtherApps: true); board.makeKeyAndOrderFront(nil); await wait(300) } }
        await scroll(); await drag(board, NSPoint(x: point(today, 0).x, y: height - state.viewport.minY + 18), point(today, 540, 10))
        check("a task without a time gets one", task(plain).day == today && task(plain).start == 540)
        // The list at the side: Today, Tomorrow and Later with one task each
        func chip(_ line: Int) -> NSPoint { NSPoint(x: 120, y: height - (state.tray.minY + Double(line) * 57 + 41)) }
        shot(board, "59-tray", out)
        await scroll(); await drag(board, chip(2), point(tomorrow, 540, 10))
        check("a task from Later gets a day and a time", task(later).day == tomorrow && task(later).start == 540 && !task(later).later)
        let before = store.library
        await scroll(); await drag(board, chip(0), NSPoint(x: 120, y: 200)); check("moving inside the list changes nothing", store.library == before)
        await scroll(); await drag(board, point(today, 540, 20), chip(1))
        check("and back to Later", task(plain).later && task(plain).start == nil)
        await scroll(); await drag(board, point(tomorrow, 540, 20), NSPoint(x: 120, y: 200), hold: true); shot(board, "58-to-later", out); mouse(.leftMouseUp, board, NSPoint(x: 120, y: 200)); await wait(400)
        store.undo(); await wait(200)
        await scroll(); await drag(board, point(tomorrow, 540, 20), point(today, 660, 20), hold: true); shot(board, "60-dragging", out)
        press(53, "\u{1b}", board); await wait(200); mouse(.leftMouseUp, board, point(today, 660, 20)); await wait(400)
        check("Escape gives a drag up", task(later).day == tomorrow && task(later).start == 540 && state.drag == nil)
        await scroll(); await drag(board, point(tomorrow, 540, 20), point(tomorrow, 660, 20)); check("the next drag works again", task(later).start == 660)
        shot(board, "61-calendar", out)
        // A new task in free time
        func popover() -> NSWindow? { let w = NSApp.windows.first { $0.isVisible && String(describing: Swift.type(of: $0)).contains("Popover") }; w?.makeKey(); return w }
        await scroll(); let free = point(today, 610)
        pointer(at: free, board); await wait(300); shot(board, "57-plus", out)
        await front(); click(board, free); await wait(700); check("a click on free time asks for a name", state.draft == .init(day: today, start: 600, length: 60))
        if let pop = popover() { await live(board, "56-draft", out); await type("tag", pop); press(36, "\r", pop); await wait(600) }
        check("and makes the task there", store.library.tasks.first.map { $0.title == "tag" && $0.day == today && $0.start == 600 && $0.minutes == 60 } == true && state.draft == nil)
        await front(); click(board, point(today, 740)); await wait(700)
        if let pop = popover() { await type("no", pop); press(53, "\u{1b}", pop); await wait(600) }
        check("Escape makes none", state.draft == nil && !store.library.tasks.contains { $0.title == "no" } && board.isVisible)
        let count = store.library.tasks.count
        await front(); click(board, point(today, 620)); await wait(400); check("a click on a task makes none", state.draft == nil && store.library.tasks.count == count)

        // Ideas as pages
        let topic = store.saveTopic(Topic(name: "Posts", color: 1))
        store.addIdea("A done sound like the click of a good pen", topic: nil)
        let idea = store.addIdea("Why a short list beats a long one.\n\nStart with the morning when everything felt urgent.", topic: topic)!
        store.addIdea("Take a train to the sea in spring", topic: nil)
        func text() -> String { store.library.ideas.first { $0.id == idea }!.text }
        model.tab = .ideas; await wait(600)
        check("a list replaces the calendar", !model.showCalendar)
        let frame = model.note.frames[idea]!
        await front(); click(board, NSPoint(x: 220 + frame.midX, y: height - frame.minY - 30))
        // A single click opens at once; the movement takes about 420 ms after that.
        for t in [90, 80, 100, 500] { await wait(t); await live(board, "62-idea-\(t)", out) }
        check("a click opens the idea", model.note.id == idea && model.note.expanded)
        await type(" big", board); await wait(900); check("typing is saved by itself", text().hasSuffix("urgent. big"))
        press(36, "\r", board); await type("fan", board); await wait(200)
        press(53, "\u{1b}", board); await wait(150); await live(board, "63-idea-closing", out); await wait(800); shot(board, "64-ideas", out)
        if model.note.id != nil || !text().hasSuffix("fan") { print("note: page \(model.note.id != nil), open \(model.note.expanded), text", text().suffix(16).debugDescription, "key window \(NSApp.keyWindow?.title ?? "none")") }
        check("Escape saves and folds it back", model.note.id == nil && text().hasSuffix("urgent. big\nfan") && board.isVisible)
        store.undo(); check("one undo brings the old text back", text().hasSuffix("urgent."))
        model.note.open(store.library.ideas[0]); await wait(700); model.tab = .tasks; await wait(300); check("another list closes the page", model.note.id == nil)
        board.performClose(nil); await wait(300)
    }

    /// TAI_WINDOWS=1: only the center panel and the big window.
    private static func windows(_ app: AppDelegate, _ out: URL) async {
        let store = Store.shared
        // The middle of the screen, a new line, and the big window
        app.center.toggle(); await wait(600)
        let center = window("ToDock center")!, middle = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }?.visibleFrame ?? .zero
        check("the center panel is in the middle and takes typing", center.isVisible && abs(center.frame.midX - middle.midX) < 2 && abs(center.frame.midY - middle.midY) < 2 && app.center.model.adding)
        let tab = store.saveProject(Project(name: "Tab", color: 2))!, tag = store.saveProject(Project(name: "Tax", color: 3))!
        await type("fix ta", center); check("the panel offers projects", app.center.model.suggestions.map(\.name).suffix(2) == ["Tab", "Tax"])
        press(126, "\u{F700}", center); await wait(150); press(36, "\r", center); await wait(300)
        check("Up and Return pick, nothing is saved yet", app.center.model.draft == "fix " && app.center.model.draftProject == tag && tab != tag)
        press(36, "\r", center); await wait(400); check("the next Return saves the task", store.today.first?.title == "fix" && store.today.first?.project == tag)
        press(19, "2", center, .command); await wait(300); check("⌘2 shows ideas", app.center.model.tab == .ideas)
        await type("ab", center); press(36, "\r", center, .shift); await wait(200); await type("c", center); shot(center, "40-center", out)
        check("Shift and Return make a new line", app.center.model.draft == "ab\nc")
        press(36, "\r", center); await wait(400); check("Return adds the idea whole", store.library.ideas.first?.text == "ab\nc" && app.center.model.draft.isEmpty)
        press(53, "\u{1b}", center); await wait(500); check("Escape hides the center panel", !app.center.model.isOpen && !center.isVisible)
        app.board.model.tab = .ideas; app.board.show(); await wait(900)
        let board = window("Tasks and ideas")!
        shot(board, "41-board", out); check("the big window opens", board.isVisible && NSApp.activationPolicy() == .regular)
        press(45, "n", board, .command); await wait(300); await type("big", board); press(36, "\r", board); await wait(400)
        check("⌘N and Return add in the big window", store.library.ideas.first?.text == "big")
        press(3, "f", board, .command); await wait(300); await type("tan", board); check("⌘F searches", app.board.model.search == "tan")
        press(53, "\u{1b}", board); await wait(300); check("Escape clears the search, the window stays", app.board.model.search.isEmpty && board.isVisible)
        board.performClose(nil); await wait(400); check("closing it takes the Dock icon away", !board.isVisible && NSApp.activationPolicy() == .accessory)

        // The pill at the top: the menu bar must neither lie under it nor take its pointer
        let settings = Settings.shared, model = app.panel.model, main = window("ToDock")!, plate = window("ToDock plate")!
        settings.p.style = .island; settings.p.openOn = .hover; settings.p.hideWhen = .never; app.panel.hide(); await wait(1200)
        let screen = NSScreen.screens[0], plain = model.layout.notch.height == 0
        let spot = NSPoint(x: plate.frame.midX, y: plate.frame.maxY - Metrics.gap - 5)
        check("the pill is below the menu bar", !plain || plate.frame.maxY <= screen.visibleFrame.maxY)
        check("the pointer over the pill reaches it", !plain || NSWindow.windowNumber(at: spot, belowWindowWithWindowNumber: 0) == plate.windowNumber)
        let inside = NSPoint(x: main.frame.midX, y: main.frame.midY), hit = NSWindow.windowNumber(at: inside, belowWindowWithWindowNumber: 0)
        check("the hidden panel lets clicks through", hit != main.windowNumber && hit != plate.windowNumber)
        shot(main, "42-pill", out)
        app.panel.pointerEntered(); await wait(1000); check("pointing at the pill opens the panel", model.isOpen); shot(main, "43-top-open", out)
        check("the open panel takes clicks", NSWindow.windowNumber(at: inside, belowWindowWithWindowNumber: 0) == main.windowNumber)
        check("the open top panel leaves the menu bar free", !plain || main.frame.maxY <= screen.visibleFrame.maxY)
        app.panel.hide(); await wait(1200)
        settings.p.openOn = .click; await wait(200)
        click(plate, NSPoint(x: plate.frame.width / 2, y: plate.frame.height - Metrics.gap - 5)); await wait(1000)
        check("a click on the pill opens the panel", model.isOpen); app.panel.hide()
        for style in [PanelStyle.edge, .glass] {
            settings.p.style = style; app.openSettings(.look); await wait(1200)
            if let w = window("Settings") { shot(w, "44-settings-\(style)", out) } else { check("settings open", false) }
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
        press(46, "m", main); await wait(200); press(53, "\u{1b}", main); await wait(300)
        check("Escape leaves the field and keeps the text", !model.adding && model.isOpen && model.draft == "m")
        model.draft = ""; await wait(200)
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
        let plate = window("ToDock plate")!
        check("only the plate takes the pointer while the panel is away", plate.frame.width < 60 && plate.frame.maxX == openFrame.maxX && main.ignoresMouseEvents && !plate.ignoresMouseEvents)
        check("keyboard is given back", !main.isKeyWindow)
        click(plate, NSPoint(x: plate.frame.width - 8, y: plate.frame.height / 2)); await wait(900)
        check("a click on the plate opens the panel", model.isOpen && main.frame == openFrame)
        press(53, "\u{1b}", main); await wait(800); check("Escape hides the panel", !model.isOpen)

        // Pointing at the plate, as if the pointer came and went
        settings.p.openOn = .hover; settings.p.hideWhen = .pointerLeaves
        await wait(200); app.panel.pointerEntered(); app.panel.pointerLeft(); await wait(400); check("passing over the plate opens nothing", !model.isOpen)
        app.panel.pointerEntered(); await wait(500); check("pointing opens the panel and leaves the keyboard alone", model.isOpen && !main.isKeyWindow && !model.adding)
        model.adding = true; model.draft = "unsaved"; app.panel.pointerLeft(); await wait(1200); check("typed text keeps it open", model.isOpen)
        model.draft = ""; model.adding = false; await wait(600); check("then it hides by itself", !model.isOpen)
        app.panel.pointerEntered(); await wait(300); check("pointing at the plate again opens it at once", model.isOpen); app.panel.hide(); await wait(400)
        settings.p.openOn = .click; settings.p.hideWhen = .never; await wait(700)

        // Other looks
        settings.p.edgeSide = .left; await wait(200); app.panel.show(takeKeys: false); await wait(700); shot(main, "12-left", out)
        check("left side touches the edge", main.frame.minX == NSScreen.screens[0].visibleFrame.minX)
        settings.p.style = .island; settings.p.landscape = .night; await wait(1500); shot(main, "13-island", out)
        let notched = model.layout.notch.height > 0
        check("the top panel leaves the menu bar free, or grows out of the camera housing", main.frame.maxY == (notched ? NSScreen.screens[0].frame : NSScreen.screens[0].visibleFrame).maxY && (!notched || main.level.rawValue > 24))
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

        await windows(app, out)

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
