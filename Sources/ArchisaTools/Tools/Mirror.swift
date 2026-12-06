import SwiftUI
import AppKit
import AVFoundation

// MARK: Shapes

/// The glass of the hand mirror: an oval that narrows a little at the waist and
/// comes to a soft point at the bottom.
struct MirrorGlass: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        var path = Path()
        path.move(to: p(0.5, 0.13))
        path.addCurve(to: p(0.85, 0.33), control1: p(0.70, 0.13), control2: p(0.84, 0.20))
        path.addCurve(to: p(0.83, 0.58), control1: p(0.86, 0.44), control2: p(0.80, 0.50))
        path.addCurve(to: p(0.5, 0.89), control1: p(0.86, 0.70), control2: p(0.64, 0.82))
        path.addCurve(to: p(0.17, 0.58), control1: p(0.36, 0.82), control2: p(0.14, 0.70))
        path.addCurve(to: p(0.15, 0.33), control1: p(0.20, 0.50), control2: p(0.14, 0.44))
        path.addCurve(to: p(0.5, 0.13), control1: p(0.16, 0.20), control2: p(0.30, 0.13))
        path.closeSubpath()
        return path
    }
}

/// The ornate frame around the glass: a moulded band, C-scroll curls down the sides,
/// a flame-shaped finial on top and a drop at the bottom, shaded like polished metal.
struct MirrorFrame: View {
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            let r = CGRect(origin: .zero, size: size)
            let w = size.width
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * w, y: y * size.height) }

            let base = NSColor(color).usingColorSpace(.sRGB) ?? .systemYellow
            let light = Color(nsColor: base.blended(withFraction: 0.55, of: .white) ?? base)
            let dark = Color(nsColor: base.blended(withFraction: 0.45, of: .black) ?? base)
            let metal = GraphicsContext.Shading.linearGradient(
                Gradient(stops: [.init(color: light, location: 0), .init(color: color, location: 0.3),
                                 .init(color: dark, location: 0.55), .init(color: color, location: 0.75),
                                 .init(color: light, location: 1)]),
                startPoint: .zero, endPoint: CGPoint(x: w, y: size.height))
            let outline = GraphicsContext.Shading.color(Color(nsColor: base.blended(withFraction: 0.65, of: .black) ?? base).opacity(0.75))

            /// Draws a path as dark outline + metal + a thin highlight, so it looks raised.
            func emboss(_ path: Path, width: CGFloat, fill: Bool = false) {
                let round = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
                if fill {
                    ctx.stroke(path, with: outline, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
                    ctx.fill(path, with: metal)
                } else {
                    ctx.stroke(path, with: outline, style: StrokeStyle(lineWidth: width + 1.6, lineCap: .round, lineJoin: .round))
                    ctx.stroke(path, with: metal, style: round)
                }
                var gleam = ctx
                gleam.translateBy(x: -0.5, y: -0.6)
                gleam.stroke(path, with: .color(.white.opacity(0.35)),
                             style: StrokeStyle(lineWidth: fill ? 0.8 : max(0.8, width * 0.25), lineCap: .round, lineJoin: .round))
            }

            /// A curl: a spiral that tightens towards its centre, ending in a small bead.
            func curl(_ c: CGPoint, radius: CGFloat, start: CGFloat, clockwise: Bool, turns: CGFloat = 1.15) -> (Path, Path) {
                var path = Path()
                let steps = 48
                for i in 0...steps {
                    let t = CGFloat(i) / CGFloat(steps)
                    let a = start + (clockwise ? 1 : -1) * t * turns * 2 * .pi
                    let rr = radius * (1 - 0.72 * t)
                    let pt = CGPoint(x: c.x + rr * cos(a), y: c.y + rr * sin(a))
                    if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }
                let bead = Path(ellipseIn: CGRect(x: c.x - radius * 0.3, y: c.y - radius * 0.3,
                                                  width: radius * 0.6, height: radius * 0.6))
                return (path, bead)
            }

            let band = w * 0.065
            let scrollWidth = w * 0.032
            let glass = MirrorGlass().path(in: r)

            // Soft shadow under the whole frame.
            var shadow = ctx
            shadow.addFilter(.shadow(color: .black.opacity(0.28), radius: 3, x: 0, y: 2))

            // Side scrolls (drawn first so the band sits on top of where they join).
            let sides: [(CGFloat, CGFloat, CGFloat)] = [(0.885, 0.27, 0.060), (0.905, 0.455, 0.068), (0.885, 0.665, 0.060)]
            for (x, y, size) in sides {
                for flip in [false, true] {
                    let cx = flip ? 1 - x : x
                    // Start on the glass side and curl outward.
                    let (s, bead) = curl(p(cx, y), radius: w * size, start: flip ? 0 : .pi, clockwise: !flip)
                    emboss(s, width: scrollWidth)
                    emboss(bead, width: 0, fill: true)
                }
            }
            // Small curls where the top meets the sides.
            for flip in [false, true] {
                let (s, bead) = curl(p(flip ? 0.27 : 0.73, 0.165), radius: w * 0.045,
                                     start: flip ? -.pi / 2 : -.pi / 2, clockwise: !flip, turns: 1)
                emboss(s, width: scrollWidth * 0.85)
                emboss(bead, width: 0, fill: true)
            }

            // The band.
            shadow.stroke(glass, with: outline, style: StrokeStyle(lineWidth: band + 2, lineJoin: .round))
            ctx.stroke(glass, with: metal, style: StrokeStyle(lineWidth: band, lineJoin: .round))
            ctx.stroke(glass, with: .color(.white.opacity(0.3)), style: StrokeStyle(lineWidth: band * 0.25, lineJoin: .round))
            // A thin inner lip next to the glass.
            let inner = MirrorGlass().path(in: r.insetBy(dx: band * 0.42, dy: band * 0.42 * size.height / w))
            ctx.stroke(inner, with: outline, style: StrokeStyle(lineWidth: 0.8))

            // Finial: a flame shape on top with a curl either side.
            var flame = Path()
            flame.move(to: p(0.5, 0.15))
            flame.addCurve(to: p(0.5, 0.015), control1: p(0.405, 0.11), control2: p(0.43, 0.04))
            flame.addCurve(to: p(0.5, 0.15), control1: p(0.57, 0.04), control2: p(0.595, 0.11))
            flame.closeSubpath()
            emboss(flame, width: 0, fill: true)
            var vein = Path()
            vein.move(to: p(0.5, 0.135))
            vein.addQuadCurve(to: p(0.5, 0.04), control: p(0.47, 0.09))
            ctx.stroke(vein, with: outline, style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
            for flip in [false, true] {
                let (s, bead) = curl(p(flip ? 0.615 : 0.385, 0.105), radius: w * 0.05,
                                     start: flip ? .pi : 0, clockwise: flip, turns: 1.05)
                emboss(s, width: scrollWidth)
                emboss(bead, width: 0, fill: true)
            }

            // Bottom: a pointed drop with a curl either side.
            var drop = Path()
            drop.move(to: p(0.43, 0.875))
            drop.addQuadCurve(to: p(0.5, 0.985), control: p(0.47, 0.93))
            drop.addQuadCurve(to: p(0.57, 0.875), control: p(0.53, 0.93))
            drop.closeSubpath()
            emboss(drop, width: 0, fill: true)
            for flip in [false, true] {
                let (s, bead) = curl(p(flip ? 0.615 : 0.385, 0.885), radius: w * 0.05,
                                     start: flip ? .pi : 0, clockwise: !flip, turns: 1.05)
                emboss(s, width: scrollWidth)
                emboss(bead, width: 0, fill: true)
            }
        }
    }
}

/// What the glass shows when the camera is off: a soft pastel reflection.
struct MirrorShine: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#DDEFFF"), Color(hex: "#F7FBFF"), Color(hex: "#F3E6F7")],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            GeometryReader { g in
                ForEach([0.28, 0.52], id: \.self) { y in
                    Rectangle().fill(.white.opacity(0.55))
                        .frame(width: g.size.width * 1.6, height: g.size.height * (y == 0.28 ? 0.07 : 0.035))
                        .rotationEffect(.degrees(-28))
                        .position(x: g.size.width / 2, y: g.size.height * y)
                }
            }
        }
    }
}

// MARK: Camera

/// The front camera, delivered as a stream of small pictures that SwiftUI draws.
/// Runs only while the Mirror is on screen.
final class MirrorCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    static let shared = MirrorCamera()
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "archisa.mirror.camera")
    private let context = CIContext()
    private var configured = false
    /// Called on a background thread with each new frame.
    var onFrame: (@Sendable (CGImage) -> Void)?

    func start(_ done: @escaping @Sendable (Bool) -> Void) {
        queue.async { [self] in
            if !configured {
                session.beginConfiguration()
                if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
                if let device = AVCaptureDevice.default(for: .video),
                   let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
                    session.addInput(input)
                }
                let output = AVCaptureVideoDataOutput()
                output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                output.alwaysDiscardsLateVideoFrames = true
                output.setSampleBufferDelegate(self, queue: queue)
                if session.canAddOutput(output) { session.addOutput(output) }
                session.commitConfiguration()
                configured = true
            }
            if !session.inputs.isEmpty && !session.isRunning { session.startRunning() }
            done(!session.inputs.isEmpty)
        }
    }

    func stop() {
        queue.async { [self] in if session.isRunning { session.stopRunning() } }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var image = CIImage(cvPixelBuffer: buffer)
        // Small is plenty for a mirror this size, and keeps it light on the CPU.
        let scale = 480 / max(image.extent.width, 1)
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        if let cg = context.createCGImage(image, from: image.extent) { onFrame?(cg) }
    }
}

/// The latest camera frame, shared by the notch mirror and the big mirror.
/// The camera runs while at least one of them is on screen.
@MainActor
final class MirrorFeed: ObservableObject {
    static let shared = MirrorFeed()
    @Published var frame: CGImage?
    @Published var status: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    private var users = 0

    func acquire() {
        users += 1
        if users == 1 { begin() }
    }

    func release() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        MirrorCamera.shared.onFrame = nil
        MirrorCamera.shared.stop()
        frame = nil
    }

    private func begin() {
        guard !DevTools.active else { return }
        status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            MirrorCamera.shared.onFrame = { frame in
                Task { @MainActor in MirrorFeed.shared.frame = frame }
            }
            MirrorCamera.shared.start { _ in }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                Task { @MainActor in
                    let feed = MirrorFeed.shared
                    feed.status = granted ? .authorized : .denied
                    if granted && feed.users > 0 { feed.begin() }
                }
            }
        default:
            break
        }
    }
}

// MARK: Sparkles

/// A four-pointed twinkle star.
struct SparkleStar: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), w = r.width / 2, h = r.height / 2, k: CGFloat = 0.18
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - h))
        p.addQuadCurve(to: CGPoint(x: c.x + w, y: c.y), control: CGPoint(x: c.x + w * k, y: c.y - h * k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + h), control: CGPoint(x: c.x + w * k, y: c.y + h * k))
        p.addQuadCurve(to: CGPoint(x: c.x - w, y: c.y), control: CGPoint(x: c.x - w * k, y: c.y + h * k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - h), control: CGPoint(x: c.x - w * k, y: c.y - h * k))
        p.closeSubpath()
        return p
    }
}

/// Sparkles that twinkle in and out around the mirror, each on its own rhythm.
struct Sparkles: View {
    var count = 16
    var tint: Color
    /// Size of the biggest sparkle.
    var size: CGFloat = 16

    /// Fixed pseudo-random numbers per sparkle (0...1), so they don't jump around.
    private func rnd(_ i: Int, _ k: Double) -> Double {
        let v = sin(Double(i) * 12.9898 + k * 78.233) * 43758.5453
        return abs(v).truncatingRemainder(dividingBy: 1)
    }

    private func draw(_ i: Int, in ctx: GraphicsContext, area: CGSize, time t: Double) {
        let angle: Double = Double(i) / Double(count) * 2 * .pi + rnd(i, 1) * 0.5
        let ring: Double = 0.86 + rnd(i, 2) * 0.14
        let x: Double = area.width / 2 + cos(angle) * area.width / 2 * ring
        let y: Double = area.height / 2 + sin(angle) * area.height / 2 * ring
        let speed: Double = 0.7 + rnd(i, 3) * 0.9
        let wave: Double = (sin(t * speed * 2 + rnd(i, 4) * 2 * .pi) + 1) / 2
        let glow: Double = pow(wave, 2.2)
        guard glow > 0.02 else { return }
        let grow: Double = 0.35 + 0.65 * glow
        let s: Double = size * (0.45 + rnd(i, 5) * 0.55) * grow
        let spin: Double = t * 0.4 * (rnd(i, 6) > 0.5 ? 1 : -1)
        var star = ctx
        star.translateBy(x: x, y: y)
        star.rotate(by: .radians(spin))
        star.opacity = glow
        star.addFilter(.shadow(color: tint.opacity(0.9), radius: s * 0.35))
        let rect = CGRect(x: -s / 2, y: -s / 2, width: s, height: s)
        star.fill(SparkleStar().path(in: rect), with: .color(rnd(i, 7) > 0.45 ? .white : tint))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
            Canvas { ctx, area in
                let t = timeline.date.timeIntervalSinceReferenceDate
                for i in 0..<count { draw(i, in: ctx, area: area, time: t) }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: The mirror itself

/// The mirror in whichever look you picked, sized to fit `box`.
struct MirrorPiece: View {
    /// The space it may use.
    let box: CGSize
    var big = false
    @EnvironmentObject var settings: AppSettings

    /// Plain camera: a 4:3 picture. Fancy: the tall hand mirror.
    static func size(fancy: Bool, in box: CGSize) -> CGSize {
        let aspect: CGFloat = fancy ? 0.68 : 4 / 3
        var w = box.width, h = w / aspect
        if h > box.height { h = box.height; w = h * aspect }
        return CGSize(width: w.rounded(), height: h.rounded())
    }

    var body: some View {
        let size = MirrorPiece.size(fancy: settings.mirrorFancy, in: box)
        Group {
            if settings.mirrorFancy {
                FancyMirror(size: size, sparkles: big ? 26 : 16)
            } else {
                CameraMirror(size: size)
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: settings.mirrorFancy)
    }
}

/// The everyday look: your camera in a rounded frame with a plain border
/// (black by default, or silver, gold, white…), shaded a little like metal.
struct CameraMirror: View {
    let size: CGSize
    @EnvironmentObject var settings: AppSettings
    @ObservedObject private var feed = MirrorFeed.shared

    var body: some View {
        let radius = min(size.width, size.height) * 0.09
        let border = max(7, size.width * 0.028)
        let base = NSColor(Color(hex: settings.cameraFrame)).usingColorSpace(.sRGB) ?? .black
        let light = Color(nsColor: base.blended(withFraction: 0.45, of: .white) ?? base)
        let dark = Color(nsColor: base.blended(withFraction: 0.35, of: .black) ?? base)
        let color = Color(nsColor: base)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            ZStack {
                Color.black
                if let frame = feed.frame {
                    Image(decorative: frame, scale: 1).resizable().scaledToFill()
                        .scaleEffect(x: -1, y: 1) // like a real mirror
                        .transition(.opacity)
                } else {
                    MirrorShine().opacity(0.25)
                    note
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(shape)
            // The border: brushed-metal shading so silver looks like silver and black has a soft sheen.
            shape.strokeBorder(LinearGradient(stops: [.init(color: light, location: 0), .init(color: color, location: 0.35),
                                                      .init(color: dark, location: 0.6), .init(color: color, location: 0.85),
                                                      .init(color: light, location: 1)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing),
                               lineWidth: border)
            shape.inset(by: border).strokeBorder(.black.opacity(0.35), lineWidth: 0.8)
            shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
        }
        .frame(width: size.width, height: size.height)
        .shadow(color: .black.opacity(0.3), radius: 12, y: 8)
        .animation(.easeOut(duration: 0.3), value: feed.frame == nil)
    }

    private var note: some View {
        VStack(spacing: 6) {
            Symbol("camera", size: 18, color: .white.opacity(0.7))
            Text(feed.status == .denied || feed.status == .restricted ? "Camera is off" : "Starting the camera…")
                .font(.app(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.75))
            if feed.status == .denied || feed.status == .restricted {
                Button("Allow camera") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                }
                .buttonStyle(PillButton())
            }
        }
    }
}

/// The glass with your camera in it, inside the ornate frame, with sparkles around.
/// The picture is zoomed out so your face and shoulders fit; the empty space at the
/// top and bottom of the oval is filled with a soft blurred copy.
struct FancyMirror: View {
    let size: CGSize
    var sparkles = 16
    @EnvironmentObject var settings: AppSettings
    @ObservedObject private var feed = MirrorFeed.shared

    var body: some View {
        let frameColor = Color(hex: settings.mirrorFrame)
        ZStack {
            Sparkles(count: sparkles, tint: frameColor, size: max(14, size.width * 0.09))
                .frame(width: size.width + size.width * 0.35, height: size.height + size.width * 0.3)
            ZStack {
                MirrorShine()
                if let frame = feed.frame {
                    let wide = size.width * 1.5
                    Image(decorative: frame, scale: 1).resizable().scaledToFill()
                        .blur(radius: size.width * 0.08)
                        .scaleEffect(x: -1, y: 1)
                    Image(decorative: frame, scale: 1).resizable().scaledToFit()
                        .frame(width: wide)
                        .scaleEffect(x: -1, y: 1) // like a real mirror
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                                     .init(color: .black, location: 0.88), .init(color: .clear, location: 1)],
                                             startPoint: .top, endPoint: .bottom))
                        .offset(y: -size.height * 0.03)
                    // A faint sheen so it still reads as glass.
                    LinearGradient(colors: [.white.opacity(0.18), .clear, .white.opacity(0.08)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                if feed.status != .authorized { cameraNote }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(MirrorGlass())
            MirrorFrame(color: frameColor)
                .frame(width: size.width, height: size.height)
                .allowsHitTesting(false)
        }
        .animation(.easeOut(duration: 0.3), value: feed.frame == nil)
        .shadow(color: .black.opacity(0.25), radius: 12, y: 8)
    }

    private var cameraNote: some View {
        VStack(spacing: 6) {
            Text(feed.status == .notDetermined ? "Allow the camera\nto see yourself" : "Camera is off")
                .font(.app(size: 10.5, weight: .medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(.black.opacity(0.65))
            if feed.status == .denied || feed.status == .restricted {
                Button("Allow camera") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                }
                .buttonStyle(PillButton())
            }
        }
    }
}

/// The small frosted bar under a mirror: back/size buttons, Camera/Fancy, and frame colours.
struct MirrorBar: View {
    let symbol: String
    let help: String
    let action: () -> Void
    var leading: (symbol: String, help: String, action: () -> Void)? = nil
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        HStack(spacing: 8) {
            if let leading { IconButton(leading.symbol, help: leading.help, action: leading.action) }
            Seg(options: [(false, ""), (true, "")], selection: $settings.mirrorFancy, symbols: ["camera", "sparkles"])
                .help("Camera or Fancy mirror")
            Rectangle().fill(UI.line).frame(width: 0.5, height: 16)
            if settings.mirrorFancy {
                ColorChooser(hex: $settings.mirrorFrame, first: AppSettings.defaultMirrorFrame)
            } else {
                ColorChooser(hex: $settings.cameraFrame, first: AppSettings.defaultCameraFrame, choices: AppSettings.cameraFrameChoices)
            }
            Rectangle().fill(UI.line).frame(width: 0.5, height: 16)
            IconButton(symbol, help: help, action: action)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Capsule().fill(.regularMaterial))
        .overlay(Capsule().strokeBorder(UI.line, lineWidth: 0.5))
    }
}

// MARK: Notch page

/// The Mirror in the notch: no panel, just the hand mirror hanging under the notch.
struct MirrorView: View {
    @EnvironmentObject var state: PanelState
    @ObservedObject private var feed = MirrorFeed.shared

    /// Room for the mirror under the notch.
    static let box = CGSize(width: 400, height: 352)

    var body: some View {
        VStack(spacing: 12) {
            MirrorPiece(box: MirrorView.box)
            MirrorBar(symbol: "arrow.up.left.and.arrow.down.right", help: "Make it big",
                      action: { BigMirror.shared.show() },
                      leading: ("chevron.left", "All tools", { state.route = .home }))
        }
        .padding(.bottom, 6)
        .onAppear { feed.acquire() }
        .onDisappear { feed.release() }
    }
}

// MARK: Big mirror

/// The big mirror: floats on the left third of the screen, above other windows.
@MainActor
final class BigMirror {
    static let shared = BigMirror()
    private var window: NSPanel?
    var isShown: Bool { window != nil }

    func show() {
        guard window == nil, let screen = NSScreen.main else { return }
        PanelController.shared.close()
        let area = screen.visibleFrame
        let frame = NSRect(x: area.minX, y: area.minY, width: (area.width / 3).rounded(), height: area.height)


        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        let host = NSHostingView(rootView: BigMirrorView(area: frame.size)
            .environmentObject(AppSettings.shared)
            .environmentObject(PanelController.shared.state)
            .environment(\.colorScheme, AppSettings.shared.lightMode ? .light : .dark))
        host.frame = NSRect(origin: .zero, size: frame.size)
        panel.contentView = host
        panel.orderFrontRegardless()
        window = panel
    }

    /// Shrinks it back into the notch.
    func hide(reopen: Bool = true) {
        guard let window else { return }
        NotificationCenter.default.post(name: BigMirror.closing, object: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            window.orderOut(nil)
            self.window = nil
            if reopen { PanelController.shared.open(.tool(.mirror)) }
        }
    }

    static let closing = Notification.Name("BigMirrorClosing")
}

struct BigMirrorView: View {
    /// The window: the left third of the screen.
    let area: CGSize
    @EnvironmentObject var settings: AppSettings

    /// As big as fits, leaving room for the bar underneath (and sparkles at the sides when Fancy).
    private var box: CGSize {
        CGSize(width: area.width - (settings.mirrorFancy ? 90 : 36), height: area.height - 130)
    }
    @ObservedObject private var feed = MirrorFeed.shared
    @State private var shown = false
    @State private var holding = false

    private func letGo() {
        if holding { holding = false; feed.release() }
    }

    var body: some View {
        VStack(spacing: 16) {
            MirrorPiece(box: box, big: true)
            MirrorBar(symbol: "arrow.down.right.and.arrow.up.left", help: "Back to the notch",
                      action: { BigMirror.shared.hide() })
        }
        .scaleEffect(shown ? 1 : 0.6, anchor: .top)
        .opacity(shown ? 1 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if !holding { holding = true; feed.acquire() }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.78)) { shown = true }
        }
        .onDisappear { letGo() }
        .onReceive(NotificationCenter.default.publisher(for: BigMirror.closing)) { _ in
            withAnimation(.easeIn(duration: 0.25)) { shown = false }
            letGo()
        }
    }
}
