import SwiftUI

struct LimitWindow: Equatable {
    var used: Double
    var resets: Date?
    /// Once the reset time has passed the window starts over.
    func left(at now: Date) -> Int {
        if let resets, resets <= now { return 100 }
        return Int((100 - min(100, max(0, used))).rounded())
    }
}

struct ServiceLimits: Equatable {
    var fiveHour: LimitWindow?
    var week: LimitWindow?
    var updated: Date
}

/// Reads usage limits from files other tools already keep on this Mac. No sign-in, no network.
@MainActor
final class Limits: ObservableObject {
    static let shared = Limits()

    @Published private(set) var claude: ServiceLimits?
    @Published private(set) var chatgpt: ServiceLimits?
    private var reading = false

    func refresh() {
        guard !reading else { return }
        reading = true
        Task.detached(priority: .utility) {
            let claude = ClaudeStatus.read()
            let chatgpt = CodexLog.read()
            await MainActor.run {
                if self.claude != claude { self.claude = claude }
                if self.chatgpt != chatgpt { self.chatgpt = chatgpt }
                self.reading = false
            }
        }
    }
}

/// Codex writes the ChatGPT plan's limits into its session logs after every reply.
enum CodexLog {
    static func read() -> ServiceLimits? {
        let root = Place.home.appendingPathComponent(".codex/sessions")
        var best: ServiceLimits?
        for file in newest(in: root, count: 6) {
            guard let found = parse(tail(of: file)) else { continue }
            if best == nil || found.updated > best!.updated { best = found }
        }
        return best
    }

    /// Folders are year/month/day, so only the latest few days need a look.
    private static func newest(in root: URL, count: Int) -> [URL] {
        let fm = FileManager.default
        func children(_ url: URL) -> [URL] {
            ((try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
        }
        var files: [URL] = []
        var days = 0
        search: for year in children(root) {
            for month in children(year) {
                for day in children(month) {
                    files += children(day).filter { $0.pathExtension == "jsonl" }
                    days += 1
                    if days >= 7 { break search }
                }
            }
        }
        func modified(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        }
        return Array(files.map { ($0, modified($0)) }.sorted { $0.1 > $1.1 }.prefix(count).map(\.0))
    }

    private static func tail(of file: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return "" }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > 400_000 ? size - 400_000 : 0)
        return String(decoding: (try? handle.readToEnd()) ?? Data(), as: UTF8.self)
    }

    static func parse(_ text: String) -> ServiceLimits? {
        for line in text.split(separator: "\n").reversed() where line.contains("\"rate_limits\":{") {
            guard let root = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                  let payload = root["payload"] as? [String: Any],
                  let limits = payload["rate_limits"] as? [String: Any],
                  (limits["limit_id"] as? String ?? "codex") == "codex" else { continue }
            var result = ServiceLimits(updated: date(root["timestamp"]) ?? .distantPast)
            for key in ["primary", "secondary"] {
                guard let window = limits[key] as? [String: Any],
                      let used = (window["used_percent"] as? NSNumber)?.doubleValue else { continue }
                let resets = (window["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                let minutes = (window["window_minutes"] as? NSNumber)?.intValue ?? (key == "primary" ? 300 : 10080)
                if minutes <= 1440 { result.fiveHour = LimitWindow(used: used, resets: resets) }
                else { result.week = LimitWindow(used: used, resets: resets) }
            }
            if result.fiveHour != nil || result.week != nil { return result }
        }
        return nil
    }

    private static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
}

/// Claude Code hands its limits to the status line command. This app can be that command:
/// it keeps only the limits and prints them back as the status line.
enum ClaudeStatus {
    static let flag = "--claude-status"
    private static let file = Place.folder.appendingPathComponent("claude-limits.json")
    private static let settings = Place.home.appendingPathComponent(".claude/settings.json")

    static func read() -> ServiceLimits? {
        guard let data = try? Data(contentsOf: file),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let updated = (root["updated"] as? NSNumber)?.doubleValue else { return nil }
        let five = window(root["five_hour"]), week = window(root["seven_day"])
        guard five != nil || week != nil else { return nil }
        return ServiceLimits(fiveHour: five, week: week, updated: Date(timeIntervalSince1970: updated))
    }

    private static func window(_ value: Any?) -> LimitWindow? {
        guard let dict = value as? [String: Any],
              let used = (dict["used_percentage"] as? NSNumber)?.doubleValue else { return nil }
        return LimitWindow(used: used, resets: (dict["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) })
    }

    /// Runs when Claude Code starts the app as its status line command.
    static func runAsStatusLine() {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let root = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any],
              let limits = root["rate_limits"] as? [String: Any] else { return }
        // Claude Code drops a window after it resets, so keep the last known other one.
        var saved = (try? Data(contentsOf: file)).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } ?? [:]
        for key in ["five_hour", "seven_day"] { if let value = limits[key] { saved[key] = value } }
        saved["updated"] = Date().timeIntervalSince1970
        if let data = try? JSONSerialization.data(withJSONObject: saved) { try? data.write(to: file, options: .atomic) }
        var parts: [String] = []
        if let w = window(limits["five_hour"]) { parts.append("5 hours: \(w.left(at: Date()))% left") }
        if let w = window(limits["seven_day"]) { parts.append("week: \(w.left(at: Date()))% left") }
        print(parts.joined(separator: ", "))
    }

    enum Connection: Equatable { case off, on, otherStatusLine, unreadable }

    static var command: String { "'" + (Bundle.main.executablePath ?? "").replacingOccurrences(of: "'", with: "'\\''") + "' " + flag }

    private static func load() -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: settings.path) else { return [:] }
        guard let data = try? Data(contentsOf: settings) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func connection() -> Connection {
        guard let root = load() else { return .unreadable }
        guard let line = root["statusLine"] else { return .off }
        let current = (line as? [String: Any])?["command"] as? String ?? ""
        return current.hasSuffix(flag) ? .on : .otherStatusLine
    }

    /// Only called from the button in Settings.
    static func connect() throws {
        guard connection() != .otherStatusLine, var root = load() else { return }
        root["statusLine"] = ["type": "command", "command": command]
        try write(root)
    }

    static func disconnect() throws {
        guard connection() == .on, var root = load() else { return }
        root["statusLine"] = nil
        try write(root)
    }

    /// Keeps the path right after the app was moved.
    static func repairPath() {
        guard connection() == .on, let line = load()?["statusLine"] as? [String: Any],
              line["command"] as? String != command else { return }
        try? connect()
    }

    private static func write(_ root: [String: Any]) throws {
        let folder = settings.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: settings.path) {
            let backup = folder.appendingPathComponent("settings.before-tasks-and-ideas.json")
            if !FileManager.default.fileExists(atPath: backup.path) {
                try FileManager.default.copyItem(at: settings, to: backup)
            }
        }
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        // Write through a link if settings.json is one.
        try data.write(to: settings.resolvingSymlinksInPath(), options: .atomic)
    }
}
