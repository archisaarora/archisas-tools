import AppKit
import SwiftUI
import Combine

struct Toast: Equatable {
    var id = UUID()
    var title: String
    var detail: String? = nil
    var reveal: URL? = nil
    var undo: (() -> Void)? = nil

    static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
}

/// Shared state that the SwiftUI views read.
final class PanelState: ObservableObject {
    enum Mode { case hidden, hint, open, shelfDrop, toast }

    @Published var mode: Mode = .hidden
    @Published var route: Route = .home
    @Published var toast: Toast?
    @Published var size: CGSize = .zero
    @Published var notch = NotchGeometry.current()
    @Published var settingsTab = 0
}

/// Takes the first click even when the panel isn't the key window, so buttons
/// and the arrow respond on the first try.
final class FirstClickHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Owns the window that hangs from the notch. The window is always resized to
/// exactly fit what's visible, so it never blocks clicks on the rest of the screen.
final class PanelController {
    static let shared = PanelController()

    let state = PanelState()
    private(set) var panel: NotchPanel!
    private var monitors: [Any] = []
    private var bag = Set<AnyCancellable>()
    private var scrollAccum: CGFloat = 0
    private var toastWork: DispatchWorkItem?
    private var host: NSView?
    private var settleWork: DispatchWorkItem?
    /// Pending open while the pointer rests in the notch.
    private var hoverOpenWork: DispatchWorkItem?
    /// The panel was opened by hovering and you haven't clicked or typed in it yet,
    /// so moving the pointer away puts it back.
    private var openedByHover = false { didSet { openedByHover ? startHoverPoll() : stopHoverPoll() } }
    /// macOS doesn't always report pointer moves over our own unfocused window,
    /// so a hover-opened panel also checks the pointer on a short timer.
    private var hoverPoll: Timer?
    /// Same idea while the arrow is showing: follows the pointer so the window only
    /// takes clicks while the pointer is on the arrow or the notch.
    private var hintPoll: Timer?
    /// Extra transparent rows under the resting window so macOS never treats it as
    /// hidden inside the notch (it pauses drawing for hidden windows).
    private let restingPad: CGFloat = 3
    static let canvas = NSSize(width: 1600, height: 1000)

    // MARK: Setup

    func setup() {
        panel = NotchPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
                           styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.acceptsMouseMovedEvents = true
        panel.appearance = NSAppearance(named: AppSettings.shared.lightMode ? .aqua : .darkAqua)
        AppSettings.shared.$lightMode.sink { [weak self] light in
            self?.panel.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        }.store(in: &bag)

        let root = RootView()
            .environmentObject(state)
            .environmentObject(AppSettings.shared)
            .environmentObject(TimerModel.shared)
        // SwiftUI gets a large, fixed canvas so it can always lay out and measure
        // itself. The window is then cropped to just the visible part, top-centered.
        let host = FirstClickHostingView(rootView: root)
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: PanelController.canvas)
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        container.addSubview(host)
        panel.contentView = container
        self.host = host

        state.$size.removeDuplicates().sink { [weak self] _ in
            DispatchQueue.main.async { self?.layout() }
        }.store(in: &bag)
        state.$mode.sink { [weak self] mode in
            mode == .hint ? self?.startHintPoll() : self?.stopHintPoll()
            DispatchQueue.main.async { self?.layout() }
        }.store(in: &bag)
        state.$route.sink { [weak self] _ in
            DispatchQueue.main.async { self?.layout() }
        }.store(in: &bag)
        state.$settingsTab.sink { [weak self] _ in
            DispatchQueue.main.async { self?.layout() }
        }.store(in: &bag)
        state.$toast.sink { [weak self] _ in
            DispatchQueue.main.async { self?.layout() }
        }.store(in: &bag)
        TimerModel.shared.$running.sink { [weak self] _ in
            DispatchQueue.main.async { self?.layout() }
        }.store(in: &bag)

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.state.notch = .current()
            self?.layout()
        }

        panel.orderFrontRegardless()
        installMonitors()
        layout()
    }

    /// Resizes the window around the panel. While the panel animates, the window is
    /// first grown to fit both the old and new size, then trimmed once the spring settles,
    /// so nothing is ever cut off mid-animation.
    private func layout() {
        guard let panel else { return }
        let target = measure()
        let current = panel.frame.size
        let grown = CGSize(width: max(current.width, target.width, state.size.width),
                           height: max(current.height, target.height + restingPad, state.size.height + restingPad))
        apply(grown)
        updateClickThrough()

        settleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.settle() }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func settle() {
        guard let panel else { return }
        // The live view's own size is the truth once the animation is over.
        let size = state.size.width > 1 ? state.size : measure()
        apply(CGSize(width: size.width, height: size.height + restingPad))
        updateClickThrough()
        if state.mode == .hidden && panel.isKeyWindow {
            // Hand keyboard focus back to whatever you were using.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    /// Whether a click at this screen point belongs to us. While only the notch (and
    /// maybe the arrow) is showing, the rest of the window is transparent, and clicks
    /// there have to reach the app underneath.
    func catchesClicks(at p: CGPoint) -> Bool {
        switch state.mode {
        case .hidden: return onWings(p)
        case .hint: return clickOpens(p) || onWings(p)
        case .open, .shelfDrop, .toast: return true
        }
    }

    /// On the running timer shown either side of the notch.
    private func onWings(_ p: CGPoint) -> Bool {
        TimerModel.shared.showsWings
            && state.notch.rect.insetBy(dx: -NotchWings.reach, dy: 0).contains(p)
    }

    /// Lets clicks through to the app below unless the pointer is on something of ours.
    private func updateClickThrough() {
        let ignore = !catchesClicks(at: NSEvent.mouseLocation)
        // Don't grab the pointer partway through a click or drag in another app.
        let collapsed = state.mode == .hidden || state.mode == .hint
        if !ignore, collapsed, NSEvent.pressedMouseButtons != 0 { return }
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }
    }

    private func startHintPoll() {
        guard hintPoll == nil else { return }
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.mouseMoved() }
        RunLoop.main.add(t, forMode: .common)
        hintPoll = t
    }

    private func stopHintPoll() {
        hintPoll?.invalidate()
        hintPoll = nil
    }

    private func apply(_ size: CGSize) {
        guard let panel else { return }
        let n = state.notch
        let w = min(max(size.width, 1), PanelController.canvas.width).rounded(.up)
        let h = min(max(size.height, 1), PanelController.canvas.height).rounded(.up)
        let frame = NSRect(x: (n.rect.midX - w / 2).rounded(), y: n.screen.frame.maxY - h, width: w, height: h)
        if frame != panel.frame { panel.setFrame(frame, display: false) }
        // Keep the canvas pinned so its top-center sits at the window's top-center.
        host?.setFrameOrigin(NSPoint(x: ((w - PanelController.canvas.width) / 2).rounded(),
                                     y: h - PanelController.canvas.height))
    }

    /// How big the visible content is right now. This is measured separately from
    /// the window because macOS pauses SwiftUI in a window it considers hidden, and
    /// the 1-pixel resting window sits inside the notch where nothing is visible.
    private lazy var measurer: NSHostingController<AnyView> = NSHostingController(rootView: AnyView(
        RootView(measuring: true)
            .environmentObject(state)
            .environmentObject(AppSettings.shared)
            .environmentObject(TimerModel.shared)))

    private func measure() -> CGSize {
        let s = measurer.sizeThatFits(in: PanelController.canvas)
        return s.width > 1 && s.height > 1 ? s : state.size
    }

    // MARK: Open / close

    func open(_ route: Route? = nil) {
        if let route { state.route = route }
        openedByHover = false
        cancelHoverWork()
        toastWork?.cancel()
        state.toast = nil
        state.mode = .open
        panel.makeKeyAndOrderFront(nil)
    }

    /// Opens without taking keyboard focus from the app you're in; the first click
    /// inside the panel focuses it and keeps it open.
    private func openFromHover() {
        cancelHoverWork()
        toastWork?.cancel()
        state.toast = nil
        state.mode = .open
        openedByHover = true
        panel.orderFrontRegardless()
    }

    private func startHoverPoll() {
        guard hoverPoll == nil else { return }
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            guard let self, self.state.mode == .open else { return }
            self.hoverCloseCheck(NSEvent.mouseLocation)
        }
        RunLoop.main.add(t, forMode: .common)
        hoverPoll = t
    }

    private func stopHoverPoll() {
        hoverPoll?.invalidate()
        hoverPoll = nil
    }

    private func cancelHoverWork() {
        hoverOpenWork?.cancel(); hoverOpenWork = nil
    }

    func close() {
        openedByHover = false
        cancelHoverWork()
        state.mode = .hidden
        state.toast = nil
        updateClickThrough()
        if NSApp.isActive { NSApp.deactivate() }
    }

    func toggle(_ route: Route? = nil) {
        if state.mode == .open && (route == nil || state.route == route) {
            close()
        } else {
            open(route)
        }
    }

    func beginShelfDrop() {
        guard state.mode == .hidden || state.mode == .hint || state.mode == .toast else { return }
        state.mode = .shelfDrop
    }

    func endShelfDrop() {
        if state.mode == .shelfDrop { state.mode = .hidden }
    }

    /// A small message. Shown inside the panel if it's open, otherwise it drops from the notch.
    func showToast(_ toast: Toast, duration: Double = 3) {
        DispatchQueue.main.async {
            self.toastWork?.cancel()
            self.state.toast = toast
            if self.state.mode != .open && self.state.mode != .shelfDrop {
                self.state.mode = .toast
            }
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.state.toast?.id == toast.id else { return }
                self.state.toast = nil
                if self.state.mode == .toast { self.state.mode = .hidden }
            }
            self.toastWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
        }
    }

    // MARK: Mouse, scroll and keyboard

    /// Area around the notch that shows the arrow.
    private var hotZone: CGRect {
        let r = state.notch.rect
        return CGRect(x: r.minX - 50, y: r.minY - 14, width: r.width + 100, height: r.height + 16)
    }

    /// Bigger area that keeps the arrow visible once it's showing.
    private var hintZone: CGRect {
        let r = state.notch.rect
        return CGRect(x: r.minX - 70, y: r.minY - 64, width: r.width + 140, height: r.height + 66)
    }

    /// Only the notch itself and the arrow capsule under it open the panel on click.
    private func clickOpens(_ p: CGPoint) -> Bool {
        let r = state.notch.rect
        let arrow = CGRect(x: r.midX - 28, y: r.minY - 5 - 20, width: 56, height: 20).insetBy(dx: -3, dy: -3)
        return r.contains(p) || arrow.contains(p)
    }

    private func installMonitors() {
        func add(_ m: Any?) { if let m { monitors.append(m) } }

        add(NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in self?.mouseMoved() })
        add(NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] e in self?.mouseMoved(); return e })

        // Using a hover-opened panel keeps it open.
        add(NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] e in
            guard let self, self.state.mode == .open, self.openedByHover else { return e }
            self.openedByHover = false
            return e
        })

        // Only a click on the arrow or inside the notch opens the panel.
        add(NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] e in
            guard let self, self.state.mode == .hint else { return e }
            guard self.clickOpens(NSEvent.mouseLocation) else { return e }
            self.open()
            return nil
        })

        add(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in
            guard let self else { return }
            if self.state.mode == .hint, e.type == .leftMouseDown, self.clickOpens(NSEvent.mouseLocation) {
                self.open()
                return
            }
            if self.state.mode == .open { self.close() }
            else if self.state.mode == .toast { self.state.mode = .hidden; self.state.toast = nil }
        })

        add(NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] e in self?.scrolled(e) })
        add(NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in self?.scrolled(e); return e })

        add(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            if e.keyCode == 53, self.state.mode == .open, !ShortcutRecorder.isRecording {
                self.close()
                return nil
            }
            return e
        })
    }

    /// The notch itself, a little wider, and reaching the very top edge of the screen.
    private var openZone: CGRect {
        let r = state.notch.rect
        return CGRect(x: r.minX - 8, y: r.minY, width: r.width + 16, height: r.height + 2)
    }

    private func mouseMoved() {
        let p = NSEvent.mouseLocation
        defer { updateClickThrough() }
        hoverOpenCheck(p)
        switch state.mode {
        case .hidden:
            if AppSettings.shared.showHoverArrow, hotZone.contains(p), !DragWatcher.shared.isDragging {
                state.mode = .hint
            }
        case .hint:
            if !hintZone.contains(p) { state.mode = .hidden }
        case .open:
            hoverCloseCheck(p)
        default:
            break
        }
    }

    /// Opens after the pointer has rested in the notch for a moment, so just
    /// passing through on the way to the menu bar doesn't open it.
    private func hoverOpenCheck(_ p: CGPoint) {
        guard AppSettings.shared.hoverOpens,
              state.mode == .hidden || state.mode == .hint,
              openZone.contains(p),
              NSEvent.pressedMouseButtons == 0,
              !DragWatcher.shared.isDragging else {
            hoverOpenWork?.cancel(); hoverOpenWork = nil
            return
        }
        guard hoverOpenWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hoverOpenWork = nil
            guard self.state.mode == .hidden || self.state.mode == .hint,
                  self.openZone.contains(NSEvent.mouseLocation),
                  NSEvent.pressedMouseButtons == 0 else { return }
            self.openFromHover()
        }
        hoverOpenWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    /// A hover-opened panel you haven't touched closes the moment the pointer
    /// leaves its visible shape (the half circle on the home page).
    private func hoverCloseCheck(_ p: CGPoint) {
        guard openedByHover, !openZone.contains(p), !insidePanelShape(p) else { return }
        close()
    }

    /// Whether a screen point is on the panel as drawn, not just inside its window.
    private func insidePanelShape(_ p: CGPoint) -> Bool {
        let f = panel.frame
        let size = state.size.width > 1 ? state.size : f.size
        let route = state.route
        // The Mirror floats with no panel shape around it.
        if route == .tool(.mirror) { return f.contains(p) }
        let semicircle = (route == .home || route.isGroup) && state.toast == nil
        let shape = NotchShape(bottomRadius: semicircle ? UI.semicircleRadius : AppSettings.shared.cornerRadius,
                               shoulder: UI.shoulder)
        let x = (f.midX - size.width / 2).rounded()
        let rect = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        // The shape is drawn top-down from the top of the screen; a 2 pt edge tolerance.
        let local = CGPoint(x: p.x - x, y: f.maxY - p.y)
        let path = shape.path(in: rect)
        return path.contains(local) || path.strokedPath(StrokeStyle(lineWidth: 4)).contains(local)
    }

    private func scrolled(_ e: NSEvent) {
        if e.phase == .began { scrollAccum = 0 }
        let dy = e.scrollingDeltaY
        guard dy != 0 else { return }
        let fingersDown = e.isDirectionInvertedFromDevice ? dy > 0 : dy < 0
        let p = NSEvent.mouseLocation
        switch state.mode {
        case .hidden, .hint:
            guard hintZone.contains(p), fingersDown else { return }
            scrollAccum += abs(dy)
            if scrollAccum > 12 { scrollAccum = 0; open() }
        case .open:
            // Swipe up on the home grid to put the panel away.
            guard state.route == .home || state.route.isGroup, panel.frame.contains(p), !fingersDown else { return }
            scrollAccum += abs(dy)
            if scrollAccum > 40 { scrollAccum = 0; close() }
        default:
            break
        }
        if e.phase == .ended || e.momentumPhase == .ended { scrollAccum = 0 }
    }
}
