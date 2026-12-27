import Combine
import SwiftUI

/// What plays on this Mac, from any app or site, with its buttons.
@MainActor
final class Player: ObservableObject {
    static let shared = Player()

    struct Track: Equatable, Sendable {
        var id = "", title = "", artist = ""
        var length = 0.0, position = 0.0, taken = Date()
        var playing = false
        func position(at now: Date) -> Double { max(0, min(length, position + (playing ? now.timeIntervalSince(taken) : 0))) }
    }

    @Published private(set) var track: Track?
    @Published private(set) var art: NSImage?
    @Published private(set) var app: URL?

    private let system = NowPlaying()
    private var artID = ""
    private var watching: AnyCancellable?

    var appName: String { app?.deletingPathExtension().lastPathComponent ?? "" }

    private init() {
        system.changed = { [weak self] in self?.take($0) }
    }

    /// Follows the switch in Settings from now on.
    func start() {
        guard !Place.isTest else { return }
        watching = Settings.shared.$p.map(\.showPlayer).removeDuplicates().sink { [weak self] on in
            self?.system.set(on: on)
            if !on { self?.take(.init()) }
        }
    }

    func showSample(_ track: Track, art: NSImage?) { self.track = track; self.art = art }

    private func take(_ now: NowPlaying.Update) {
        if track != now.track { track = now.track }
        let url = now.app.isEmpty ? nil : NSWorkspace.shared.urlForApplication(withBundleIdentifier: now.app)
        if app != url { app = url }
        if let data = now.art { art = NSImage(data: data) } else if now.artID != artID { art = nil }
        artID = now.artID
    }

    func playPause() {
        guard var t = track else { openMusic(); return }
        t.position = t.position(at: Date()); t.taken = Date(); t.playing.toggle(); track = t
        NowPlaying.send(.toggle)
    }
    func next() { NowPlaying.send(.next) }
    func previous() { NowPlaying.send(.previous) }

    func openSource() {
        if let app { NSWorkspace.shared.openApplication(at: app, configuration: .init()) }
    }
    private func openMusic() {
        let find = NSWorkspace.shared.urlForApplication(withBundleIdentifier:)
        if let url = find("com.spotify.client") ?? find("com.apple.Music") { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
    }
}

/// One quiet row: cover, title, three buttons. The cover also colours the background.
struct PlayerView: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var settings: Settings
    @Environment(\.theme) private var theme

    private var lit: Bool { player.track != nil && player.art != nil }
    private var ink: Color { lit ? .white : theme.ink }

    var body: some View {
        HStack(spacing: 11) {
            cover
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Text(subtitle).font(.system(size: 12.5)).foregroundStyle(lit ? .white.opacity(0.75) : theme.mute).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { player.openSource() }
            controls
        }
        .foregroundStyle(ink)
        .padding(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
        .frame(height: 60)
        .background { background }
        .overlay(alignment: .bottom) { progress }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .animation(.smooth(duration: 0.4), value: player.track?.id)
        .animation(.smooth(duration: 0.4), value: player.art)
        .contextMenu {
            if player.app != nil { Button("Open \(player.appName)") { player.openSource() } }
            Button("Hide the player") {
                withAnimation(.smooth(duration: 0.3)) { settings.p.showPlayer = false }
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Player")
    }

    private var title: String { player.track?.title ?? "Nothing playing" }
    private var subtitle: String {
        guard let t = player.track else { return "Music and video from any app" }
        return t.artist.isEmpty ? player.appName : t.artist
    }

    private var cover: some View {
        ZStack {
            if let art = player.art, player.track != nil {
                Image(nsImage: art).resizable().scaledToFill()
            } else {
                (theme.glass ? Color.black.opacity(0.08) : Color(hex: 0x2a2a2d))
                Image(systemName: "music.note").font(.system(size: 16, weight: .medium)).foregroundStyle(theme.mute)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .accessibilityHidden(true)
    }

    private var controls: some View {
        HStack(spacing: 0) {
            if player.track != nil { button("backward.fill", 12, "Previous track", player.previous) }
            button(player.track?.playing == true ? "pause.fill" : "play.fill", 17, player.track?.playing == true ? "Pause" : "Play", player.playPause)
            if player.track != nil { button("forward.fill", 12, "Next track", player.next) }
        }
    }
    private func button(_ icon: String, _ size: Double, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size)).contentTransition(.symbolEffect(.replace))
                .frame(width: 34, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(Pressable(scale: 0.86)).accessibilityLabel(label)
    }

    @ViewBuilder private var background: some View {
        if lit, let art = player.art {
            Image(nsImage: art).resizable().scaledToFill()
                .blur(radius: 26, opaque: true).saturation(1.35)
                .overlay(Color.black.opacity(0.42))
        } else if theme.glass { Frost(radius: 20) } else { theme.card }
    }

    @ViewBuilder private var progress: some View {
        if let t = player.track, t.length > 0 {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                GeometryReader { geo in
                    Capsule().fill(ink.opacity(0.2))
                    Capsule().fill(ink.opacity(0.85)).frame(width: max(2, geo.size.width * t.position(at: context.date) / t.length))
                }
            }
            .frame(height: 2).padding(.horizontal, 20).padding(.bottom, 3)
            .accessibilityHidden(true)
        }
    }
}
