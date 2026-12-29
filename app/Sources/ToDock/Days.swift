import SwiftUI

/// The day a task is meant for.
enum When: Hashable {
    case today, day(String), later
}

struct DaySection: Identifiable, Equatable {
    let when: When
    let title: String
    var tasks: [TaskItem]
    var id: When { when }
}

/// Calendar days as plain "yyyy-MM-dd" text. No times and no time zones, so a day never shifts, and text order is day order.
enum Days {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .autoupdatingCurrent
        c.firstWeekday = Calendar.autoupdatingCurrent.firstWeekday
        return c
    }

    static func key(_ date: Date, _ calendar: Calendar = calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// Noon, because midnight does not exist on some days in some countries. Nil for anything that is not a real day.
    static func date(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)),
              Self.key(date) == key else { return nil }
        return date
    }

    static func add(_ days: Int, to key: String) -> String {
        guard let date = date(key), let next = calendar.date(byAdding: .day, value: days, to: date) else { return key }
        return Self.key(next)
    }

    private static func distance(from a: String, to b: String) -> Int {
        guard let a = date(a), let b = date(b) else { return 0 }
        return Int((b.timeIntervalSince(a) / 86400).rounded())
    }

    /// The first Monday after the given day.
    static func nextMonday(after key: String) -> String {
        guard let date = date(key) else { return key }
        return add((9 - calendar.component(.weekday, from: date) + 6) % 7 + 1, to: key)
    }

    // MARK: Grouping

    static func place(_ task: TaskItem, today: String) -> When {
        if task.later { return .later }
        guard let day = task.day, day > today else { return .today }
        return .day(day)
    }

    /// Today always, then every coming day that has tasks, then Later. Done tasks are left out.
    static func sections(_ tasks: [TaskItem], today: String) -> [DaySection] {
        let groups = Dictionary(grouping: tasks.filter { !$0.isDone }) { place($0, today: today) }
        let coming = groups.keys.compactMap { if case .day(let key) = $0 { key } else { nil } }.sorted()
        var all = [DaySection(when: .today, title: "Today", tasks: groups[.today] ?? [])]
        all += coming.map { DaySection(when: .day($0), title: title($0, today: today), tasks: groups[.day($0)]!) }
        if let later = groups[.later] { all.append(DaySection(when: .later, title: "Later", tasks: later)) }
        return all
    }

    // MARK: Names

    private static func format(_ key: String, _ style: (Date.FormatStyle) -> Date.FormatStyle) -> String {
        guard let date = date(key) else { return key }
        return date.formatted(style(Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone)))
    }

    /// "Tomorrow", "Wednesday, Dec 30". The year only when the day is far away.
    static func title(_ key: String, today: String) -> String {
        if key == today { return "Today" }
        if key == add(1, to: today) { return "Tomorrow" }
        let far = abs(distance(from: today, to: key)) > 300
        return format(key) { far ? $0.weekday(.wide).month(.abbreviated).day().year() : $0.weekday(.wide).month(.abbreviated).day() }
    }

    /// For small buttons: "Tomorrow", "Wed, Dec 30".
    static func short(_ when: When, today: String) -> String {
        switch when {
        case .today: return "Today"
        case .later: return "Later"
        case .day(let key):
            if key <= today { return "Today" }
            if key == add(1, to: today) { return "Tomorrow" }
            return format(key) { $0.weekday(.abbreviated).month(.abbreviated).day() }
        }
    }

    /// Label of a task whose day has passed: "From Friday", "From Dec 12". Nil when the day is not over yet.
    static func from(_ task: TaskItem, today: String) -> String? {
        guard !task.isDone, !task.later, let day = task.day, day < today else { return nil }
        let ago = distance(from: day, to: today)
        if ago == 1 { return "From yesterday" }
        return "From " + format(day) { ago < 7 ? $0.weekday(.wide) : ago > 300 ? $0.month(.abbreviated).day().year() : $0.month(.abbreviated).day() }
    }

    // MARK: Times

    /// "14:30" or "2:30 PM". Minutes after midnight; the end of the day reads as midnight.
    static func time(_ minutes: Int, _ clock: ClockStyle) -> String {
        let h = minutes / 60 % 24, m = minutes % 60
        if twelve(clock) { return String(format: "%d:%02d %@", (h + 11) % 12 + 1, m, h < 12 ? "AM" : "PM") }
        return String(format: "%02d:%02d", h, m)
    }
    /// For the side of the calendar: "14:00" or "2 PM".
    static func hour(_ h: Int, _ clock: ClockStyle) -> String {
        twelve(clock) ? "\((h + 11) % 12 + 1) \(h < 12 ? "AM" : "PM")" : time(h * 60, clock)
    }
    static func span(_ start: Int, _ length: Int, _ clock: ClockStyle) -> String { time(start, clock) + " – " + time(start + length, clock) }
    private static func twelve(_ clock: ClockStyle) -> Bool {
        clock == .h12 || clock == .system && DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") == true
    }

    // MARK: Week

    static func weekStart(_ key: String) -> String {
        guard let date = date(key) else { return key }
        return add(-((calendar.component(.weekday, from: date) - calendar.firstWeekday + 7) % 7), to: key)
    }
    static func weekday(_ key: String) -> String { format(key) { $0.weekday(.abbreviated) } }
    /// "December 2026", or "Dec 2026 – Jan 2027" for days in two months.
    static func months(_ first: String, _ last: String) -> String {
        if month(first) == month(last) { return monthTitle(first) }
        let end = format(last) { $0.month(.abbreviated).year() }
        return format(first) { first.prefix(4) == last.prefix(4) ? $0.month(.abbreviated) : $0.month(.abbreviated).year() } + " – " + end
    }

    // MARK: Month

    static func month(_ key: String) -> String { String(key.prefix(7)) + "-01" }
    static func monthTitle(_ key: String) -> String { format(key) { $0.month(.wide).year() } }
    static func addMonths(_ n: Int, to key: String) -> String {
        guard let date = date(month(key)), let next = calendar.date(byAdding: .month, value: n, to: date) else { return key }
        return Self.key(next)
    }

    /// Six weeks: empty places so that weekdays line up, the month, and the first days of the next one,
    /// so that next week is in reach at the end of a month.
    static func grid(_ key: String) -> [String?] {
        let first = month(key), calendar = calendar
        guard let date = date(first) else { return [] }
        let gap = (calendar.component(.weekday, from: date) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: gap) + (0..<42 - gap).map { add($0, to: first) }
    }

    static var weekdays: [String] {
        let names = ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"], first = calendar.firstWeekday - 1
        return Array(names[first...] + names[..<first])
    }
}

/// Today, Tomorrow, Next Monday, Pick a day…, Later. For menus.
struct DayMenu: View {
    @EnvironmentObject var store: Store
    let when: When
    let set: (When) -> Void
    let pick: () -> Void

    var body: some View {
        let tomorrow = When.day(Days.add(1, to: store.dayKey)), monday = When.day(Days.nextMonday(after: store.dayKey))
        item("Today", .today)
        item("Tomorrow", tomorrow)
        item("Next Monday", monday)
        Toggle("Pick a day…", isOn: Binding(get: { ![.today, tomorrow, monday, .later].contains(when) }, set: { _ in pick() }))
        item("Later", .later)
    }
    private func item(_ title: String, _ value: When) -> some View {
        Toggle(title, isOn: Binding(get: { when == value }, set: { _ in set(value) }))
    }
}

/// One month to choose a day from. Arrow keys move, Return picks. Past days are out of reach.
struct DayCalendar: View {
    @Environment(\.theme) private var theme
    let today: String
    let pick: (String) -> Void
    @State private var cursor: String
    @State private var hover: String?
    @FocusState private var focused: Bool

    init(today: String, selected: When, pick: @escaping (String) -> Void) {
        self.today = today
        self.pick = pick
        if case .day(let key) = selected, key > today { _cursor = State(initialValue: key) } else { _cursor = State(initialValue: today) }
    }

    var body: some View {
        let first = Days.month(cursor) == Days.month(today)
        VStack(spacing: 10) {
            HStack(spacing: 2) {
                Text(Days.monthTitle(cursor)).text(16, .medium).padding(.leading, 8)
                Spacer()
                arrow("chevron.left", "Previous month") { cursor = max(today, Days.addMonths(-1, to: cursor)) }
                    .opacity(first ? 0.3 : 1).disabled(first)
                arrow("chevron.right", "Next month") { cursor = Days.addMonths(1, to: cursor) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
                ForEach(Days.weekdays, id: \.self) { Text($0).text(12).foregroundStyle(theme.mute).frame(height: 24).accessibilityHidden(true) }
                ForEach(Array(Days.grid(cursor).enumerated()), id: \.offset) { _, key in
                    if let key { cell(key).opacity(Days.month(key) == Days.month(cursor) ? 1 : 0.55) } else { Color.clear.frame(height: 34) }
                }
            }
        }
        .foregroundStyle(theme.ink)
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            let step = [KeyEquivalent.leftArrow: -1, .rightArrow: 1, .upArrow: -7, .downArrow: 7][press.key] ?? 0
            cursor = max(today, Days.add(step, to: cursor))
            return .handled
        }
        .onKeyPress(.return) { pick(cursor); return .handled }
        .onAppear { DispatchQueue.main.async { focused = true } }
    }

    private func arrow(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func cell(_ key: String) -> some View {
        let on = key == cursor, past = key < today
        return Button { pick(key) } label: {
            Text(String(Int(key.suffix(2)) ?? 0)).text(14, key == today ? .semibold : .regular)
                .foregroundStyle(on ? theme.onAction : past ? theme.mute.opacity(0.45) : theme.ink)
                .frame(width: 34, height: 34)
                .background { if on { Circle().fill(theme.action) } else if hover == key, !past { Circle().fill(theme.ink.opacity(0.1)) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(past)
        .onHover { hover = $0 ? key : hover == key ? nil : hover }
        .accessibilityLabel(key == today ? "Today" : Days.title(key, today: today))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The calendar as a small form of its own.
struct DayPop: View {
    @Environment(\.theme) private var theme
    let today: String
    let selected: When
    let pick: (When) -> Void

    var body: some View {
        DayCalendar(today: today, selected: selected) { pick($0 == today ? .today : .day($0)) }
            .padding(14).frame(width: 300)
            .background(theme.pop, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.45), radius: 26, y: 14)
            .accessibilityElement(children: .contain).accessibilityLabel("Pick a day")
    }
}
