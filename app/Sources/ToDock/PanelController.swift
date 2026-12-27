import SwiftUI
import Combine

/// Borderless window that takes typing without pulling the person out of their app.
final class FloatingPanel: NSPanel {
    var acceptsKeys = true
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        isFloatingPanel = true
        hidesOnDeactivate = false
        isMovable = false
        animationBehavior = .none
        isReleasedWhenClosed = false
    }
    override var canBecomeKey: Bool { acceptsKeys }
    override var canBecomeMain: Bool { false }
    /// macOS would push the window below the menu bar or off the edge.
    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }
}

final class PanelHost<Content: View>: NSHostingView<Content> {
    var entered: () -> Void = {}
    var exited: () -> Void = {}

    required init(rootView: Content) {
        super.init(rootView: rootView)
        sizingOptions = []
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: Relay(self)))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var safeAreaInsets: NSEdgeInsets { NSEdgeInsets() }

    /// Separate owner, so SwiftUI's own hover tracking stays untouched.
    private lazy var relay: Relay? = nil
    private final class Relay: NSResponder {
        weak var host: PanelHost?
        init(_ host: PanelHost) { self.host = host; super.init(); host.relay = self }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
        override func mouseEntered(with event: NSEvent) { host?.entered() }
        override func mouseExited(with event: NSEvent) { host?.exited() }
    }
}

@MainActor
final class PanelController {
    let model = PanelModel()
    private let window = FloatingPanel()
    private let settings = Settings.shared
    private var bag: Set<AnyCancellable> = []
    private var monitors: [Any] = []
    private var settle: Task<Void, Never>?
    private var hoverWait: Task<Void, Never>?
    private var screen: NSScreen?

    init() {
        let host = PanelHost(rootView: AnyView(PanelRoot()
            .environmentObject(model).environmentObject(settings)
            .environmentObject(Store.shared).environmentObject(Limits.shared).environmentObject(Player.shared)))
        host.entered = { [weak self] in self?.pointerEntered() }
        host.exited = { [weak self] in self?.pointerLeft() }
        window.contentView = host
        window.title = "ToDock"
        model.show = { [weak self] in self?.show(takeKeys: true) }
        model.hide = { [weak self] in self?.hide() }

        settings.$p.removeDuplicates().dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in self?.place() }.store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.place() }.store(in: &bag)
        // A click in any other app.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.clickedElsewhere() }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.key(event) ?? event }
        }) { monitors.append(m) }
        place()
        window.orderFrontRegardless()
    }

    // MARK: Opening and hiding

    func toggle() { model.isOpen ? hide() : show(takeKeys: true) }

    func show(takeKeys: Bool) {
        hoverWait?.cancel()
        settle?.cancel()
        Limits.shared.refresh()
        Store.shared.removeDone(olderThan: settings.p.removeDoneAfter)
        window.acceptsKeys = true
        if !model.isOpen {
            screen = pick()
            place(expanded: true)
            window.contentView?.layoutSubtreeIfNeeded()
            model.isOpen = true
            model.tabHover = false
        }
        if takeKeys { window.makeKeyAndOrderFront(nil) } else { window.orderFrontRegardless() }
    }

    func hide() {
        guard model.isOpen else { return }
        hoverWait?.cancel()
        window.endEditing(for: nil)
        model.adding = false
        model.draft = ""
        model.editing = nil
        model.topicEditor = nil
        model.showLimits = false
        model.isOpen = false
        // Give the keyboard back to whatever the person was using.
        window.acceptsKeys = false
        if window.isKeyWindow { window.orderOut(nil); window.orderFrontRegardless() }
        settle?.cancel()
        settle = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(620))
            if !Task.isCancelled { self?.place() }
        }
    }

    /// Small nod of the plate when something was added while the panel is away.
    func nudge() {
        guard !model.isOpen else { return }
        model.tabHover = true
        Task { try? await Task.sleep(for: .milliseconds(500)); if !pointerInside { model.tabHover = false } }
    }

    private var pointerInside: Bool { window.frame.contains(NSEvent.mouseLocation) }

    private func pointerEntered() {
        hoverWait?.cancel()
        guard !model.isOpen else { return }
        model.tabHover = true
        guard settings.p.openOn == .hover else { return }
        hoverWait = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(140))
            if !Task.isCancelled { self?.show(takeKeys: false) }
        }
    }

    private func pointerLeft() {
        hoverWait?.cancel()
        model.tabHover = false
        guard model.isOpen, settings.p.hideWhen == .pointerLeaves else { return }
        hoverWait = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled, let self, !self.pointerInside, !self.model.isBusy, self.model.dragging == nil else { return }
            self.hide()
        }
    }

    private func clickedElsewhere() {
        guard model.isOpen, settings.p.hideWhen != .never, model.topicEditor == nil else { return }
        hide()
    }

    private func key(_ event: NSEvent) -> NSEvent? {
        guard event.window === window else { return event }
        let command = event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command)
        let typing = model.adding || model.editing != nil || model.topicEditor != nil
        switch event.keyCode {
        case 53:
            // An open field ends itself first.
            withAnimation(.snappy(duration: 0.2)) { if !model.escape() { hide() } }
            return nil
        case 6 where command && !typing:
            withAnimation(.smooth(duration: 0.3)) { model.undo() }
            return nil
        case 45 where command:
            model.adding = true
            return nil
        default: return event
        }
    }

    // MARK: Placing

    private func pick() -> NSScreen? {
        if settings.p.followPointer {
            return NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.screens.first
        }
        return NSScreen.screens.first
    }

    func place(expanded: Bool? = nil) {
        let p = settings.p, open = expanded ?? model.isOpen
        if screen == nil || !NSScreen.screens.contains(screen!) || !open { screen = pick() }
        guard let area = screen?.visibleFrame else { return }
        window.collectionBehavior = p.overFullScreen ? [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
                                                     : [.canJoinAllSpaces, .stationary, .ignoresCycle]

        var layout = PanelLayout()
        layout.style = p.style
        layout.edge = p.style == .island ? .top : p.side == .left ? .leading : .trailing
        let full: CGSize, tab: CGSize
        switch p.style {
        case .island:
            layout.size = CGSize(width: min(p.showCard ? 820 : 520, area.width - 80), height: min(p.showPlayer ? 480 : 430, area.height - 60))
            full = CGSize(width: layout.size.width + 2 * Metrics.ear, height: layout.size.height)
            tab = CGSize(width: Metrics.tab.height + 40, height: Metrics.tab.width + 12)
        case .edge:
            layout.size = CGSize(width: 384, height: min(p.panelHeight, area.height - 60))
            full = CGSize(width: 384, height: layout.size.height + 2 * Metrics.ear)
            tab = CGSize(width: Metrics.tab.width + 12, height: Metrics.tab.height + 40)
        case .glass:
            layout.size = CGSize(width: 360, height: min(p.panelHeight, area.height - 30))
            full = CGSize(width: 360 + Metrics.glassGap + 40, height: layout.size.height + 24)
            tab = CGSize(width: Metrics.tab.width + 16, height: Metrics.tab.height + 40)
        }
        if model.layout != layout { model.layout = layout }

        let size = open ? full : tab
        var origin = CGPoint()
        if layout.edge == .top {
            origin = CGPoint(x: area.midX - size.width / 2, y: area.maxY - size.height)
        } else {
            // The plate sits level with the middle of the open panel.
            let slack = max(0, (area.height - full.height) / 2)
            let shift = p.position == .top ? slack : p.position == .bottom ? -slack : 0
            origin = CGPoint(x: layout.edge == .leading ? area.minX : area.maxX - size.width, y: area.midY + shift - size.height / 2)
        }
        window.setFrame(CGRect(origin: origin, size: size).integral, display: true)
    }
}
