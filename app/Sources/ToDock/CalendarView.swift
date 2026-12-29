import SwiftUI

/// Sizes and sums of the calendar, apart from the views so that they can be tested.
enum CalendarMath {
    static let hour = 52.0, gutter = 54.0, step = 15
    static let height = hour * 24
    /// The least height a task needs to be readable, and the minutes that stand for it.
    static let lowest = 22.0
    static var lowestMinutes: Int { Int((lowest / hour * 60).rounded(.up)) }

    static func y(_ minutes: Int) -> Double { Double(minutes) / 60 * hour }
    static func snap(_ y: Double) -> Int { Int((y / hour * 60 / Double(step)).rounded()) * step }

    /// The half hour under the pointer, for a new task of the usual length. Nil on top of a task.
    static func free(_ point: CGPoint, _ width: Double, _ tasks: [TaskItem]) -> (start: Int, length: Int)? {
        let minute = Int(point.y / hour * 60)
        guard 0..<1440 ~= minute else { return nil }
        let places = columns(tasks)
        for task in tasks {
            let start = task.start ?? 0
            guard start..<start + max(task.minutes, lowestMinutes) ~= minute, let place = places[task.id] else { continue }
            let part = width / Double(place.of)
            if point.x >= part * Double(place.column), point.x < part * Double(place.column + 1) { return nil }
        }
        let start = minute / 30 * 30
        return (start, min(TaskItem.usualLength, 1440 - start))
    }

    /// A whole week when there is room for it, otherwise fewer days.
    static func days(_ width: Double) -> Int { width / 7 >= 84 ? 7 : min(6, max(2, Int(width / 110))) }

    /// Tasks at the same time stand side by side: the column of each one and how many columns its group has.
    static func columns(_ tasks: [TaskItem]) -> [UUID: (column: Int, of: Int)] {
        var result: [UUID: (column: Int, of: Int)] = [:]
        var group: [(id: UUID, column: Int)] = [], ends: [Int] = []
        func close() { for item in group { result[item.id] = (item.column, ends.count) }; group = []; ends = [] }
        for task in tasks.sorted(by: { ($0.start ?? 0, -$0.minutes, $0.id.uuidString) < ($1.start ?? 0, -$1.minutes, $1.id.uuidString) }) {
            let start = task.start ?? 0, end = start + max(task.minutes, lowestMinutes)
            if let last = ends.max(), last <= start { close() }
            if let free = ends.firstIndex(where: { $0 <= start }) { ends[free] = end; group.append((task.id, free)) }
            else { ends.append(end); group.append((task.id, ends.count - 1)) }
        }
        close()
        return result
    }
}

/// Which days are shown and what is being dragged.
@MainActor
final class CalendarState: ObservableObject {
    enum Grip { case whole, top, bottom }
    enum Target: Equatable { case time(day: String, start: Int, length: Int), day(String), later }
    struct Drag: Equatable {
        let task: TaskItem, grip: Grip
        /// From the top of the task to the pointer.
        let grab: Double
        var target: Target?
    }
    /// Moves with every step of the mouse, so only the small floating label listens to it.
    final class Pointer: ObservableObject { @Published var at = CGPoint.zero }

    /// A day in the shown week. Nil follows today.
    @Published var anchor: String?
    @Published private(set) var drag: Drag?
    /// A free place where a new task is being named.
    struct Draft: Equatable { let day: String, start: Int, length: Int }
    @Published var draft: Draft?
    let pointer = Pointer()

    // Where things are, in the space of the whole calendar.
    var days: [String] = []
    var viewport = CGRect.zero, tray = CGRect.zero
    weak var scroll: NSScrollView?
    /// Escape was pressed: the rest of the drag that began here does nothing.
    private var ignored: CGPoint?
    private var origin = CGPoint.zero
    /// The pointer has been well inside the hours, so their edges may scroll now.
    private var inside = false

    var top: Double { viewport.minY - (scroll?.contentView.bounds.origin.y ?? 0) }

    func move(_ task: TaskItem, _ grip: Grip, from start: CGPoint, to point: CGPoint) {
        guard start != ignored else { return }
        ignored = nil
        pointer.at = point
        if drag == nil {
            // In the list and in the row above the hours there is no place in time to hold on to.
            let grab = viewport.contains(start) ? task.start.map { start.y - top - CalendarMath.y($0) } ?? 10 : 10
            origin = start; draft = nil
            inside = false
            drag = Drag(task: task, grip: grip, grab: grab)
            keepScrolling()
        }
        aim()
    }

    /// The mouse button is up, or the drag was broken off.
    func end(save: Bool) {
        let last = drag
        drag = nil; ignored = nil
        guard save, let last, let target = last.target else { return }
        let store = Store.shared
        withAnimation(.smooth(duration: 0.2)) {
            store.updateTask(last.task.id) { Self.apply(target, to: &$0, today: store.dayKey) }
        }
    }

    /// True when there was a drag to give up.
    func cancel() -> Bool {
        guard drag != nil else { return false }
        drag = nil; ignored = origin
        return true
    }

    static func apply(_ target: Target, to task: inout TaskItem, today: String) {
        switch target {
        case .time(let day, let start, let length): task.schedule(day, start: start, length: length)
        case .day(let day):
            task.start = nil
            let when = day <= today ? When.today : .day(day)
            // One that is late and stays in Today keeps saying since when.
            if Days.place(task, today: today) != when { task.put(when, today: today) }
        case .later: task.put(.later)
        }
    }

    private func aim() {
        guard var next = drag else { return }
        next.target = target(next, pointer.at)
        if next != drag { drag = next }
    }

    private func target(_ drag: Drag, _ point: CGPoint) -> Target? {
        let task = drag.task, today = Store.shared.dayKey
        if drag.grip != .whole {
            guard let day = task.day, let start = task.start else { return nil }
            return Self.resize(day, start, task.minutes, drag.grip, to: CalendarMath.snap(point.y - top))
        }
        guard !days.isEmpty, viewport.width > CalendarMath.gutter else { return nil }
        // From the calendar into the list: to Later. Within the list nothing moves.
        if point.x < tray.maxX { return origin.x < tray.maxX ? nil : .later }
        let width = (viewport.width - CalendarMath.gutter) / Double(days.count)
        let column = Int(((point.x - viewport.minX - CalendarMath.gutter) / width).rounded(.down))
        var day = days[min(max(column, 0), days.count - 1)]
        // Nothing new is planned for a day that is over.
        if day < today, day != task.day || point.y < viewport.minY {
            guard days.contains(today) else { return nil }
            day = today
        }
        if point.y < viewport.minY { return .day(day) }
        let start = CalendarMath.snap(point.y - drag.grab - top)
        return .time(day: day, start: min(max(start, 0), 1440 - task.minutes), length: task.minutes)
    }

    static func resize(_ day: String, _ start: Int, _ length: Int, _ grip: Grip, to minute: Int) -> Target {
        let end = start + length
        if grip == .top {
            let new = min(max(minute, 0), end - TaskItem.shortest)
            return .time(day: day, start: new, length: end - new)
        }
        return .time(day: day, start: start, length: min(max(minute, start + TaskItem.shortest), 1440) - start)
    }

    /// Near the upper or lower edge the hours move by themselves.
    private func keepScrolling() {
        Task { [weak self] in
            while let self, self.drag != nil {
                let y = self.pointer.at.y, zone = 34.0
                if self.viewport.insetBy(dx: 0, dy: zone).contains(CGPoint(x: self.viewport.midX, y: y)) { self.inside = true }
                if self.inside, let scroll = self.scroll, y > self.viewport.minY, y < self.viewport.maxY {
                    let over = y < self.viewport.minY + zone ? y - self.viewport.minY - zone : max(0, y - self.viewport.maxY + zone)
                    if over != 0 { self.scroll(to: scroll.contentView.bounds.origin.y + over / 4) }
                }
                self.aim()
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    func scroll(to y: Double) {
        guard let scroll, let content = scroll.documentView else { return }
        let most = max(0, content.frame.height - scroll.contentView.bounds.height)
        scroll.contentView.scroll(to: CGPoint(x: 0, y: min(max(y, 0), most)))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// The current time, a little below the top.
    func scrollToNow() {
        let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
        scroll(to: CalendarMath.y((now.hour ?? 0) * 60 + (now.minute ?? 0)) - 2 * CalendarMath.hour)
    }
}

/// Days side by side, hours from top to bottom, tasks as filled blocks that can be moved and stretched.
struct CalendarView: View {
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    @Environment(\.theme) private var theme
    @ObservedObject var state: CalendarState
    @State private var untimedHeight = 30.0

    static let space = "calendar"

    var body: some View {
        GeometryReader { geo in
            let count = CalendarMath.days(geo.size.width - 40 - CalendarMath.gutter)
            let anchor = state.anchor ?? store.dayKey
            let first = count == 7 ? Days.weekStart(anchor) : anchor
            let days = (0..<count).map { Days.add($0, to: first) }
            VStack(spacing: 0) {
                bar(days)
                heads(days)
                untimed(days)
                Rectangle().fill(theme.line).frame(height: 1)
                ScrollView { hours(days) }
                    // A visible bar would push the columns out from under their days.
                    .scrollIndicators(.never)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { state.viewport = $0 }
            }
            .padding(.horizontal, 20)
            .onChange(of: days, initial: true) { _, now in state.days = now }
        }
        .onDisappear { state.end(save: false); state.draft = nil }
    }

    // MARK: Above the hours

    private func bar(_ days: [String]) -> some View {
        HStack(spacing: 4) {
            Text(Days.months(days[0], days[days.count - 1])).text(24, .medium).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            Button { state.anchor = nil; state.scrollToNow() } label: {
                Text("Today").text(14).padding(.horizontal, 14).frame(height: 34)
                    .background(theme.field, in: Capsule()).overlay(Capsule().strokeBorder(theme.line, lineWidth: 1)).contentShape(Capsule())
            }
            .buttonStyle(Pressable()).padding(.trailing, 4)
            arrow("chevron.left", days.count == 7 ? "Previous week" : "Earlier days") { state.anchor = Days.add(-days.count, to: days[0]) }
            arrow("chevron.right", days.count == 7 ? "Next week" : "Later days") { state.anchor = Days.add(days.count, to: days[0]) }
        }
        .padding(.top, 26).padding(.bottom, 12)
    }

    private func arrow(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).frame(width: 34, height: 34).contentShape(Rectangle())
        }
        .buttonStyle(Pressable()).help(label).accessibilityLabel(label)
    }

    private func heads(_ days: [String]) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: CalendarMath.gutter, height: 1)
            ForEach(days, id: \.self) { day in
                let today = day == store.dayKey
                HStack(spacing: 5) {
                    Text(Days.weekday(day)).foregroundStyle(theme.mute)
                    Text(String(Int(day.suffix(2)) ?? 0)).fontWeight(today ? .semibold : .regular)
                        .foregroundStyle(today ? theme.onAction : day < store.dayKey ? theme.mute : theme.ink)
                        .padding(.horizontal, 6).frame(minWidth: 26, minHeight: 26)
                        .background { if today { Capsule().fill(theme.action) } }
                }
                .text(14).lineLimit(1).frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore).accessibilityLabel(Days.title(day, today: store.dayKey))
            }
        }
        .padding(.bottom, 6)
    }

    /// Tasks that have a day but no time.
    private func untimed(_ days: [String]) -> some View {
        ScrollView {
            HStack(alignment: .top, spacing: 0) {
                Text("No time").text(11).foregroundStyle(theme.mute).frame(width: CalendarMath.gutter - 8, height: 24, alignment: .trailing).padding(.trailing, 8)
                ForEach(days, id: \.self) { day in
                    let tasks = store.tasks(on: day == store.dayKey ? .today : .day(day)).filter { $0.start == nil }
                    VStack(spacing: 3) { ForEach(tasks) { TaskChip(task: $0, state: state) } }
                        .padding(.horizontal, 2).frame(maxWidth: .infinity, minHeight: 24, alignment: .top)
                        .background {
                            if state.drag?.target == .day(day) { RoundedRectangle(cornerRadius: 7, style: .continuous).fill(theme.ink.opacity(0.14)).padding(.horizontal, 1) }
                        }
                }
            }
            .padding(.bottom, 6)
            .onGeometryChange(for: Double.self) { $0.size.height } action: { untimedHeight = $0 }
        }
        .scrollIndicators(.never)
        .frame(height: min(untimedHeight, 118))
    }

    // MARK: The hours

    private func hours(_ days: [String]) -> some View {
        HStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                Color.clear
                ForEach(1..<24, id: \.self) { h in
                    Text(Days.hour(h, settings.p.clock)).font(.system(size: 11)).monospacedDigit().foregroundStyle(theme.mute)
                        .frame(height: 14).offset(y: CalendarMath.y(h * 60) - 7).id(h)
                }
            }
            .frame(width: CalendarMath.gutter - 8).padding(.trailing, 8).accessibilityHidden(true)
            ForEach(days, id: \.self) { DayColumn(day: $0, state: state) }
        }
        .frame(height: CalendarMath.height)
        .background(alignment: .topLeading) {
            Canvas { context, size in
                for h in 1..<24 {
                    context.fill(Path(CGRect(x: CalendarMath.gutter, y: CalendarMath.y(h * 60), width: size.width, height: 1)), with: .color(theme.line))
                }
            }
        }
        .background(ScrollFinder { scroll in
            guard state.scroll !== scroll else { return }
            state.scroll = scroll
            DispatchQueue.main.async { state.scrollToNow() }
        })
    }
}

/// Every open task at the side of the calendar, to be dragged onto a day and an hour.
struct CalendarTray: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    @Environment(\.theme) private var theme
    @ObservedObject var state: CalendarState

    var body: some View {
        let sections = Days.sections(store.library.tasks, today: store.dayKey), over = state.drag?.target == .later
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(sections) { section in
                    heading(section.title, section.tasks.count)
                    if section.tasks.isEmpty { Text("Nothing for today").text(12).foregroundStyle(theme.mute).padding(.horizontal, 10) }
                    ForEach(section.tasks) { task in
                        TaskChip(task: task, note: task.start.map { Days.time($0, settings.p.clock) }, state: state)
                    }
                }
            }
            .padding(.horizontal, 10).padding(.bottom, 10)
        }
        .scrollIndicators(.never)
        .frame(maxHeight: .infinity)
        .opacity(over ? 0.25 : 1)
        .overlay {
            if over {
                Label("Move to Later", systemImage: "tray.and.arrow.down").text(14, .medium)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.ink.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.horizontal, 8).allowsHitTesting(false)
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(CalendarView.space)) } action: { state.tray = $0 }
    }

    private func heading(_ title: String, _ count: Int) -> some View {
        HStack(spacing: 6) { Text(title); if count > 0 { Text("\(count)").opacity(0.75) } }
            .text(12).foregroundStyle(theme.mute).padding(.horizontal, 10).padding(.top, 10).accessibilityAddTraits(.isHeader)
    }
}

private struct DayColumn: View {
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var theme
    let day: String
    @ObservedObject var state: CalendarState
    @State private var hover: CGPoint?

    var body: some View {
        let tasks = tasks, places = CalendarMath.columns(tasks)
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                // Free time: a plus follows the pointer, a click makes a task there. Days that are over take none.
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { point in
                        guard day >= store.dayKey, let slot = CalendarMath.free(point, geo.size.width, tasks) else { return }
                        state.draft = .init(day: day, start: slot.start, length: slot.length)
                    }
                    .accessibilityHidden(true)
                if day >= store.dayKey, state.drag == nil, state.draft == nil, let hover, let slot = CalendarMath.free(hover, geo.size.width, tasks) {
                    PlusSlot(start: slot.start).frame(width: geo.size.width - 5, height: height(slot.length))
                        .offset(x: 2, y: CalendarMath.y(slot.start) + 1).allowsHitTesting(false)
                }
                ForEach(tasks) { task in
                    let place = places[task.id] ?? (0, 1), width = (geo.size.width - 5) / Double(place.of)
                    let moving = state.drag?.grip == .whole && state.drag?.task.id == task.id
                    TaskBlock(task: task, narrow: width < 62, state: state)
                        .frame(width: max(8, width - 2), height: height(task.minutes))
                        .offset(x: 2 + width * Double(place.column), y: CalendarMath.y(task.start ?? 0) + 1)
                        .opacity(moving ? 0.35 : 1)
                }
                if day == store.dayKey { NowLine() }
                if let draft = state.draft, draft.day == day {
                    DraftBlock(draft: draft, state: state).frame(width: geo.size.width - 5, height: height(draft.length))
                        .offset(x: 2, y: CalendarMath.y(draft.start) + 1)
                }
                // Where the task would land.
                if let drag = state.drag, drag.grip == .whole, case .time(day, let start, let length)? = drag.target {
                    BlockFace(task: drag.task, start: start, length: length)
                        .frame(width: geo.size.width - 5, height: height(length))
                        .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
                        .offset(x: 2, y: CalendarMath.y(start) + 1)
                        .allowsHitTesting(false)
                }
            }
            .onContinuousHover { phase in if case .active(let point) = phase { hover = point } else { hover = nil } }
        }
        .background(alignment: .leading) { Rectangle().fill(theme.line).frame(width: 1) }
        .background(day == store.dayKey ? theme.ink.opacity(0.03) : .clear)
        .accessibilityElement(children: .contain).accessibilityLabel(Days.title(day, today: store.dayKey))
        .accessibilityAction(named: "Add a task at 9:00") { if day >= store.dayKey { state.draft = .init(day: day, start: 540, length: TaskItem.usualLength) } }
    }

    private func height(_ minutes: Int) -> Double { max(CalendarMath.y(minutes) - 2, CalendarMath.lowest) }

    /// With a time on this day. One that is being stretched already has its new size.
    private var tasks: [TaskItem] {
        store.library.tasks.filter { $0.day == day && $0.start != nil && !$0.later }.map { task in
            guard let drag = state.drag, drag.grip != .whole, drag.task.id == task.id, case .time(_, let start, let length)? = drag.target else { return task }
            var task = task
            task.start = start; task.length = length
            return task
        }
    }
}

/// Shows where a click would put a new task.
private struct PlusSlot: View {
    @EnvironmentObject var settings: Settings
    @Environment(\.theme) private var theme
    let start: Int
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
            Text(Days.time(start, settings.p.clock)).text(11).monospacedDigit().lineLimit(1)
        }
        .foregroundStyle(theme.ink.opacity(0.8))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(theme.ink.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        .accessibilityHidden(true)
    }
}

/// The new task while its name is typed.
private struct DraftBlock: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    @Environment(\.theme) private var theme
    let draft: CalendarState.Draft
    let state: CalendarState

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("New task").text(12, .medium).lineLimit(1)
            Text(Days.time(draft.start, settings.p.clock)).text(11).monospacedDigit().opacity(0.8)
        }
        .foregroundStyle(theme.ink).padding(.leading, 8).padding(.top, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            shape.fill(theme.glass ? .white : Color(hex: 0x333336)).overlay(shape.strokeBorder(theme.ink.opacity(0.6), lineWidth: 1))
        }
        .popover(isPresented: Binding(get: { state.draft == draft }, set: { if !$0, state.draft == draft { state.draft = nil } }), arrowEdge: .trailing) {
            TitleEditor(text: "", prompt: "New task") { text in
                if let text { withAnimation(.smooth(duration: 0.2)) { _ = store.addTask(text, on: .day(draft.day), start: draft.start, length: draft.length) } }
                if state.draft == draft { state.draft = nil }
            }
        }
        .id(draft.day + String(draft.start))
    }
}

private struct NowLine: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = Days.calendar.dateComponents([.hour, .minute], from: context.date)
            HStack(spacing: 0) {
                Circle().frame(width: 7, height: 7)
                Rectangle().frame(height: 1.5)
            }
            .foregroundStyle(Color(hex: 0xff5a4e))
            .offset(x: -3, y: CalendarMath.y((now.hour ?? 0) * 60 + (now.minute ?? 0)) - 3.5)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The look of a task in the calendar.
private struct BlockFace: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    @Environment(\.theme) private var theme
    let task: TaskItem, start: Int, length: Int
    var narrow = false
    var leaving = false

    var body: some View {
        let color = store.color(of: task), low = CalendarMath.y(length) < 40
        VStack(alignment: .leading, spacing: 1) {
            Text(task.title).text(12, .medium).strikethrough(task.isDone || leaving).lineLimit(low ? 1 : nil)
                .padding(.leading, narrow ? 0 : 17)
            if !low {
                ViewThatFits(in: .horizontal) {
                    Text(Days.span(start, length, settings.p.clock)).fixedSize()
                    Text(Days.time(start, settings.p.clock)).lineLimit(1)
                }
                .text(11).monospacedDigit().opacity(0.8).layoutPriority(1)
            }
        }
        .foregroundStyle(theme.ink)
        .padding(.leading, 8).padding(.trailing, 4).padding(.top, low ? 3 : 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack(alignment: .leading) {
                theme.glass ? Color.white : Color(hex: 0x161617)
                color.opacity(theme.glass ? 0.34 : 0.45)
                color.frame(width: 3)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(alignment: .topLeading) { if !narrow { TaskBox(on: task.isDone || leaving).padding(.leading, 8).padding(.top, low ? 5 : 6) } }
    }
}

private struct TaskBox: View {
    @Environment(\.theme) private var theme
    let on: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(theme.ink.opacity(0.75), lineWidth: 1.2)
            .overlay { if on { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)) } }
            .frame(width: 12, height: 12)
    }
}

private struct TaskBlock: View {
    @EnvironmentObject var model: PanelModel
    @EnvironmentObject var settings: Settings
    let task: TaskItem
    /// No room for the box: the menu completes the task then.
    let narrow: Bool
    let state: CalendarState

    var body: some View {
        BlockFace(task: task, start: task.start ?? 0, length: task.minutes, narrow: narrow, leaving: model.leaving.contains(task.id))
            .contentShape(Rectangle())
            .modifier(CalendarGrip(task: task, grip: .whole, state: state))
            .overlay(alignment: .top) { handle(.top) }
            .overlay(alignment: .bottom) { handle(.bottom) }
            .modifier(TaskTouch(task: task, box: !narrow))
            .opacity(task.isDone ? 0.5 : 1)
            .help(task.title + "\n" + Days.span(task.start ?? 0, task.minutes, settings.p.clock))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(task.title), \(Days.span(task.start ?? 0, task.minutes, settings.p.clock))")
    }

    @ViewBuilder private func handle(_ grip: CalendarState.Grip) -> some View {
        if !task.isDone {
            Color.clear.frame(height: 6).contentShape(Rectangle())
                .modifier(ResizePointer(top: grip == .top))
                .modifier(CalendarGrip(task: task, grip: grip, state: state))
                .accessibilityHidden(true)
        }
    }
}

/// A task without a time: one line.
private struct TaskChip: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    @Environment(\.theme) private var theme
    let task: TaskItem
    var note: String?
    @ObservedObject var state: CalendarState

    var body: some View {
        ChipFace(task: task, note: note, leaving: model.leaving.contains(task.id))
            .contentShape(Rectangle())
            .modifier(CalendarGrip(task: task, grip: .whole, state: state))
            .modifier(TaskTouch(task: task))
            .opacity(state.drag?.task.id == task.id ? 0.35 : 1)
            .help(task.title)
            .accessibilityElement(children: .contain).accessibilityLabel(task.title)
    }
}

private struct ChipFace: View {
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var theme
    let task: TaskItem
    var note: String?
    var leaving = false

    var body: some View {
        HStack(spacing: 5) {
            TaskBox(on: leaving)
            Text(task.title).text(12, .medium).strikethrough(leaving).lineLimit(1)
            Spacer(minLength: 0)
            if let note { Text(note).text(11).monospacedDigit().opacity(0.75).fixedSize() }
        }
        .foregroundStyle(theme.ink)
        .padding(.leading, 8).padding(.trailing, 6).frame(height: 24)
        .background {
            ZStack(alignment: .leading) {
                theme.glass ? Color.white : Color(hex: 0x161617)
                store.color(of: task).opacity(theme.glass ? 0.34 : 0.45)
                store.color(of: task).frame(width: 3)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// Follows the pointer while the task is over a place without hours.
struct FloatingLabel: View {
    @ObservedObject var state: CalendarState
    @ObservedObject var pointer: CalendarState.Pointer
    var body: some View {
        if let drag = state.drag, drag.grip == .whole {
            switch drag.target {
            case .time: EmptyView()
            default:
                ChipFace(task: drag.task).frame(width: 130)
                    .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
                    .offset(x: pointer.at.x - 20, y: pointer.at.y - 12)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

// MARK: Hands on

/// Drags a task, or one end of it.
private struct CalendarGrip: ViewModifier {
    let task: TaskItem, grip: CalendarState.Grip
    let state: CalendarState
    @GestureState private var active = false

    func body(content: Content) -> some View {
        content
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named(CalendarView.space))
                .updating($active) { _, active, _ in active = true }
                .onChanged { state.move(task, grip, from: $0.startLocation, to: $0.location) }
                .onEnded { _ in state.end(save: true) }, including: task.isDone ? .subviews : .all)
            // Also comes when the system takes the drag away. After a normal end there is nothing left to do.
            .onChange(of: active) { _, now in if !now { state.end(save: false) } }
    }
}

/// The box that completes the task, the menu, and a double click to rename.
private struct TaskTouch: ViewModifier {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: PanelModel
    let task: TaskItem
    var box = true

    func body(content: Content) -> some View {
        content
            .onTapGesture(count: 2) { model.editing = task.id }
            .overlay(alignment: .topLeading) {
                if box { Button {
                    if task.isDone { store.updateTask(task.id) { $0.doneAt = nil } } else { model.complete(task) }
                } label: { Color.clear.frame(width: 24, height: 20).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(task.isDone ? "Reopen: \(task.title)" : "Complete: \(task.title)") }
            }
            .contextMenu {
                if !task.isDone { Button("Complete") { model.complete(task) } }
                TaskMenu(task: task)
            }
            .popover(isPresented: Binding(get: { model.editing == task.id }, set: { if !$0, model.editing == task.id { model.editing = nil } })) {
                TitleEditor(text: task.title) { text in
                    if let text { store.updateTask(task.id) { $0.title = text } }
                    if model.editing == task.id { model.editing = nil }
                }
            }
    }
}

/// Return or a click elsewhere saves, Escape does not.
private struct TitleEditor: View {
    @State var text: String
    var prompt = "Task"
    @Environment(\.theme) private var theme
    let finish: (String?) -> Void
    @State private var ended = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text, axis: .vertical)
            .textFieldStyle(.plain).lineLimit(1...6).font(.system(size: 14)).focused($focused)
            .onSubmit { end(true) }.onExitCommand { end(false) }
            .foregroundStyle(theme.ink).tint(theme.ink).accessibilityLabel(prompt)
            // The system's own prompt is too dark to read here.
            .overlay(alignment: .leading) { if text.isEmpty { Text(prompt).font(.system(size: 14)).foregroundStyle(theme.mute).allowsHitTesting(false).accessibilityHidden(true) } }
            .padding(14).frame(width: 260)
            // Reaches into the arrow too.
            .background(theme.pop.padding(-60))
            .preferredColorScheme(theme.glass ? .light : .dark)
            .onAppear { DispatchQueue.main.async { focused = true } }
            .onDisappear { end(true) }
    }
    private func end(_ save: Bool) {
        guard !ended else { return }
        ended = true
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        finish(save && !value.isEmpty ? value : nil)
    }
}

private struct ResizePointer: ViewModifier {
    let top: Bool
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) { content.pointerStyle(.frameResize(position: top ? .top : .bottom)) }
        else { content.onHover { ($0 ? NSCursor.resizeUpDown : .arrow).set() } }
    }
}

/// SwiftUI on macOS 14 cannot scroll to a point, the scroll view under it can.
private struct ScrollFinder: NSViewRepresentable {
    let found: (NSScrollView) -> Void
    final class Probe: NSView {
        var found: (NSScrollView) -> Void = { _ in }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in if let scroll = self?.enclosingScrollView { self?.found(scroll) } }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Probe { let view = Probe(); view.found = found; return view }
    func updateNSView(_ view: Probe, context: Context) { view.found = found }
}
