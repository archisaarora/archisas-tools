import AppKit
import SwiftUI
import Vision
import ScreenCaptureKit

/// Press the shortcut, drag a box, and the text inside it goes to your clipboard.
/// The screen is captured first and shown frozen, so you can select text that's moving (videos).
enum TextGrab {
    private static var overlay: NSWindow?
    static var lastText: String?

    static func start() {
        guard overlay == nil else { return }
        if PanelController.shared.state.mode == .open { PanelController.shared.close() }

        guard Permissions.screenRecording else {
            CGRequestScreenCaptureAccess()
            PanelController.shared.showToast(Toast(
                title: "Text Grab needs Screen Recording",
                detail: "Turn on Archisa Tools in System Settings › Privacy & Security › Screen & System Audio Recording, then reopen the app from Settings › General."),
                duration: 8)
            return
        }

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
        // Stays on the main thread (the screen object belongs to it); the capture itself runs in the background.
        Task { @MainActor in
            guard let image = await capture(screen) else {
                PanelController.shared.showToast(Toast(title: "Couldn't capture the screen",
                                                       detail: "Check Screen Recording permission in Settings."))
                return
            }
            showOverlay(screen: screen, image: image)
        }
    }

    private static func capture(_ screen: NSScreen) async -> CGImage? {
        guard let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else { return nil }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else { return nil }
            let mine = content.windows.filter { $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier }
            let filter = SCContentFilter(display: display, excludingWindows: mine)
            let config = SCStreamConfiguration()
            config.width = Int(CGFloat(display.width) * screen.backingScaleFactor)
            config.height = Int(CGFloat(display.height) * screen.backingScaleFactor)
            config.showsCursor = false
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            return nil
        }
    }

    private static func showOverlay(screen: NSScreen, image: CGImage) {
        let window = GrabWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .screenSaver
        window.isOpaque = true
        window.hasShadow = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = GrabView(frame: NSRect(origin: .zero, size: screen.frame.size), image: image)
        view.onDone = { rect, keepLines in
            finish(rect: rect, keepLines: keepLines, view: view)
        }
        window.contentView = view
        overlay = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
    }

    private static func finish(rect: CGRect?, keepLines: Bool, view: GrabView) {
        overlay?.orderOut(nil)
        overlay = nil
        NSApp.deactivate()
        guard let rect, rect.width > 6, rect.height > 6 else { return }

        // View points → image pixels (the image's origin is top-left, the view's is bottom-left).
        let sx = CGFloat(view.image.width) / view.bounds.width
        let sy = CGFloat(view.image.height) / view.bounds.height
        let pixelRect = CGRect(x: rect.minX * sx, y: (view.bounds.height - rect.maxY) * sy,
                               width: rect.width * sx, height: rect.height * sy).integral
        guard let crop = view.image.cropping(to: pixelRect) else { return }

        Task.detached {
            let text = recognize(crop, keepLines: keepLines)
            await MainActor.run {
                guard !text.isEmpty else {
                    PanelController.shared.showToast(Toast(title: "No text found", detail: "Try a bigger box around the text."))
                    return
                }
                let pb = NSPasteboard.general
                let previous = pb.string(forType: .string)
                pb.clearContents()
                pb.setString(text, forType: .string)
                lastText = text
                let lines = text.split(whereSeparator: \.isNewline).count
                PanelController.shared.showToast(Toast(
                    title: "Copied",
                    detail: (keepLines ? "\(lines) lines · " : "") + "\(text.count) characters\n" + text,
                    undo: {
                        pb.clearContents()
                        if let previous { pb.setString(previous, forType: .string) }
                    }), duration: 4)
            }
        }
    }

    static func recognize(_ image: CGImage, keepLines: Bool) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do { try handler.perform([request]) } catch { return "" }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: keepLines ? "\n" : " ")
    }
}

final class GrabWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

/// Shows the frozen screenshot, dims it, and lets you drag a selection box.
final class GrabView: NSView {
    let image: CGImage
    var onDone: ((CGRect?, Bool) -> Void)?
    private var start: NSPoint?
    private var current: NSPoint?

    init(frame: NSRect, image: CGImage) {
        self.image = image
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var selection: CGRect? {
        guard let start, let current else { return nil }
        return CGRect(x: min(start.x, current.x), y: min(start.y, current.y),
                      width: abs(start.x - current.x), height: abs(start.y - current.y))
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.draw(image, in: bounds)

        let dim = NSBezierPath(rect: bounds)
        if let sel = selection {
            dim.append(NSBezierPath(rect: sel))
            dim.windingRule = .evenOdd
        }
        NSColor.black.withAlphaComponent(0.45).setFill()
        dim.fill()

        if let sel = selection {
            NSColor.white.setStroke()
            let border = NSBezierPath(rect: sel.insetBy(dx: -0.75, dy: -0.75))
            border.lineWidth = 1.5
            border.stroke()
            drawLabel("\(Int(sel.width)) × \(Int(sel.height))", at: NSPoint(x: sel.maxX, y: sel.minY - 8), alignRight: true, top: true)
        }

        drawLabel("Drag a box around text   ·   esc to cancel   ·   hold ⌥ to keep line breaks",
                  at: NSPoint(x: bounds.midX, y: bounds.maxY - 64), center: true)
    }

    private func drawLabel(_ text: String, at p: NSPoint, center: Bool = false, alignRight: Bool = false, top: Bool = false) {
        let attrs: [NSAttributedString.Key: Any] = [.font: AppFont.nsFont(size: 12.5, weight: .medium),
                                                    .foregroundColor: NSColor.white]
        let s = NSAttributedString(string: text, attributes: attrs)
        let size = s.size()
        var origin = p
        if center { origin.x -= size.width / 2 }
        if alignRight { origin.x -= size.width + 16 }
        if top { origin.y -= size.height + 8 }
        let box = NSRect(x: origin.x, y: origin.y, width: size.width + 16, height: size.height + 8)
        NSColor.black.withAlphaComponent(0.65).setFill()
        NSBezierPath(roundedRect: box, xRadius: 8, yRadius: 8).fill()
        s.draw(at: NSPoint(x: box.minX + 8, y: box.minY + 4))
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        current = start
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        onDone?(selection, event.modifierFlags.contains(.option))
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onDone?(nil, false) }
    }
}

struct TextGrabView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var allowed = Permissions.screenRecording
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            ToolHeader(title: "Text Grab")
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Text("Press").font(.app(size: 12))
                        Keys(parts: settings.grabHotkey.parts)
                        Text("anywhere, then drag a box around the text you want.").font(.app(size: 12))
                    }
                    Text("The screen freezes and dims while you select. The text is copied as soon as you let go, even from images, videos and locked PDFs. Hold ⌥ when you let go to keep line breaks.")
                        .font(.app(size: 10.5)).foregroundStyle(UI.dim)
                        .fixedSize(horizontal: false, vertical: true)
                    if !allowed {
                        HStack {
                            Label("Screen Recording permission is off.", systemImage: "exclamationmark.triangle")
                                .font(.app(size: 10.5)).foregroundStyle(Color(hex: "#FF9F0A"))
                            Spacer()
                            Button("Open Settings") { Permissions.openScreenRecording() }.buttonStyle(PillButton())
                        }
                    }
                    if let last = TextGrab.lastText {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Last grab", systemImage: "clock.arrow.circlepath").font(.app(size: 10, weight: .semibold)).foregroundStyle(UI.faint)
                            Text(last).font(.app(size: 11)).foregroundStyle(Color.ink.opacity(0.7)).lineLimit(3)
                                .textSelection(.enabled)
                        }
                    }
                    HStack {
                        Spacer()
                        Button {
                            PanelController.shared.close()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { TextGrab.start() }
                        } label: { Label("Grab text now", systemImage: "viewfinder") }
                        .buttonStyle(PrimaryButton())
                    }
                }
            }
        }
        .onReceive(tick) { _ in
            let now = Permissions.screenRecording
            if now != allowed { allowed = now }
        }
        .frame(width: UI.width)
    }
}

enum Permissions {
    /// Checked fresh every time. macOS can cache CGPreflightScreenCaptureAccess for the
    /// life of the app, so it also checks whether other apps' window titles are visible,
    /// which only happens once Screen Recording is on.
    static var screenRecording: Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        let me = getpid()
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { w in
            (w[kCGWindowOwnerPID as String] as? pid_t) != me
                && (w[kCGWindowOwnerName as String] as? String) != "Dock"
                && !((w[kCGWindowName as String] as? String) ?? "").isEmpty
        }
    }

    static var accessibility: Bool { AXIsProcessTrusted() }

    /// Quits and starts the app again. macOS only hands some permissions to a fresh launch.
    /// The new copy is started by macOS itself (not as a child of this one, which macOS
    /// kills along with the app), and waits for this one to exit before it sets up.
    static func relaunch() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.arguments = ["--after-pid", String(getpid())]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, error in
            DispatchQueue.main.async {
                if let error {
                    PanelController.shared.showToast(Toast(title: "Couldn't reopen", detail: error.localizedDescription))
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    static func openScreenRecording() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    static func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}
