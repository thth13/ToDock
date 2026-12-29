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
        // Also sets the level, so a level of its own has to come after this.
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

/// Lies over the plate and feels the pointer. The panel's own window always has its full size, because resizing it
/// on the way made the opening stutter, and while the panel is away it lets everything through.
private final class PlateSensor: NSView {
    var entered: () -> Void = {}, exited: () -> Void = {}, clicked: () -> Void = {}
    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { entered() }
    override func mouseExited(with event: NSEvent) { exited() }
    override func mouseDown(with event: NSEvent) { clicked() }
    // VoiceOver uses the plate itself.
    override func isAccessibilityElement() -> Bool { false }
}

private extension CGSize {
    func extended(_ height: Double) -> CGSize { CGSize(width: width + (height > 0 ? 2 : 0), height: self.height + height) }
}

/// The panel at the edge of the screen, or, with `centered`, the same panel called up in the middle of it.
@MainActor
final class PanelController {
    let model = PanelModel()
    let centered: Bool
    /// Called right before the panel opens.
    var willOpen: () -> Void = {}
    private let window = FloatingPanel()
    private let plate = FloatingPanel()
    private let settings = Settings.shared
    private var bag: Set<AnyCancellable> = []
    private var monitors: [Any] = []
    private var settle: Task<Void, Never>?
    private var hoverWait: Task<Void, Never>?
    private var screen: NSScreen?
    /// Menus reach outside the panel, so the pointer may leave while one is open.
    private var openMenus = 0
    /// False while the pointer that was on the plate when the panel went away is still there: it must not open it again.
    private var armed = true
    private static let margin = 48.0

    init(centered: Bool = false) {
        self.centered = centered
        let host = PanelHost(rootView: AnyView(PanelRoot()
            .environmentObject(model).environmentObject(model.fold).environmentObject(settings)
            .environmentObject(Store.shared).environmentObject(Limits.shared).environmentObject(Player.shared)))
        host.entered = { [weak self] in if self?.model.isOpen == true { self?.hoverWait?.cancel() } }
        host.exited = { [weak self] in if self?.model.isOpen == true { self?.pointerLeft() } }
        window.contentView = host
        window.title = centered ? "ToDock center" : "ToDock"
        if !centered {
            let sensor = PlateSensor(frame: .zero)
            sensor.entered = { [weak self] in self?.pointerEntered() }
            sensor.exited = { [weak self] in if self?.model.isOpen == false { self?.pointerLeft() } }
            sensor.clicked = { [weak self] in self?.show(takeKeys: true) }
            plate.contentView = sensor
            plate.title = "ToDock plate"
            plate.acceptsKeys = false
            plate.setAccessibilityElement(false)
        }
        model.show = { [weak self] in self?.show(takeKeys: true) }
        model.hide = { [weak self] in self?.hide() }
        model.swipe.watch(window)

        settings.$p.removeDuplicates().dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in self?.place() }.store(in: &bag)
        let center = NotificationCenter.default
        center.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.place() }.store(in: &bag)
        center.publisher(for: NSMenu.didBeginTrackingNotification).sink { [weak self] _ in self?.openMenus += 1 }.store(in: &bag)
        center.publisher(for: NSMenu.didEndTrackingNotification).sink { [weak self] _ in self.map { $0.openMenus = max(0, $0.openMenus - 1) } }.store(in: &bag)
        // A click in any other app.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.clickedElsewhere() }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            // Nil means the key was used here and must not reach the field too.
            MainActor.assumeIsolated { guard let self else { return event }; return self.key(event) }
        }) { monitors.append(m) }
        place()
        if !centered { letThrough(true); window.orderFrontRegardless(); plate.orderFrontRegardless() }
    }

    /// Clicks go to the panel while it is open, and to the plate while it is away.
    private func letThrough(_ away: Bool) {
        guard !centered else { return }
        window.ignoresMouseEvents = away
        plate.ignoresMouseEvents = !away
    }

    // MARK: Opening and hiding

    func toggle() { model.isOpen ? hide() : show(takeKeys: true) }

    func show(takeKeys: Bool) {
        hoverWait?.cancel()
        settle?.cancel()
        armed = true
        // After the opening, so that new numbers do not redraw the panel while it moves.
        Task { try? await Task.sleep(for: .milliseconds(600)); Limits.shared.refresh() }
        window.acceptsKeys = true
        // Called up from the keyboard: typing can start right away.
        if takeKeys, !model.isBusy, !model.adding { model.idleField = true; model.adding = true }
        if !model.isOpen {
            Store.shared.removeDone(olderThan: settings.p.removeDoneAfter)
            willOpen()
            screen = pick()
            place()
            letThrough(false)
            if centered { window.orderFrontRegardless() }
            model.isOpen = true
            model.tabHover = false
        }
        if takeKeys { window.makeKeyAndOrderFront(nil) } else { window.orderFrontRegardless() }
    }

    func hide() {
        guard model.isOpen else { return }
        hoverWait?.cancel()
        window.endEditing(for: nil)
        if model.adding { model.adding = false }
        if model.editing != nil { model.editing = nil }
        if model.topicEditor != nil { model.topicEditor = nil }
        if model.showLimits { model.showLimits = false }
        model.isOpen = false
        // Give the keyboard back to whatever the person was using.
        window.acceptsKeys = false
        if window.isKeyWindow { window.orderOut(nil); window.orderFrontRegardless() }
        settle?.cancel()
        armed = !pointerInside
        letThrough(true)
        settle = Task { [weak self] in
            if self?.centered == true {
                try? await Task.sleep(for: .milliseconds(240))
                if !Task.isCancelled { self?.window.orderOut(nil) }
                return
            }
            while self?.pointerInside == true {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
            }
            self?.armed = true
        }
    }

    /// Small nod of the plate when something was added while the panel is away.
    func nudge() {
        guard !model.isOpen else { return }
        model.tabHover = true
        Task { try? await Task.sleep(for: .milliseconds(500)); if !pointerInside { model.tabHover = false } }
    }

    /// The very edge of the screen counts too: the pointer rests exactly on it.
    private var pointerInside: Bool { (model.isOpen || centered ? window : plate).frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation) }

    func pointerEntered() {
        hoverWait?.cancel()
        guard !model.isOpen, !centered, armed else { return }
        model.tabHover = true
        guard settings.p.openOn == .hover else { return }
        hoverWait = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(50))
            // Not while something is being dragged past, such as a window or a file.
            if !Task.isCancelled, NSEvent.pressedMouseButtons == 0 { self?.show(takeKeys: false) }
        }
    }

    func pointerLeft() {
        hoverWait?.cancel()
        model.tabHover = false
        guard model.isOpen, !centered, settings.p.hideWhen == .pointerLeaves else { return }
        hoverWait = Task { [weak self] in
            // While the panel is in use it waits, and hides once that is over.
            repeat {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, let self, self.model.isOpen, !self.pointerInside else { return }
            } while self?.inUse == true
            self?.hide()
        }
    }

    private var inUse: Bool { model.isBusy || model.dragging != nil || openMenus > 0 || NSEvent.pressedMouseButtons != 0 }

    private func clickedElsewhere() {
        guard model.isOpen, centered || settings.p.hideWhen != .never, model.topicEditor == nil else { return }
        hide()
    }

    private func key(_ event: NSEvent) -> NSEvent? {
        guard event.window === window else { return event }
        if event.keyCode == 53 {
            // An open field ends itself first.
            withAnimation(.snappy(duration: 0.2)) { if !model.escape() { hide() } }
            return nil
        }
        return model.key(event) ? nil : event
    }

    // MARK: Placing

    private func pick() -> NSScreen? {
        if settings.p.followPointer || centered {
            return NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(NSEvent.mouseLocation) } ?? NSScreen.screens.first
        }
        return NSScreen.screens.first
    }

    /// Size of the camera housing at the top of a screen, or zero.
    static func notch(of screen: NSScreen) -> CGSize {
        #if DEBUG
        // TAI_NOTCH=200x38 pretends there is one.
        if let parts = ProcessInfo.processInfo.environment["TAI_NOTCH"]?.split(separator: "x").compactMap({ Double($0) }), parts.count == 2 {
            return CGSize(width: parts[0], height: parts[1])
        }
        #endif
        guard screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return .zero }
        // The menu bar can be taller than the housing, and the marks have to come out below it.
        return CGSize(width: screen.frame.width - left.width - right.width, height: max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY))
    }

    func place() {
        let p = settings.p, open = model.isOpen
        if screen == nil || !NSScreen.screens.contains(screen!) || !open { screen = pick() }
        guard let screen else { return }
        let area = screen.visibleFrame
        window.collectionBehavior = p.overFullScreen || centered ? [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
                                                                 : [.canJoinAllSpaces, .stationary, .ignoresCycle]

        var layout = PanelLayout()
        layout.style = p.style
        layout.centered = centered
        layout.edge = p.style == .island ? .top : p.side == .left ? .leading : .trailing
        let full: CGSize, tab: CGSize
        switch p.style {
        case .island:
            layout.notch = centered ? .zero : Self.notch(of: screen)
            layout.size = CGSize(width: min(p.showCard ? 820 : 520, area.width - 80), height: min(p.showPlayer ? 480 : 430, area.height - 60))
            tab = Metrics.topPlate(layout.notch, hover: true).extended(layout.floating ? Metrics.gap + 1 : 0)
            full = layout.floating ? CGSize(width: layout.size.width + 2, height: layout.size.height + Metrics.gap + 1)
                                   : CGSize(width: layout.size.width + 2 * Metrics.ear, height: layout.size.height + layout.notch.height)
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

        if centered {
            let size = CGSize(width: layout.size.width + 2 * Self.margin, height: layout.size.height + 2 * Self.margin)
            window.setFrame(CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height).integral, display: true)
            return
        }
        // The menu bar would lie over the panel and take the pointer.
        window.level = layout.notch.height > 0 ? .statusBar : .floating
        plate.level = window.level
        plate.collectionBehavior = window.collectionBehavior
        put(window, full, on: screen, layout, full)
        put(plate, tab, on: screen, layout, full)
    }

    private func put(_ window: NSWindow, _ size: CGSize, on screen: NSScreen, _ layout: PanelLayout, _ full: CGSize) {
        let area = screen.visibleFrame, position = settings.p.position
        var origin = CGPoint()
        if layout.edge == .top {
            // Out of the camera housing, over the menu bar. Without one the menu bar stays free.
            origin = CGPoint(x: screen.frame.midX - size.width / 2, y: (layout.floating ? area : screen.frame).maxY - size.height)
        } else {
            // The plate sits level with the middle of the open panel.
            let slack = max(0, (area.height - full.height) / 2)
            let shift = position == .top ? slack : position == .bottom ? -slack : 0
            origin = CGPoint(x: layout.edge == .leading ? area.minX : area.maxX - size.width, y: area.midY + shift - size.height / 2)
        }
        let frame = CGRect(origin: origin, size: size).integral
        if window.frame != frame { window.setFrame(frame, display: true) }
    }
}
