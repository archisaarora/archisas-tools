import SwiftUI

private struct SizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

/// Everything drawn in the notch window. The panel is one shape that grows out
/// of the notch when it opens and shrinks back into it when it closes.
struct RootView: View {
    @EnvironmentObject var state: PanelState
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var timer: TimerModel
    /// When true, the view is only used to measure the panel's size.
    var measuring = false

    var body: some View {
        if measuring {
            stack.environment(\.colorScheme, settings.lightMode ? .light : .dark)
        } else {
            stack
                .background(GeometryReader { g in Color.clear.preference(key: SizeKey.self, value: g.size) })
                .onPreferenceChange(SizeKey.self) { size in state.size = size }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .environment(\.colorScheme, settings.lightMode ? .light : .dark)
                .tint(settings.accentColor)
                .foregroundStyle(Color.ink.opacity(0.9))
                .font(.app(size: 12))
                .symbolRenderingMode(.monochrome)
                .id(settings.lightMode) // redraw everything when switching light/dark
                .animation(UI.openSpring, value: state.mode)
                .animation(UI.spring, value: state.route)
                .animation(UI.spring, value: state.toast?.id)
                .animation(UI.spring, value: state.settingsTab)
        }
    }

    /// The home page is a half circle; every other page is a rounded rectangle.
    private var semicircle: Bool { state.mode == .open && (state.route == .home || state.route.isGroup) && state.toast == nil }

    /// The Mirror floats on its own, with no panel behind it.
    private var bare: Bool { state.mode == .open && state.route == .tool(.mirror) && state.toast == nil }

    private var expanded: Bool { state.mode == .open || state.mode == .toast || state.mode == .shelfDrop }

    private var stack: some View {
        VStack(spacing: 5) {
            Island(expanded: expanded, semicircle: semicircle, bare: bare) { islandContent }
            if state.mode == .hint {
                HintArrow()
                    .transition(.asymmetric(insertion: .offset(y: -10).combined(with: .opacity),
                                            removal: .opacity))
            }
        }
        .fixedSize()
    }

    @ViewBuilder private var islandContent: some View {
        switch state.mode {
        case .hidden, .hint:
            if timer.showsWings {
                NotchWings()
            } else {
                Color.clear.frame(width: state.notch.rect.width, height: state.notch.rect.height)
            }
        case .open:
            VStack(spacing: 0) {
                routeView
                    .id(state.route)
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                if let toast = state.toast {
                    ToastBanner(toast: toast).padding(.top, 10).transition(.opacity)
                }
            }
            .transition(.opacity)
        case .shelfDrop:
            ShelfDropView().transition(.opacity)
        case .toast:
            Group {
                if let toast = state.toast { ToastBanner(toast: toast, compact: true) }
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder private var routeView: some View {
        switch state.route {
        case .home: HomeView()
        case .group(let g): GroupView(group: g)
        case .settings: SettingsView()
        case .tool(let tool):
            switch tool {
            case .timer: TimerView()
            case .textGrab: TextGrabView()
            case .nowPlaying: NowPlayingView()
            case .notes: NotesView()
            case .keepAwake: KeepAwakeView()
            case .mirror: MirrorView()
            case .colorPicker: ColorPickerView()
            case .clipboard: ClipboardView()
            case .shelf: ShelfView()
            case .pdfMerge: PDFMergeView()
            case .pdfSign: PDFSignView()
            case .convert: ConvertView()
            case .compress: CompressView()
            }
        }
    }
}

/// The notch outline: flush with the top of the screen, with small inward curves
/// ("shoulders") where it meets the menu bar and soft continuous corners at the bottom.
struct NotchShape: Shape {
    var bottomRadius: CGFloat
    var shoulder: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(bottomRadius, shoulder) }
        set { bottomRadius = newValue.first; shoulder = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let s = max(0, min(shoulder, w / 4))
        let r = max(0, min(bottomRadius, (w - 2 * s) / 2, h - s))
        let k: CGFloat = 0.45 // how far the curve handles reach; lower = smoother, more "squircle"
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: w, y: 0))
        p.addQuadCurve(to: CGPoint(x: w - s, y: s), control: CGPoint(x: w - s, y: 0))
        p.addLine(to: CGPoint(x: w - s, y: h - r))
        p.addCurve(to: CGPoint(x: w - s - r, y: h),
                   control1: CGPoint(x: w - s, y: h - r * k), control2: CGPoint(x: w - s - r * k, y: h))
        p.addLine(to: CGPoint(x: s + r, y: h))
        p.addCurve(to: CGPoint(x: s, y: h - r),
                   control1: CGPoint(x: s + r * k, y: h), control2: CGPoint(x: s, y: h - r * k))
        p.addLine(to: CGPoint(x: s, y: s))
        p.addQuadCurve(to: CGPoint(x: 0, y: 0), control: CGPoint(x: s, y: 0))
        p.closeSubpath()
        return p
    }
}

/// The glass panel. Collapsed, it is exactly the notch (black). Expanded, it is glass.
struct Island<Content: View>: View {
    @EnvironmentObject var state: PanelState
    @EnvironmentObject var settings: AppSettings
    let expanded: Bool
    var semicircle = false
    var bare = false
    @ViewBuilder var content: Content

    private var shoulder: CGFloat { UI.shoulder }

    var body: some View {
        let n = state.notch
        let r = bare ? 0 : expanded ? (semicircle ? UI.semicircleRadius : settings.cornerRadius) : min(10, n.rect.height / 2)
        let s = expanded && !bare ? shoulder : 0
        let shape = NotchShape(bottomRadius: r, shoulder: s)
        VStack(spacing: 0) {
            if expanded { Color.clear.frame(height: n.rect.height + 4) }
            content
        }
        .padding(.horizontal, expanded ? 14 + s : 0)
        .padding(.bottom, expanded ? 14 : 0)
        .frame(minWidth: n.rect.width, minHeight: n.rect.height, alignment: .top)
        .background(background(radius: r, shoulder: s, notch: n).opacity(bare ? 0 : 1))
        .clipShape(shape)
        .overlay(shape.stroke(Color.ink.opacity(expanded && !bare ? (UI.light ? 0.08 : 0.16) : 0), lineWidth: 0.5))
    }

    private func background(radius: CGFloat, shoulder: CGFloat, notch: NotchGeometry) -> some View {
        ZStack(alignment: .top) {
            // The frosted blur, then your background colour on top of it.
            Frost(light: settings.lightMode, amount: settings.blur)
                .padding(.horizontal, shoulder)
                .opacity(expanded ? 1 : 0)
            Color(hex: settings.bgTint).opacity(expanded ? settings.tintOpacity : 0)
                .padding(.horizontal, shoulder)
            // Dark mode: black at the top so the panel melts into the notch and menu bar.
            LinearGradient(colors: [.black, .black.opacity(0.85), .black.opacity(0)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: notch.rect.height + 18)
                .opacity(expanded && !settings.lightMode ? 1 : 0)
            // Collapsed: a black notch-shaped cap (invisible on Macs with a notch).
            Color.black.opacity(expanded ? 0 : (notch.hasNotch ? 1 : 0))
        }
    }
}

/// The small glass arrow that appears when you hover the notch.
struct HintArrow: View {
    @State private var hover = false

    var body: some View {
        Image(systemName: "chevron.compact.down")
            .font(.app(size: 15, weight: .medium))
            .foregroundStyle(Color.ink.opacity(hover ? 1 : 0.8))
            .frame(width: 56, height: 20)
            .background(ZStack {
                Frost(light: UI.light, amount: 1)
                (UI.light ? Color.white.opacity(0.5) : Color.black.opacity(0.25))
            }
            .clipShape(Capsule()))
            .overlay(Capsule().strokeBorder(Color.ink.opacity(UI.light ? 0.12 : 0.25), lineWidth: 0.5))
            .contentShape(Capsule())
            .onHover { hover = $0 }
            // Only the capsule itself responds to clicks and pulls.
            .onTapGesture { PanelController.shared.open() }
            .gesture(DragGesture(minimumDistance: 3).onChanged { v in
                if v.translation.height > 10 { PanelController.shared.open() }
            })
            .padding(.bottom, 26) // room below so the arrow stays visible while you reach for it
            .padding(.horizontal, 30)
    }
}

struct ToastBanner: View {
    @EnvironmentObject var state: PanelState
    let toast: Toast
    var compact = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(toast.title).font(.app(size: 12, weight: .semibold))
                if let detail = toast.detail {
                    Text(detail).font(.app(size: 10.5)).foregroundStyle(UI.dim)
                        .lineLimit(3)
                        .frame(maxWidth: 340, alignment: .leading)
                }
            }
            Spacer(minLength: 8)
            if let undo = toast.undo {
                Button("Undo") { undo(); state.toast = nil; if state.mode == .toast { state.mode = .hidden } }
                    .buttonStyle(PillButton())
            }
            if let url = toast.reveal {
                Button { revealInFinder(url) } label: { Label("Show", systemImage: "folder") }
                    .buttonStyle(PillButton())
            }
        }
        .padding(compact ? 2 : 10)
        .frame(width: compact ? 320 : nil)
        .background(compact ? nil : RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(hex: AppSettings.shared.tileTint).opacity(UI.tile)))
    }
}
