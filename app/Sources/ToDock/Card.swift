import SwiftUI

/// The picture on top: clock, date and limits.
struct Card: View {
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var limits: Limits
    @EnvironmentObject var model: PanelModel
    var tall = false

    static func time(_ date: Date, _ style: ClockStyle) -> String {
        let f = DateFormatter()
        switch style {
        case .system: f.timeStyle = .short; f.dateStyle = .none
        case .h24: f.locale = Locale(identifier: "en_GB"); f.dateFormat = "HH:mm"
        case .h12: f.locale = Locale(identifier: "en_US"); f.dateFormat = "h:mm"
        }
        // AM and PM do not fit next to digits this large.
        return f.string(from: date).components(separatedBy: CharacterSet(charactersIn: "0123456789:.").inverted).joined()
    }

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "EEEE, MMMM d"
        return f
    }()

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            ZStack(alignment: .topLeading) {
                LandscapeView(phase: Phase.at(now, settings.p.landscape))
                VStack(alignment: .leading, spacing: tall ? 8 : 0) {
                    Text(Self.time(now, settings.p.clock))
                        .font(.system(size: tall ? 88 : 58, weight: .light))
                        .monospacedDigit()
                        .kerning(tall ? -3 : -1.8)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.leading, -3)
                        .frame(height: tall ? 84 : 58)
                    if !tall { Spacer(minLength: 0) }
                    if settings.p.showDate { Text(Self.day.string(from: now)).text(15) }
                    if tall { Spacer(minLength: 0) }
                }
                .padding(.trailing, tall ? 0 : 130)
                .padding(tall ? EdgeInsets(top: 20, leading: 22, bottom: 20, trailing: 22)
                              : EdgeInsets(top: 12, leading: 18, bottom: 15, trailing: 0))
                rings(now)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: tall ? .bottomTrailing : .topTrailing)
                    .padding(tall ? 18 : 12)
            }
            .foregroundStyle(.white)
        }
    }

    @ViewBuilder private func rings(_ now: Date) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if settings.p.showClaude { ring("Claude", limits.claude, Color(hex: 0xff9466), now) }
            if settings.p.showChatGPT { ring("ChatGPT", limits.chatgpt, Color(hex: 0x8fe3c4), now) }
        }
    }

    private static let weekLine = StrokeStyle(lineWidth: 2.2, lineCap: .round)

    private func ring(_ name: String, _ data: ServiceLimits?, _ color: Color, _ now: Date) -> some View {
        let five = data?.fiveHour?.left(at: now), week = data?.week?.left(at: now)
        return Button { withAnimation(.snappy(duration: 0.22)) { model.showLimits.toggle() } } label: {
            VStack(spacing: 5) {
                ZStack {
                    Circle().fill(Color(hex: 0x080f1f, 0.65)).padding(6.5)
                    Circle().stroke(.white.opacity(0.18), lineWidth: 4.5).padding(6.5)
                    Circle().trim(from: 0, to: Double(five ?? 0) / 100)
                        .stroke(color, style: .init(lineWidth: 4.5, lineCap: .round))
                        .rotationEffect(.degrees(-90)).padding(6.5)
                    if settings.p.showWeekly {
                        WeekArc(part: 1).stroke(.white.opacity(0.16), style: Self.weekLine)
                        WeekArc(part: Double(week ?? 0) / 100).stroke(color.opacity(0.8), style: Self.weekLine)
                    }
                    Text(five.map { "\($0)%" } ?? "–").font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                }
                .frame(width: 56, height: 56)
                .animation(.smooth, value: data)
                Text(name).font(.system(size: 12, weight: .medium)).fixedSize()
                if settings.p.showReset, let five = data?.fiveHour, let resets = five.resets { ResetLine(resets: resets, color: color, now: now) }
            }
            .frame(width: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .contextMenu {
            Button("Hide \(name) limits") {
                withAnimation(.smooth(duration: 0.3)) { if name == "Claude" { settings.p.showClaude = false } else { settings.p.showChatGPT = false } }
                model.showLimits = false
                model.say("Hidden. Settings brings it back")
            }
        }
        .accessibilityLabel(five.map { "\(name): \($0)% of the 5-hour limit left" + (week.map { ", \($0)% of the weekly limit left" } ?? "") }
                            ?? "\(name): limits not available")
    }
}

/// The week as seven soft dashes, one per day's share, filled clockwise.
private struct WeekArc: Shape {
    var part: Double
    var animatableData: Double { get { part } set { part = newValue } }
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius = min(rect.width, rect.height) / 2 - 1.1, gap = 0.17
        for i in 0..<7 {
            let start = (Double(i) + gap) / 7, end = min((Double(i) + 1 - gap) / 7, part)
            guard end > start else { break }
            path.move(to: CGPoint(x: rect.midX + radius * cos(start * 2 * .pi - .pi / 2), y: rect.midY + radius * sin(start * 2 * .pi - .pi / 2)))
            path.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: radius, startAngle: .radians(start * 2 * .pi - .pi / 2),
                        endAngle: .radians(end * 2 * .pi - .pi / 2), clockwise: false)
        }
        return path
    }
}

/// Fills up as the 5-hour limit gets closer to starting over, with the time that is left.
private struct ResetLine: View {
    let resets: Date, color: Color, now: Date

    private var left: Double { max(0, resets.timeIntervalSince(now)) }
    private var label: String {
        let minutes = Int((left / 60).rounded(.up))
        if minutes == 0 { return "full" }
        return minutes < 60 ? "\(minutes)m" : minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }
    var body: some View {
        VStack(spacing: 3) {
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22))
                Capsule().fill(color).frame(width: max(3, 40 * (1 - min(1, left / 18000))))
            }
            .frame(width: 40, height: 3)
            Text(label).font(.system(size: 11)).monospacedDigit().fixedSize().opacity(0.9)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(left > 0 ? "resets in \(label)" : "limit is full again")
    }
}

/// Both limits of each service, with reset times.
struct LimitsPop: View {
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var limits: Limits
    @EnvironmentObject var model: PanelModel
    @Environment(\.theme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 0) {
                    Text("Left").frame(maxWidth: .infinity, alignment: .leading)
                    Text("5 hours").frame(width: 86, alignment: .leading)
                    Text("Week").frame(width: 78, alignment: .leading)
                }
                .font(.system(size: 13)).foregroundStyle(theme.mute)
                if settings.p.showClaude { row("Claude", limits.claude, Color(hex: 0xff9466), context.date) }
                if settings.p.showChatGPT { row("ChatGPT", limits.chatgpt, Color(hex: 0x4cc79c), context.date) }
            }
            .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 8))
        }
        .foregroundStyle(theme.ink)
        .background(theme.pop, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(theme.glass ? 0.25 : 0.6), radius: 22, y: 12)
    }

    @ViewBuilder private func row(_ name: String, _ data: ServiceLimits?, _ color: Color, _ now: Date) -> some View {
        HStack(alignment: .top, spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(name).fontWeight(.medium)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let data {
                cell(data.fiveHour, now).frame(width: 86, alignment: .leading)
                cell(data.week, now).frame(width: 78, alignment: .leading)
            } else {
                Button("Set up") { model.openSettings(.limits) }
                    .buttonStyle(.plain).underline().frame(width: 164, alignment: .leading)
            }
        }
        .font(.system(size: 14))
    }

    private func cell(_ window: LimitWindow?, _ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(window.map { "\($0.left(at: now))%" } ?? "–").monospacedDigit()
            Text(until(window, now)).font(.system(size: 12.5)).foregroundStyle(theme.mute)
        }
    }

    private func until(_ window: LimitWindow?, _ now: Date) -> String {
        guard let resets = window?.resets else { return " " }
        if resets <= now { return "just reset" }
        if resets.timeIntervalSince(now) < 86400 {
            let f = DateFormatter()
            f.locale = Locale(identifier: settings.p.clock == .h12 ? "en_US" : "en_GB")
            if settings.p.clock == .system { f.locale = .current; f.timeStyle = .short } else { f.dateFormat = settings.p.clock == .h12 ? "h:mm a" : "HH:mm" }
            return "until " + f.string(from: resets)
        }
        if resets.timeIntervalSince(now) > 5.5 * 86400 {
            return "until " + resets.formatted(.dateTime.month(.abbreviated).day().locale(Locale(identifier: "en_US")))
        }
        return "until " + resets.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "en_US")))
    }
}
