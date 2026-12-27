import AppKit
import Sparkle

/// Updates through Sparkle: checked once a day, downloaded quietly, installed while nobody is looking.
/// Only a published copy carries the feed and the key; any other copy has no updates.
@MainActor
final class Updater: NSObject, ObservableObject, @MainActor SPUUpdaterDelegate, @MainActor SPUStandardUserDriverDelegate {
    static let shared = Updater()
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    enum State: Equatable {
        case idle, checking, latest, downloading(String), ready(String)
        /// Sparkle has to ask the person something, for example for an administrator's password.
        case waiting(String)
        case failed
    }

    @Published private(set) var state = State.idle
    @Published var automatic = false { didSet { controller?.updater.automaticallyChecksForUpdates = automatic } }
    /// True while restarting would interrupt nothing; set by the app.
    var quiet: () -> Bool = { false }

    var pending: String? { switch state { case .ready(let v), .waiting(let v): v; default: nil } }
    var isAvailable: Bool { controller != nil }
    private var controller: SPUStandardUpdaterController?
    private var restart: (() -> Void)?
    private var manual = false, nothingNew = false
    private var idleTimer: Timer?

    func start() {
        guard Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else { return }
        let made = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
        automatic = made.updater.automaticallyChecksForUpdates
        controller = made
        idleTimer = Timer.scheduledTimer(withTimeInterval: Place.isTest ? 1 : 60, repeats: true) { _ in
            MainActor.assumeIsolated { Updater.shared.installWhenQuiet() }
        }
        if Place.isTest { check() }
    }

    func check() {
        guard let controller else { return }
        if case .waiting = state {
            NSApp.activate(ignoringOtherApps: true)
            controller.checkForUpdates(nil)
            return
        }
        guard restart == nil, !controller.updater.sessionInProgress else { return }
        manual = true
        state = .checking
        controller.updater.checkForUpdatesInBackground()
    }

    func install() {
        guard let restart else { return check() }
        self.restart = nil
        restart()
    }

    /// Nobody at the keyboard for ten minutes and nothing open: restarting goes unnoticed.
    private func installWhenQuiet() {
        guard restart != nil, automatic || Place.isTest, quiet() else { return }
        let any = CGEventType(rawValue: ~0)!
        if Place.isTest || CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any) > 600 { install() }
    }

    // MARK: Sparkle

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) { nothingNew = true }
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) { state = .downloading(item.displayVersionString) }
    func userDidCancelDownload(_ updater: SPUUpdater) { state = .idle }

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock install: @escaping () -> Void) -> Bool {
        // Sparkle keeps this going until the block is called or the app quits.
        restart = install
        state = .ready(item.displayVersionString)
        return true
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        if restart == nil { state = manual && nothingNew ? .latest : manual && error != nil ? .failed : .idle }
        manual = false
        nothingNew = false
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool { false }
    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state shown: SPUUserUpdateState) {
        if !handleShowingUpdate { state = .waiting(update.displayVersionString) }
    }
}
