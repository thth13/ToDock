#if DEBUG
import SwiftUI

/// Debug builds only: TAI_LOGIC=1 checks lists, days, projects and quick add without showing any window, then quits.
/// Needs TAI_DATA. With TAI_SHOTS=<folder> it also draws the views to pictures; set TAI_HOME too, so no real limits are read.
@MainActor
enum LogicTest {
    private static var failed = 0
    private static func check(_ name: String, _ ok: Bool) {
        if !ok { failed += 1 }
        print(ok ? "ok   " : "FAIL ", name)
    }

    static func runIfAsked() -> Bool {
        let env = ProcessInfo.processInfo.environment
        guard env["TAI_LOGIC"] != nil else { return false }
        guard Place.isTest else { print("TAI_LOGIC needs TAI_DATA"); return true }
        setvbuf(stdout, nil, _IOLBF, 0)
        NSApp.setActivationPolicy(.prohibited)
        if env["TAI_ONLY"] == "calendar" {
            calendar()
            if let path = env["TAI_SHOTS"], env["TAI_HOME"] != nil { calendarPictures(URL(fileURLWithPath: path)) }
            print("failed: \(failed)")
            return true
        }
        calendar(); days(); matching(); files(); projects(); panel(); swipes(); settings(); quick()
        if let path = env["TAI_SHOTS"], env["TAI_HOME"] != nil { pictures(URL(fileURLWithPath: path)) }
        print("failed: \(failed)")
        return true
    }

    private static func fresh(_ name: String, _ json: String? = nil) -> (Store, URL) {
        let file = Place.folder.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: file)
        if let json { try? Data(json.utf8).write(to: file) }
        return (Store(file: file), file)
    }

    // MARK: Calendar

    private static func calendar() {
        let today = "2026-12-30", monday = "2026-12-28"
        func timed(_ start: Int, _ length: Int) -> TaskItem { var t = TaskItem(title: "t", color: 0); t.schedule(today, start: start, length: length); return t }
        // Reading and saving
        let (store, file) = fresh("calendar.json", #"{"tasks":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"Old","day":"2026-12-30"},{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FE","title":"Bad","day":"2026-12-30","start":9999,"length":-5},{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FD","title":"Late","day":"2026-12-30","start":1380,"length":600}]}"#)
        check("calendar: older and broken files open", store.library.tasks.count == 3 && store.library.tasks[0].start == nil && store.library.tasks[1].start == nil && store.library.tasks[1].length == 15 && store.library.tasks[2].minutes == 60)
        store.updateTask(store.library.tasks[0].id) { $0.schedule("2027-01-04", start: 600, length: 90) }
        check("calendar: a time survives saving", Store(file: file).library == roundtrip(store.library) && store.library.tasks[0].start == 600)
        // Changing the day in other places
        var t = timed(600, 45)
        t.put(.day("2027-01-02"), today: today); check("calendar: another day keeps the time", t.day == "2027-01-02" && t.start == 600)
        t.put(.today, today: today); check("calendar: Today keeps the time and gets a real day", t.day == today && t.start == 600)
        t.put(.later, today: today); check("calendar: Later has no time", t.day == nil && t.start == nil && t.later)
        // Dropping
        t = TaskItem(title: "t", color: 0); t.put(.later)
        CalendarState.apply(.time(day: monday, start: 615, length: 60), to: &t, today: monday); check("calendar: Later to an hour", !t.later && t.day == monday && t.start == 615 && t.minutes == 60)
        CalendarState.apply(.day(monday), to: &t, today: monday); check("calendar: an hour to today without a time", t.start == nil && Days.place(t, today: monday) == .today)
        CalendarState.apply(.day(today), to: &t, today: monday); check("calendar: to another day without a time", t.start == nil && t.day == today)
        // Stretching
        check("calendar: lower end", CalendarState.resize(today, 600, 60, .bottom, to: 720) == .time(day: today, start: 600, length: 120))
        check("calendar: upper end", CalendarState.resize(today, 600, 60, .top, to: 540) == .time(day: today, start: 540, length: 120))
        check("calendar: never shorter than 15 minutes or past midnight", CalendarState.resize(today, 600, 60, .bottom, to: 300) == .time(day: today, start: 600, length: 15)
              && CalendarState.resize(today, 600, 60, .top, to: 900) == .time(day: today, start: 645, length: 15) && CalendarState.resize(today, 600, 60, .bottom, to: 3000) == .time(day: today, start: 600, length: 840))
        // Side by side
        let a = timed(540, 120), b = timed(600, 60), c = timed(660, 60), d = timed(900, 30), at = CalendarMath.columns([d, c, b, a])
        check("calendar: tasks at the same time share the width", at[a.id]! == (0, 2) && at[b.id]! == (1, 2) && at[c.id]! == (0, 1) && at[d.id]! == (0, 1))
        check("calendar: a plus only on free time", CalendarMath.free(CGPoint(x: 10, y: CalendarMath.y(550)), 100, [a, b]) == nil && CalendarMath.free(CGPoint(x: 80, y: CalendarMath.y(550)), 100, [a, b])! == (540, 60)
              && CalendarMath.free(CGPoint(x: 80, y: CalendarMath.y(610)), 100, [a, b]) == nil && CalendarMath.free(CGPoint(x: 5, y: CalendarMath.y(1435)), 100, [])! == (1410, 30))
        check("calendar: weeks and times", Days.months("2026-12-28", "2027-01-03") == "Dec 2026 – Jan 2027" && Days.months("2026-12-07", "2026-12-13") == "December 2026"
              && Days.time(0, .h12) == "12:00 AM" && Days.time(810, .h12) == "1:30 PM" && Days.time(1440, .h24) == "00:00" && Days.weekStart(Days.weekStart(today)) == Days.weekStart(today))
    }

    private static func calendarPictures(_ out: URL) {
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let settings = Settings.shared, before = settings.p, store = Store.shared, today = store.dayKey
        defer { settings.p = before }
        settings.p = Prefs(); settings.p.clock = .h24; settings.p.showPlayer = false
        let app = store.saveProject(Project(name: "App", color: 0))!, home = store.saveProject(Project(name: "Home", color: 4))!
        func add(_ title: String, _ day: Int, _ start: Int, _ length: Int, _ project: UUID? = nil) { store.updateTask(store.addTask(title, project: project)!) { $0.schedule(Days.add(day, to: today), start: start, length: length) } }
        add("Prepare the demo", 0, 60, 120, app); add("Call the bank", 0, 105, 15); add("Dentist", 1, 90, 60, home); add("Write the release notes for the new version", 1, 180, 90, app); add("Gym", -1, 60, 75)
        store.addTask("Reply to Marina"); store.addTask("Buy lamps", on: .day(Days.add(2, to: today)), project: home); store.addTask("Sort old photos", on: .later, project: home); store.addTask("Learn to juggle", on: .later)
        for style in [PanelStyle.edge, .glass] {
            settings.p.style = style
            for width in [1000.0, 720] {
                let model = PanelModel(); model.isOpen = true; model.showCalendar = true
                shot(BoardView().environmentObject(model), CGSize(width: width, height: 700), "50-\(style)-calendar-\(Int(width))", out)
            }
            let model = PanelModel(); var layout = PanelLayout(); layout.style = style; layout.edge = style == .glass ? .leading : .trailing; layout.size = CGSize(width: style == .glass ? 360 : 384, height: 700)
            model.layout = layout; model.isOpen = true
            shot(PanelRoot().environmentObject(model).environmentObject(model.fold), CGSize(width: 430, height: 760), "51-\(style)-panel", out)
        }
    }

    // MARK: Checks

    private static func days() {
        let today = "2026-12-27" // a Sunday
        let fm = FileManager.default, box = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let was = box.appendingPathComponent("was"), now = box.appendingPathComponent("now")
        check("old name: nothing to copy", Place.adopt(was, as: now) && !fm.fileExists(atPath: now.path))
        try? fm.createDirectory(at: was, withIntermediateDirectories: true)
        try? Data("a".utf8).write(to: was.appendingPathComponent("library.json"))
        let copied = Place.adopt(was, as: now)
        check("old name: lists are copied and kept", copied && ["was", "now"].allSatisfy { (try? String(contentsOf: box.appendingPathComponent("\($0)/library.json"), encoding: .utf8)) == "a" })
        try? Data("b".utf8).write(to: now.appendingPathComponent("library.json"))
        check("old name: copied only once", Place.adopt(was, as: now) && (try? String(contentsOf: now.appendingPathComponent("library.json"), encoding: .utf8)) == "b")
        check("old name: nothing left behind", (try? fm.contentsOfDirectory(atPath: box.path))?.count == 2)
        try? fm.removeItem(at: box)
        check("day after New Year's Eve", Days.add(1, to: "2026-12-31") == "2027-01-01")
        check("leap day", Days.add(1, to: "2028-02-28") == "2028-02-29" && Days.add(-1, to: "2027-03-01") == "2027-02-28")
        check("not a day", Days.date("2026-02-30") == nil && Days.date("soon") == nil && Days.date("") == nil && Days.date("2026-1-5") == nil)
        check("next Monday from Sunday, Monday, Tuesday, Saturday",
              Days.nextMonday(after: today) == "2026-12-28" && Days.nextMonday(after: "2026-12-28") == "2027-01-04"
              && Days.nextMonday(after: "2026-12-29") == "2027-01-04" && Days.nextMonday(after: "2027-01-02") == "2027-01-04")
        var tokyo = Calendar(identifier: .gregorian), la = tokyo
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!; la.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let moment = Date(timeIntervalSince1970: 1_798_329_600) // 2026-12-27 00:00 UTC
        check("the day is the local one", Days.key(moment, tokyo) == "2026-12-27" && Days.key(moment, la) == "2026-12-26")
        check("every day of three years survives", (0..<1100).allSatisfy { let k = Days.add($0, to: "2026-01-01"); return Days.date(k).map { Days.key($0) } == k }
              && Set((0..<1100).map { Days.add($0, to: "2026-01-01") }).count == 1100)
        check("titles", Days.title("2026-12-28", today: today) == "Tomorrow" && Days.title("2026-12-30", today: today) == "Wednesday, Dec 30"
              && Days.title("2027-12-01", today: today) == "Wednesday, Dec 1, 2027")
        check("short names", Days.short(.day("2026-12-30"), today: today) == "Wed, Dec 30" && Days.short(.day("2026-12-20"), today: today) == "Today" && Days.short(.later, today: today) == "Later")

        func task(_ t: String, _ when: When, done: Bool = false) -> TaskItem { var x = TaskItem(title: t, color: 0); x.put(when); if done { x.doneAt = Date() }; return x }
        check("overdue labels", Days.from(task("", .day("2026-12-25")), today: today) == "From Friday" && Days.from(task("", .day("2026-12-26")), today: today) == "From yesterday"
              && Days.from(task("", .day("2026-12-12")), today: today) == "From Dec 12" && Days.from(task("", .day("2025-12-12")), today: today) == "From Dec 12, 2025"
              && Days.from(task("", .day(today)), today: today) == nil && Days.from(task("", .today), today: today) == nil)
        let all = [task("later", .later), task("wed", .day("2026-12-30")), task("plain", .today), task("tomorrow", .day("2026-12-28")),
                   task("overdue", .day("2026-12-25")), task("due", .day(today)), task("done", .day("2026-12-29"), done: true), task("wed2", .day("2026-12-30"))]
        let s = Days.sections(all, today: today)
        check("sections in order", s.map(\.title) == ["Today", "Tomorrow", "Wednesday, Dec 30", "Later"])
        check("tasks in sections", s.map { $0.tasks.map(\.title) } == [["plain", "overdue", "due"], ["tomorrow"], ["wed", "wed2"], ["later"]])
        check("empty list still has Today", Days.sections([], today: today).map(\.title) == ["Today"])
        let grid = Days.grid("2026-12-27"), gap = grid.prefix { $0 == nil }.count
        check("month grid", grid.count == 42 && grid[gap] == "2026-12-01" && grid[gap + 31] == "2027-01-01" && Days.weekdays[gap] == "Tu" && Days.weekdays.count == 7)
        check("months", Days.addMonths(1, to: "2026-12-31") == "2027-01-01" && Days.addMonths(-1, to: "2027-01-31") == "2026-12-01" && Days.monthTitle("2027-01-05") == "January 2027")
    }

    private static func matching() {
        let list = ["App", "App Store", "Café", "Дом", "Ёлка", "Home office", "X"].enumerated().map { Project(name: $1, color: $0) }
        func names(_ text: String, plain: Bool = true) -> [String] { ProjectMatch.find(text, list, plain: plain).map { ($0.isNew ? "+" : "") + $0.name } }
        func rest(_ text: String) -> String? { ProjectMatch.find(text, list).first.map { ProjectMatch.remove($0, from: text) } }
        check("start of a name", names("Fix bug ap") == ["App", "App Store"])
        check("case and accents", names("buy beans CAFE") == ["Café"] && names("buy beans caf") == ["Café"])
        check("Cyrillic", names("Купить лампу до") == ["Дом"] && names("ДОМ") == ["Дом"] && names("игрушки елк") == ["Ёлка"])
        check("several words", names("Reply to reviews app st") == ["App Store"] && names("chair home of") == ["Home office"] && names("x app ") == ["App Store"])
        check("exact name first", ProjectMatch.find("app", list.reversed()).map(\.name) == ["App", "App Store"])
        check("one letter is not enough", names("plan a").isEmpty && names("x").isEmpty && names("").isEmpty && names("  ").isEmpty)
        check("only the start of a word and the end of the text", names("snap").isEmpty && names("app is broken").isEmpty && names("wrapp").isEmpty)
        check("# from the first letter", names("Fix #a") == ["App", "App Store"] && names("#д") == ["Дом"] && names("#x") == ["X"] && names("#").count == 7)
        check("# offers a new project", names("Fix #Garden") == ["+Garden"] && names("#New shop idea") == ["+New shop idea"])
        check("# with numbers or a sentence offers nothing", names("Fix #12").isEmpty && names("#urgent call the shop now").isEmpty && names("C# course").isEmpty && names("# title").isEmpty)
        check("# name, then more words", names("#App call Anna") == ["App"] && rest("#App call Anna") == "call Anna")
        check("only # once a project is chosen", names("fix app", plain: false).isEmpty && names("fix #app", plain: false).first == "App")
        check("the piece is removed", rest("Fix bug app st") == "Fix bug " && rest("дом") == "" && rest("Fix #a") == "Fix " && rest("chair home of") == "chair ")
    }

    private static func files() {
        // Written by hand the way version 1 saved it.
        let old = #"""
        {
          "ideas" : [ { "created" : "2026-12-20T10:00:00Z", "id" : "6F9619FF-8B86-D011-B42D-00C04FC964F1", "text" : "Idea", "topic" : "6F9619FF-8B86-D011-B42D-00C04FC964F2" } ],
          "tasks" : [
            { "color" : 2, "created" : "2026-12-20T10:00:00Z", "id" : "6F9619FF-8B86-D011-B42D-00C04FC964F3", "later" : false, "title" : "Now" },
            { "color" : 3, "created" : "2026-12-20T10:00:00Z", "id" : "6F9619FF-8B86-D011-B42D-00C04FC964F4", "later" : true, "title" : "Потом" },
            { "color" : 4, "created" : "2026-12-20T10:00:00Z", "doneAt" : "2026-12-21T10:00:00Z", "id" : "6F9619FF-8B86-D011-B42D-00C04FC964F5", "later" : false, "title" : "Finished" }
          ],
          "topics" : [ { "color" : 1, "id" : "6F9619FF-8B86-D011-B42D-00C04FC964F2", "name" : "App" } ]
        }
        """#
        let (store, file) = fresh("old.json", old)
        check("old file loads", store.problem == nil && store.library.tasks.count == 3 && store.library.ideas.count == 1 && store.library.topics.count == 1)
        check("old Today, Later and Done", store.today.map(\.title) == ["Now"] && store.later.map(\.title) == ["Потом"] && store.done.map(\.title) == ["Finished"])
        check("old details are kept", store.library.tasks[0].color == 2 && store.library.tasks[0].created == ISO8601DateFormatter().date(from: "2026-12-20T10:00:00Z") && store.ideas(in: store.library.topics[0].id).count == 1)
        check("loading does not rewrite the file", (try? String(contentsOf: file, encoding: .utf8)) == old)
        store.addTask("New", on: .day(Days.add(3, to: store.dayKey)), project: store.saveProject(Project(name: "P", color: 0)))
        let again = Store(file: file)
        check("new fields survive saving", again.library == roundtrip(store.library) && again.library.tasks[0].day == Days.add(3, to: store.dayKey) && again.library.tasks[0].project == store.library.projects[0].id)
        let (odd, _) = fresh("odd.json", #"{"tasks":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964F3","title":"A","day":"someday","project":7,"extra":true}]}"#)
        check("odd values do not lose the list", odd.problem == nil && odd.today.map(\.title) == ["A"])
        let (bad, badFile) = fresh("bad.json", "{oops")
        check("a broken file is put aside, not overwritten", bad.problem != nil && !FileManager.default.fileExists(atPath: badFile.path))
    }

    /// Saved dates have whole seconds.
    private static func roundtrip(_ library: Library) -> Library? {
        let e = JSONEncoder(), d = JSONDecoder(); e.dateEncodingStrategy = .iso8601; d.dateDecodingStrategy = .iso8601
        return (try? e.encode(library)).flatMap { try? d.decode(Library.self, from: $0) }
    }

    private static func projects() {
        let (store, _) = fresh("projects.json"), start = Date(timeIntervalSince1970: 1_798_372_800) // noon UTC, 27 Dec 2026
        store.clock = { start }; store.refreshDay()
        let today = store.dayKey, tomorrow = Days.add(1, to: today)
        check("blank project is refused", store.saveProject(Project(name: "  ", color: 0)) == nil)
        let app = store.saveProject(Project(name: " App ", color: 0))!, home = store.saveProject(Project(name: "Home", color: 1))!
        check("project name is trimmed", store.project(app)?.name == "App")
        let a = store.addTask("a", project: app)!, b = store.addTask("b", on: .day(tomorrow), project: app)!, c = store.addTask("c", on: .later)!, d = store.addTask("d")!
        check("filter", store.tasks(in: app).map(\.title) == ["b", "a"] && store.tasks(in: nil).count == 4)
        check("only today counts", store.today.map(\.id) == [d, a])

        store.moveTask(d, before: b)
        check("drop on a task moves to its day", store.tasks(on: .day(tomorrow)).map(\.id) == [b, d] || store.tasks(on: .day(tomorrow)).map(\.id) == [d, b])
        store.undo(); check("undo the drop", store.today.map(\.id) == [d, a])
        store.moveTask(c, to: .day(tomorrow)); check("drop on a heading", store.tasks(on: .day(tomorrow)).contains { $0.id == c } && store.later.isEmpty)
        store.moveTask(c, to: .later); check("back to Later", store.later.map(\.id) == [c] && store.library.tasks.first { $0.id == c }?.day == nil)

        store.updateTask(a) { $0.doneAt = Date() }; store.updateTask(d) { $0.doneAt = Date() }
        store.clearDone(in: app); check("Clear takes only the shown project", store.done.map(\.id) == [d])
        store.undo(); store.undo(); store.undo()

        store.deleteProject(app)
        check("deleting a project keeps its tasks", store.library.tasks.count == 4 && store.library.tasks.allSatisfy { $0.project == nil } && store.project(app) == nil)
        store.undo(); check("undo brings project and tasks back", store.tasks(in: app).count == 2 && store.project(app) != nil)
        store.moveProjects(from: [1], to: 0); check("reorder", store.library.projects.map(\.id) == [home, app])
        let new = store.saveProject(Project(name: "Garden", color: 2), for: c)
        check("new project for a task", store.tasks(in: new).map(\.id) == [c])
        store.undo(); check("both undone in one step", store.project(new) == nil && store.library.tasks.first { $0.id == c }?.project == nil)

        // Past midnight
        var published = 0
        let watch = store.$library.dropFirst().sink { _ in published += 1 }
        store.clock = { start.addingTimeInterval(86400) }; store.refreshDay()
        check("the next day arrives by itself", store.dayKey == tomorrow && Set(store.today.map(\.id)) == [a, b, d] && published == 1)
        check("on its day a task is not late", Days.from(store.library.tasks.first { $0.id == b }!, today: store.dayKey) == nil)
        store.refreshDay(); check("same day changes nothing", published == 1)
        store.clock = { start.addingTimeInterval(2 * 86400) }; store.refreshDay()
        let late = store.library.tasks.first { $0.id == b }!
        check("a day later it is late", Days.from(late, today: store.dayKey) == "From yesterday" && store.today.contains(late))
        store.moveTask(b, before: a); store.moveTask(b, to: .today)
        check("reordering in Today keeps the late label", store.library.tasks.first { $0.id == b }?.day == tomorrow)
        store.updateTask(b) { $0.put(.today) }; check("choosing Today clears it", store.library.tasks.first { $0.id == b }?.day == nil)
        watch.cancel()
        // The real notification, sent by hand.
        store.clock = { start.addingTimeInterval(3 * 86400) }
        NotificationCenter.default.post(name: .NSCalendarDayChanged, object: nil); spin(0.05)
        check("the midnight notification is heard", store.dayKey == Days.add(3, to: today))
    }

    private static func panel() {
        let store = Store.shared, model = PanelModel()
        let id = store.addTask("Panel task")!
        model.isOpen = true
        model.dayFor = .task(id); check("calendar keeps the panel open", model.isBusy)
        model.pickDay(.day(Days.add(4, to: store.dayKey)))
        check("picked day lands on the task", store.tasks(on: .day(Days.add(4, to: store.dayKey))).map(\.id) == [id] && model.dayFor == nil)
        model.adding = true; model.dayFor = .draft; model.pickDay(.later); check("picked day for the new task", model.draftWhen == .later)
        model.dayFor = .draft; model.draft = "half typed"
        check("Escape closes the calendar, then the field, and keeps the text", model.escape() && model.dayFor == nil && model.adding && model.escape() && !model.adding && !model.escape() && model.draft == "half typed")
        model.isOpen = false; check("the day waits together with the text", model.draftWhen == .later)
        model.isOpen = true; model.draft = ""; model.isOpen = false; check("without text the day starts over", model.draftWhen == .today)
        model.isOpen = true
        model.idleField = true; model.adding = true; check("an empty field that got the keyboard by itself lets the panel hide", !model.isBusy && !model.escape())
        model.draft = "a"; check("typing keeps it open", model.isBusy)
        model.draft = ""; model.idleField = false; check("so does a click into the field", model.isBusy)
        model.adding = false

        let work = store.saveProject(Project(name: "Work", color: 0))!, club = store.saveTopic(Topic(name: "Club", color: 2))!
        model.project = work; model.draft = "From the field"; model.add()
        check("a task goes into the shown project", store.today.first?.title == "From the field" && store.today.first?.project == work && model.draft.isEmpty && model.toast == nil)
        model.draftProject = nil; model.draft = "Elsewhere"; model.add()
        check("a task that is out of sight is announced", store.today.first?.project == nil && model.toast == "Added without a project")
        model.project = nil; model.adding = true
        model.draft = "Call Anna wo"; check("typing a project's name offers it", model.suggestions.map(\.name) == ["Work"])
        let before = store.library.tasks.count
        model.submit(); check("Return picks it and saves nothing yet", model.draftProject == work && model.draft == "Call Anna " && store.library.tasks.count == before && model.suggestions.isEmpty)
        model.submit(); check("the next Return saves the task there", store.today.first?.title == "Call Anna" && store.today.first?.project == work)
        check("the next task starts without it", model.draftProject == nil)
        model.draft = "At wo"; check("Escape keeps the words as text", model.escape() && model.suggestions.isEmpty && model.adding && model.draft == "At wo")
        model.submit(); check("and Return then saves them", store.today.first?.title == "At wo" && store.today.first?.project == nil)
        model.draft = "Plant roses #Garden"; model.submit()
        check("# makes a new project", store.library.projects.last?.name == "Garden" && model.draftProject == store.library.projects.last?.id && model.draft == "Plant roses ")
        model.draftProject = nil; model.tab = .ideas; model.draft = "about wo"; check("ideas are left alone", model.suggestions.isEmpty)
        model.tab = .tasks; model.draft = ""; model.adding = false
        model.draft = "  \n "; let n = store.library.tasks.count; model.add(); check("blank text adds nothing", store.library.tasks.count == n)
        model.tab = .ideas; model.topic = club; model.draft = "First line\nsecond line\n"; model.add()
        check("an idea keeps its line breaks", store.library.ideas.first?.text == "First line\nsecond line" && store.library.ideas.first?.topic == club)
        model.search = "SECOND"; check("search looks past the first line", model.matches(store.library.ideas[0].text) && !model.matches("third"))
        model.delete(store.library.ideas[0]); check("delete can be undone", store.library.ideas.isEmpty && model.toast == "Idea deleted")
        model.undo(); check("and is", store.library.ideas.count == 1)
        check("a task shows its project's colour", store.color(of: store.tasks(in: work)[0]) == Palette.dot(0))
        while store.library.tasks.contains(where: { $0.id == id }) { store.undo() }
        store.undo()
        model.newProject(for: id); check("project form", model.editsProject && model.projectTask == id && model.topicEditor != nil)
        _ = model.escape(); check("form state is cleared", !model.editsProject && model.projectTask == nil)
        model.dayFor = .draft; model.isOpen = false; check("hiding closes the calendar", model.dayFor == nil)
        while store.canUndo { store.undo() }
    }

    private static func swipes() {
        let s = SwipeState(), a = UUID(), b = UUID(), none = NSEvent.Phase()
        func go(_ phase: NSEvent.Phase, _ dx: Double, _ dy: Double = 0) -> SwipeState.Verdict { s.take(phase, none, CGSize(width: dx, height: dy)) }
        s.hovered = a
        check("up and down scrolls the list", go(.began, 0, 0) == .hold && go(.changed, 1, 6) == .release && go(.changed, 30, 5) == .pass && go(.ended, 0) == .pass && s.id == nil)
        check("sideways takes the row", go(.began, 1) == .hold && go(.changed, 8, 1) == .swallow && s.id == a && s.x == 9)
        _ = go(.changed, 40); _ = go(.ended, 0)
        check("far enough stays open", s.id == a && s.x == SwipeState.reveal)
        check("the glide after it does not scroll", s.take(none, .changed, CGSize(width: 5, height: 5)) == .swallow)
        _ = go(.began, -4); _ = go(.changed, -300); check("back only closes", s.x == 0); _ = go(.ended, 0); check("closed", s.id == nil)
        _ = go(.began, -4); _ = go(.changed, -60); _ = go(.ended, 0); check("the other way opens too", s.x == -SwipeState.reveal)
        s.hovered = b; _ = go(.began, 5); _ = go(.changed, 60); check("another row takes over", s.id == b && s.x == 65); _ = go(.ended, 0)
        _ = go(.began, 0, 5); check("scrolling closes the row", s.id == nil); _ = go(.ended, 0)
        _ = go(.began, 5); _ = go(.changed, 10); _ = go(.ended, 0); check("a small move springs back", s.id == nil)
        s.hovered = nil; check("between rows nothing is taken", go(.began, 9) == .pass && go(.changed, 50) == .pass && s.id == nil)
        s.hovered = a; check("a mouse wheel is left alone", go(none, 0, 3) == .pass)
    }

    private static func settings() {
        func updated(_ stored: [String: Any]) -> [String: Any] {
            var merged = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(Prefs()))) as? [String: Any] ?? [:]
            merged.merge(stored) { $1 }
            Settings.update(&merged, from: stored)
            return merged
        }
        let keys: [String: Any] = ["key": 8, "modifiers": 2048]
        let old = updated(["openOn": "click", "hideWhen": "clickElsewhere", "showPlayer": false])
        check("old settings follow the pointer now", old["openOn"] as? String == "hover" && old["hideWhen"] as? String == "pointerLeaves" && old["showPlayer"] as? Bool == false && old["centerKey"] != nil)
        check("never hiding stays", updated(["openOn": "click", "hideWhen": "never"])["hideWhen"] as? String == "never")
        check("a shortcut in use is not taken", updated(["ideaKey": keys])["centerKey"] == nil)
        let now = updated(["version": 2, "openOn": "click", "hideWhen": "clickElsewhere"])
        check("a later choice is kept", now["openOn"] as? String == "click" && now["hideWhen"] as? String == "clickElsewhere" && now["centerKey"] == nil)
        check("plate and notch sizes", Metrics.topPlate(.zero, hover: false).height == 13 && Metrics.topPlate(CGSize(width: 200, height: 38), hover: false) == CGSize(width: 216, height: 47))
    }

    private static func quick() {
        let store = Store.shared, model = QuickModel()
        var closed: [Bool] = []
        model.close = { closed.append($0) }
        for (i, n) in ["App", "App Store", "Дом"].enumerated() { store.saveProject(Project(name: n, color: i)) }
        let app = store.library.projects[0].id, shop = store.library.projects[1].id
        func start(_ text: String) { model.reset(); model.idea = false; closed = []; model.text = text }
        let down: UInt16 = 125, up: UInt16 = 126, esc: UInt16 = 53, enter: UInt16 = 36, back: UInt16 = 51, tab: UInt16 = 48

        start("Fix crash ap")
        check("suggestions show", model.suggestions.map(\.name) == ["App", "App Store"] && model.highlight == 0)
        check("Return picks and does not save", model.key(enter) && model.project == app && model.text == "Fix crash " && closed.isEmpty && store.library.tasks.isEmpty)
        check("the next Return goes to the field", !model.key(enter) && model.suggestions.isEmpty)
        model.submit(); check("and saves with the project", store.library.tasks.first?.title == "Fix crash" && store.library.tasks.first?.project == app && closed == [false])

        start("Reply ap")
        _ = model.key(down); check("Down moves", model.highlight == 1); _ = model.key(down); check("and goes around", model.highlight == 0)
        _ = model.key(up); _ = model.key(enter); check("the moved one is picked", model.project == shop)
        check("Delete in text is left to the field", !model.key(back))
        model.text = ""; check("Delete in an empty field takes the project off", model.key(back) && model.project == nil && !model.key(back))

        start("Write about app")
        check("Escape drops the suggestion only", model.key(esc) && model.suggestions.isEmpty && closed.isEmpty && model.text == "Write about app")
        model.submit(); check("then Return saves the text as it is", store.library.tasks.first?.title == "Write about app" && store.library.tasks.first?.project == nil)
        start("app"); _ = model.key(esc); model.text = "app s"; check("a dropped word stays dropped", model.suggestions.isEmpty)
        model.text = "app s дом"; check("another word asks again", model.suggestions.map(\.name) == ["Дом"])
        start("bug"); check("Escape without a suggestion closes and forgets", model.key(esc) && closed == [false])

        start("дом"); _ = model.key(enter); let n = store.library.tasks.count
        model.submit(); check("only a project name: chosen, nothing saved yet", store.project(model.project)?.name == "Дом" && model.text.isEmpty && store.library.tasks.count == n)
        model.text = "Лампа"; model.when = .day(Days.add(1, to: store.dayKey)); model.submit()
        check("day and project are saved", store.tasks(on: .day(Days.add(1, to: store.dayKey))).first?.title == "Лампа" && store.library.tasks.first?.project == store.library.projects[2].id)

        start("Plant roses #Garden"); check("# offers to create", model.suggestions.first?.isNew == true)
        _ = model.key(enter); check("and creates", store.library.projects.last?.name == "Garden" && model.project == store.library.projects.last?.id && model.text == "Plant roses ")

        start("app"); check("Tab switches with a suggestion up", model.key(tab) && model.idea && model.suggestions.isEmpty); _ = model.key(tab)
        check("and back", !model.idea && !model.suggestions.isEmpty)
        model.picking = true; check("Escape closes the calendar first", model.suggestions.isEmpty && !model.key(enter) && model.key(esc) && !model.picking && closed.isEmpty)
        start("Plain"); model.project = app; store.deleteProject(app); model.submit(); check("a deleted project is not saved", store.library.tasks.first?.project == nil)
        while store.canUndo { store.undo() }
    }

    // MARK: Pictures

    private static func spin(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

    /// Draws a view from a window that is never put on screen.
    private static func shot(_ view: some View, _ size: CGSize, _ name: String, _ out: URL, wall: Bool = true) {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false; window.backgroundColor = .clear
        let host = NSHostingView(rootView: AnyView(view
            .environmentObject(Store.shared).environmentObject(Settings.shared).environmentObject(Limits.shared).environmentObject(Player.shared)))
        host.sizingOptions = []
        window.contentView = host
        window.setContentSize(size)
        host.layoutSubtreeIfNeeded(); spin(0.7); host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return check("picture \(name)", false) }
        host.cacheDisplay(in: host.bounds, to: rep)
        let image = NSImage(size: size, flipped: false) { rect in
            if wall { NSGradient(colors: [NSColor(red: 0.25, green: 0.1, blue: 0.5, alpha: 1), NSColor(red: 0.8, green: 0.15, blue: 0.4, alpha: 1)])!.draw(in: rect, angle: -60) }
            else { NSColor.windowBackgroundColor.setFill(); rect.fill() }
            return rep.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        }
        let png = image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
        check("picture \(name)", !window.isVisible && (try? png?.write(to: out.appendingPathComponent(name + ".png"))) != nil)
    }

    private static func pictures(_ out: URL) {
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let settings = Settings.shared, before = settings.p, store = Store.shared
        defer { settings.p = before }
        settings.p = Prefs(); settings.p.landscape = .sunset; settings.p.showPlayer = false
        func panel(_ style: PanelStyle, _ name: String, height: Double = 860, notch: CGSize = .zero, centered: Bool = false, open: Bool = true, _ setup: (PanelModel) -> Void = { _ in }) {
            settings.p.style = style
            let model = PanelModel()
            var layout = PanelLayout()
            layout.style = style
            layout.edge = style == .island ? .top : style == .glass ? .leading : .trailing
            layout.size = style == .island ? CGSize(width: 820, height: 430) : CGSize(width: style == .glass ? 360 : 384, height: height)
            layout.notch = notch; layout.centered = centered
            model.layout = layout; model.isOpen = open
            setup(model)
            let size = style == .island ? CGSize(width: 920, height: 520) : CGSize(width: centered ? 480 : 430, height: height + 60)
            shot(PanelRoot().environmentObject(model).environmentObject(model.fold), size, name, out)
        }
        func quick(_ style: PanelStyle, _ name: String, _ setup: (QuickModel) -> Void) {
            settings.p.style = style
            let model = QuickModel(); model.shown = true
            setup(model)
            shot(QuickView().environmentObject(model), CGSize(width: 800, height: 620), name, out)
        }

        func board(_ style: PanelStyle, _ name: String, _ setup: (PanelModel) -> Void) {
            settings.p.style = style
            let model = PanelModel(); model.isOpen = true
            setup(model)
            shot(BoardView().environmentObject(model), CGSize(width: 1100, height: 720), name, out)
        }

        let today = store.dayKey
        for t in ["Reply to Marina", "Prepare the demo"] { store.addTask(t) }
        panel(.edge, "00-edge-no-projects", height: 640)
        let app = store.saveProject(Project(name: "App", color: 0))!, shop = store.saveProject(Project(name: "App Store", color: 6))!
        let home = store.saveProject(Project(name: "Home", color: 4))!; store.saveProject(Project(name: "Дача и сад", color: 3)); store.saveProject(Project(name: "Conference talks 2027", color: 5))
        store.addTask("Answer new reviews and thank people who wrote a long one", project: shop)
        store.addTask("Send the invoice", on: .day(Days.add(-2, to: today)), project: app)
        store.addTask("Buy lamps", on: .day(Days.add(1, to: today)), project: home)
        store.addTask("Record a preview video", on: .day(Days.add(3, to: today)), project: app)
        store.addTask("Dentist at 10", on: .day(Days.add(3, to: today)))
        store.addTask("Sort old photos", on: .later, project: home)
        let done = store.addTask("Fix the login screen", project: app)!; store.updateTask(done) { $0.doneAt = Date() }
        let product = store.saveTopic(Topic(name: "Product", color: 6))!, posts = store.saveTopic(Topic(name: "Posts", color: 1))!, trips = store.saveTopic(Topic(name: "Trips", color: 4))!
        store.addIdea("Take a train to the sea in spring, no plan", topic: trips)
        store.addIdea("A post on why a short list beats a long one.\n\nStart with the morning when everything felt urgent, then show the same day with three tasks. End with the question: what would you cross out first?", topic: posts)
        store.addIdea("What if mornings started with one line in a journal?", topic: nil)
        store.addIdea((1...9).map { "Step \($0): one more line of a long idea" }.joined(separator: "\n"), topic: product)
        store.addIdea("A done sound like the click of a good pen", topic: product)
        for style in [PanelStyle.edge, .glass] {
            panel(style, "20-\(style)-ideas") { $0.tab = .ideas }
            panel(style, "21-\(style)-ideas-typing") { $0.tab = .ideas; $0.topic = posts; $0.adding = true; $0.draft = "One idea can be longer than a single line, so the field grows with it\nand keeps line breaks" }
            panel(style, "22-\(style)-center", height: 720, centered: true)
            panel(style, "23-\(style)-swiped") { m in
                let row = store.today[1].id
                m.swipe.hovered = row; _ = m.swipe.take(.began, [], CGSize(width: 9, height: 0)); _ = m.swipe.take(.changed, [], CGSize(width: 90, height: 0)); _ = m.swipe.take(.ended, [], .zero)
            }
            board(style, "24-\(style)-board-tasks") { _ in }
            board(style, "25-\(style)-board-ideas") { $0.tab = .ideas }
            board(style, "26-\(style)-board-search") { $0.tab = .ideas; $0.search = "line" }
        }
        let notch = CGSize(width: 200, height: 38)
        panel(.island, "27-notch-open", notch: notch); panel(.island, "28-notch-closed", notch: notch, open: false)
        panel(.island, "29-top-closed", open: false); panel(.island, "30-island-center", centered: true)
        for page in SettingsPage.allCases {
            settings.p.style = .edge
            let state = SettingsState(); state.page = page
            shot(SettingsView().environmentObject(state), CGSize(width: 820, height: 680), "31-settings-\(page.rawValue)", out)
        }
        for style in [PanelStyle.edge, .glass] {
            panel(style, "01-\(style)-days")
            panel(style, "02-\(style)-filtered") { $0.project = app; $0.showDone = true }
            panel(style, "03-\(style)-calendar") { $0.dayFor = .task(store.today[0].id) }
            panel(style, "04-\(style)-adding") { $0.adding = true; $0.draft = "Call the bank"; $0.draftWhen = .day(Days.add(3, to: today)) }
            panel(style, "33-\(style)-suggest") { $0.adding = true; $0.draft = "Call the bank ap"; $0.highlight = 1 }
            panel(style, "05-\(style)-new-project") { $0.newProject() }
            quick(style, "06-\(style)-quick-one") { $0.text = "Water the plants hom" }
            quick(style, "07-\(style)-quick-several") { $0.text = "Fix the crash ap"; $0.highlight = 1 }
            quick(style, "08-\(style)-quick-chosen") { $0.text = "Fix the crash "; $0.project = app; $0.when = .day(Days.add(3, to: today)) }
            quick(style, "09-\(style)-quick-calendar") { $0.text = "Fix the crash"; $0.picking = true }
            quick(style, "10-\(style)-quick-new") { $0.text = "Plant roses #Garden" }
        }
        panel(.island, "11-island-days"); panel(.island, "12-island-calendar") { $0.dayFor = .draft; $0.adding = true }
        settings.p.compactRows = true; settings.p.textScale = 1.15; panel(.edge, "13-edge-large-compact")
        settings.p.compactRows = false; settings.p.textScale = 1
    }
}
#endif
