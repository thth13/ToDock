import Foundation

/// The same "Now Playing" that the menu bar player shows, whichever app or site plays.
/// Apple has no public interface for this. Since macOS 15.4 only Apple's own programs get an answer,
/// so a small helper runs inside /usr/bin/perl. If a macOS update closes that, the player just stays empty.
@MainActor
final class NowPlaying {
    struct Update: Sendable { var track: Player.Track?; var app = ""; var artID = ""; var art: Data? }

    var changed: (Update) -> Void = { _ in }
    private var process: Process?
    private var wanted = false
    private var failures = 0

    func set(on: Bool) {
        wanted = on
        if on { failures = 0; start() } else { process?.terminate(); process = nil }
    }

    private func start() {
        guard wanted, process == nil, let helper = Bundle.main.path(forResource: "nowplaying", ofType: "dylib") else { return }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = ["-MDynaLoader", "-e", """
        my $l = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
        my $s = DynaLoader::dl_find_symbol($l, "now_playing") or die "symbol";
        DynaLoader::dl_install_xsub("main::now_playing", $s); main::now_playing();
        """, helper]
        p.standardInput = Pipe()   // closes with this app, which ends the helper
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        let lines = Lines()
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            for line in lines.add(data) {
                guard let update = Self.parse(line) else { continue }
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.failures = 0; self?.changed(update) } }
            }
        }
        p.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.process === ended else { return }
                self.process = nil
                self.failures += 1
                self.changed(Update())
                guard self.failures < 5 else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(self.failures * 3)) { MainActor.assumeIsolated { self.start() } }
            } }
        }
        do { try p.run(); process = p } catch { process = nil }
    }

    /// Splits the stream into whole lines. Used only from the pipe's own queue.
    private final class Lines: @unchecked Sendable {
        private var rest = Data()
        func add(_ data: Data) -> [Data] {
            rest.append(data)
            var found: [Data] = []
            while let end = rest.firstIndex(of: 10) { found.append(Data(rest[rest.startIndex..<end])); rest = Data(rest[rest.index(after: end)...]) }
            return found
        }
    }

    nonisolated static func parse(_ line: Data) -> Update? {
        guard let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return nil }
        guard let title = d["title"] as? String, !title.isEmpty else { return Update() }
        func n(_ k: String) -> Double { (d[k] as? NSNumber)?.doubleValue ?? 0 }
        let artist = d["artist"] as? String ?? ""
        return Update(track: .init(id: title + "\n" + artist, title: title, artist: artist, length: n("length"), position: n("position"),
                                   taken: Date(timeIntervalSince1970: n("at")), playing: n("rate") > 0),
                      app: d["app"] as? String ?? "", artID: d["artID"] as? String ?? "",
                      art: (d["art"] as? String).flatMap { Data(base64Encoded: $0) })
    }

    enum Command: Int { case toggle = 2, next = 4, previous = 5 }

    static func send(_ command: Command) {
        typealias Send = @convention(c) (Int, AnyObject?) -> Bool
        guard let lib = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
              let f = dlsym(lib, "MRMediaRemoteSendCommand") else { return }
        _ = unsafeBitCast(f, to: Send.self)(command.rawValue, nil)
    }
}
