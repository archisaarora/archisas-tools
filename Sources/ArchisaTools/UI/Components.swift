import SwiftUI
import AppKit
import UniformTypeIdentifiers
import QuickLookThumbnailing

// Small building blocks shared by every screen.

enum UI {
    /// Every page is this wide, so moving between pages only changes the height.
    static let width: CGFloat = 560
    /// The spring used for opening, closing and moving between pages.
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.86)
    /// A quicker spring just for the panel opening and closing.
    static let openSpring = Animation.spring(response: 0.3, dampingFraction: 0.86)
    static let radius: CGFloat = 14
    /// The small inward curves where the panel meets the menu bar.
    static let shoulder: CGFloat = 9
    /// Radius of the half-circle home: half the panel body's width.
    static var semicircleRadius: CGFloat { (width + 28) / 2 }
    static var light: Bool { AppSettings.shared.lightMode }
    static var faint: Color { Color.ink.opacity(light ? 0.45 : 0.4) }
    static var dim: Color { Color.ink.opacity(light ? 0.62 : 0.6) }
    static var line: Color { light ? Color.black.opacity(0.1) : Color.white.opacity(0.13) }
    /// How strongly the square/card tint shows.
    static var tile: Double { light ? 0.5 : 0.08 }
    static var tileHover: Double { light ? 0.75 : 0.14 }
}

extension Color {
    /// Text and icon colour: black on light glass, white on dark glass.
    static var ink: Color { AppSettings.shared.lightMode ? .black : .white }
    /// The recessed background behind text fields and segmented controls.
    static var well: Color { AppSettings.shared.lightMode ? Color.black.opacity(0.06) : Color.black.opacity(0.22) }
    /// The selected segment in a segmented control.
    static var segOn: Color { AppSettings.shared.lightMode ? Color.white : Color.white.opacity(0.16) }
}

/// Older macOS blur (used before macOS 26, which has Liquid Glass).
struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

/// The frosted blur behind the panel. It uses the classic macOS blur with a fixed
/// light or dark look. (Liquid Glass re-tints itself based on whatever is behind it,
/// which made text unreadable over some windows.) `amount` fades the blur in and out.
struct Frost: NSViewRepresentable {
    var light: Bool
    var amount: Double

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.blendingMode = .behindWindow
        v.state = .active
        update(v)
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) { update(v) }

    private func update(_ v: NSVisualEffectView) {
        v.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        v.material = light ? .popover : .hudWindow
        v.alphaValue = CGFloat(min(max(amount, 0), 1))
    }
}

struct Card<Content: View>: View {
    @EnvironmentObject var settings: AppSettings
    var padding: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: UI.radius, style: .continuous)
                .fill(Color(hex: settings.tileTint).opacity(UI.tile)))
            .overlay(RoundedRectangle(cornerRadius: UI.radius, style: .continuous)
                .strokeBorder(UI.line, lineWidth: 0.5))
    }
}

struct PrimaryButton: ButtonStyle {
    var full = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.app(size: 11.5, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 13).padding(.vertical, 6)
            .frame(maxWidth: full ? .infinity : nil)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(AppSettings.shared.accentColor))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

struct GhostButton: ButtonStyle {
    var full = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.app(size: 11.5, weight: .medium))
            .foregroundStyle(Color.ink.opacity(0.94))
            .lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .frame(maxWidth: full ? .infinity : nil)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.ink.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UI.line, lineWidth: 0.5))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

/// Small text buttons ("Clear", "Place").
struct PillButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.app(size: 11, weight: .medium))
            .foregroundStyle(Color.ink.opacity(0.7))
            .lineLimit(1)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.ink.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(UI.line, lineWidth: 0.5))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

/// A small round button with one line icon (back, settings, close).
struct IconButton: View {
    let symbol: String
    var help: String = ""
    let action: () -> Void
    @State private var hover = false

    init(_ symbol: String, help: String = "", action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Symbol(symbol, size: 11, weight: .medium, color: Color.ink.opacity(hover ? 0.95 : 0.7))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.ink.opacity(hover ? 0.14 : 0.08)))
                .overlay(Circle().strokeBorder(UI.line, lineWidth: 0.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hover = $0 }
    }
}

/// An SF Symbol drawn as a pre-coloured image. Some symbols on macOS 26 otherwise pick
/// their own colours (and can come out white on light glass); this always uses ours.
struct Symbol: View {
    let name: String
    var size: CGFloat = 11
    var weight: NSFont.Weight = .regular
    var color: Color = UI.dim

    init(_ name: String, size: CGFloat = 11, weight: NSFont.Weight = .regular, color: Color = UI.dim) {
        self.name = name
        self.size = size
        self.weight = weight
        self.color = color
    }

    var body: some View {
        if let image = Symbol.render(name, size: size, weight: weight, color: NSColor(color)) {
            Image(nsImage: image)
        } else {
            Image(systemName: name).font(.app(size: size)).foregroundStyle(color)
        }
    }

    static func render(_ name: String, size: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }
}

/// A plain icon in front of a label. One colour, small, no background.
struct Glyph: View {
    let symbol: String
    var size: CGFloat = 11
    var body: some View {
        Symbol(symbol, size: size, color: Color.ink.opacity(0.55))
            .frame(width: size + 6)
    }
}

struct Seg<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T
    var symbols: [String] = []

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { i in
                let value = options[i].0
                let on = value == selection
                HStack(spacing: 4) {
                    if i < symbols.count {
                        Symbol(symbols[i], size: 9.5, color: on ? Color.ink : UI.dim)
                    }
                    if !options[i].1.isEmpty { Text(options[i].1).lineLimit(1).fixedSize() }
                }
                .font(.app(size: 10.5, weight: on ? .medium : .regular))
                .foregroundStyle(on ? Color.ink : UI.dim)
                .padding(.horizontal, 9).padding(.vertical, 3.5)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(on ? Color.segOn : .clear)
                    .shadow(color: .black.opacity(on && UI.light ? 0.12 : 0), radius: 1, y: 0.5))
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { selection = value } }
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.well))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UI.line, lineWidth: 0.5))
    }
}

struct Kbd: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.app(size: 10, weight: .semibold))
            .padding(.horizontal, 4)
            .frame(minWidth: 18, minHeight: 18)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.ink.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(UI.line, lineWidth: 0.5))
    }
}

struct Keys: View {
    let parts: [String]
    var body: some View {
        HStack(spacing: 3) { ForEach(parts, id: \.self) { Kbd($0) } }
    }
}

struct SettingRow<Trailing: View>: View {
    let label: String
    var icon: String? = nil
    var divider = true
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if let icon { Glyph(symbol: icon) }
                Text(label).font(.app(size: 11.5)).lineLimit(1)
                Spacer(minLength: 8)
                trailing
            }
            .frame(minHeight: 22)
            .padding(.vertical, 5)
            if divider { Rectangle().fill(UI.line).frame(height: 0.5) }
        }
    }
}

struct MacSwitch: View {
    @Binding var isOn: Bool
    var body: some View {
        Toggle("", isOn: $isOn)
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.mini)
            .tint(Color(hex: "#34C759"))
    }
}

/// A selectable option square, used for formats, presets and size limits.
struct OptionTile: View {
    let title: String
    let subtitle: String
    let on: Bool
    var disabled = false
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.app(size: 12, weight: .semibold)).lineLimit(1)
                .foregroundStyle(on ? Color.white : Color.ink)
            Text(subtitle).font(.app(size: 9.5))
                .foregroundStyle(on ? Color.white.opacity(0.85) : UI.faint)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(on ? AppSettings.shared.accentColor : Color.ink.opacity(UI.light ? 0.05 : 0.07)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .strokeBorder(on ? .clear : UI.line, lineWidth: 0.5))
        .opacity(disabled ? 0.4 : 1)
        .contentShape(Rectangle())
        .onTapGesture { if !disabled { withAnimation(.easeOut(duration: 0.15)) { action() } } }
    }
}

/// A row of Mac colours plus a colour well that opens the full macOS colour picker.
struct ColorChooser: View {
    @Binding var hex: String
    let first: String
    /// Replaces the usual colour circles, e.g. black / silver / gold for the camera frame.
    var choices: [String]? = nil
    static let macColors = ["#0A84FF", "#BF5AF2", "#FF375F", "#FF9F0A", "#FFD60A", "#30D158", "#64D2FF"]

    private var presets: [String] { choices ?? ([first] + ColorChooser.macColors) }
    private var isCustom: Bool { !presets.contains { $0.uppercased() == hex.uppercased() } }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(presets, id: \.self) { c in
                let on = hex.uppercased() == c.uppercased()
                Circle().fill(Color(hex: c))
                    .frame(width: 15, height: 15)
                    .overlay(Circle().strokeBorder(Color.ink.opacity(0.3), lineWidth: 0.5))
                    .overlay(Circle().stroke(Color.ink.opacity(0.8), lineWidth: on ? 1.5 : 0).padding(-2.5))
                    .contentShape(Circle())
                    .onTapGesture { hex = c }
            }
            Rectangle().fill(UI.line).frame(width: 0.5, height: 14).padding(.horizontal, 1)
            // The colour well: a rainbow ring around your current colour.
            Circle()
                .fill(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
                .frame(width: 17, height: 17)
                .overlay(Circle().fill(Color(hex: hex)).padding(3.5))
                .overlay(Circle().stroke(Color.ink.opacity(0.8), lineWidth: isCustom ? 1.5 : 0).padding(-2.5))
                .contentShape(Circle())
                .onTapGesture { ColorPanelBridge.shared.open(hex: hex) { hex = $0 } }
                .help("Pick any colour")
        }
    }
}

/// Opens the standard macOS colour panel above the notch panel and reports picks.
final class ColorPanelBridge: NSObject {
    static let shared = ColorPanelBridge()
    private var onChange: ((String) -> Void)?

    func open(hex: String, onChange: @escaping (String) -> Void) {
        self.onChange = onChange
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.color = NSColor(Color(hex: hex))
        panel.setTarget(self)
        panel.setAction(#selector(changed(_:)))
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.hidesOnDeactivate = false
        panel.collectionBehavior.insert(.canJoinAllSpaces)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func changed(_ sender: NSColorPanel) {
        onChange?(Color(nsColor: sender.color).hexString)
    }
}

struct ToolHeader<Trailing: View>: View {
    @EnvironmentObject var state: PanelState
    let title: String
    @ViewBuilder var trailing: Trailing

    private var symbol: String? { ToolID.allCases.first { $0.title == title }?.symbol }
    /// Grouped tools go back to their group's half circle; everything else goes home.
    private var backGroup: ToolGroup? {
        if case .tool(let t) = state.route { return t.group }
        return nil
    }

    var body: some View {
        HStack(spacing: 8) {
            IconButton("chevron.left", help: backGroup?.title ?? "All tools") {
                state.route = backGroup.map { .group($0) } ?? .home
            }
            if let symbol { Symbol(symbol, size: 11.5) }
            Text(title).font(.app(size: 12.5, weight: .semibold))
            Spacer(minLength: 8)
            trailing
        }
        .frame(height: 24)
        .padding(.bottom, 10)
    }
}

extension ToolHeader where Trailing == EmptyView {
    init(title: String) {
        self.title = title
        self.trailing = EmptyView()
    }
}

/// A dashed area that takes dropped files, or opens a file picker when clicked.
struct DropZone: View {
    let title: String
    let subtitle: String
    var types: [UTType] = []
    var height: CGFloat = 120
    var symbol = "arrow.down.doc"
    let onFiles: ([URL]) -> Void
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol).font(.app(size: 16, weight: .light)).foregroundStyle(UI.dim)
                .padding(.bottom, 2)
            Text(title).font(.app(size: 12, weight: .semibold))
            Text(subtitle).font(.app(size: 10.5)).foregroundStyle(UI.faint).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(RoundedRectangle(cornerRadius: UI.radius, style: .continuous)
            .fill(targeted ? AppSettings.shared.accentColor.opacity(0.22) : Color.ink.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: UI.radius, style: .continuous)
            .strokeBorder(targeted ? AppSettings.shared.accentColor : Color.ink.opacity(0.22),
                          style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
        .contentShape(Rectangle())
        .onTapGesture {
            let urls = chooseFiles(types)
            if !urls.isEmpty { onFiles(urls) }
        }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            loadFileURLs(providers, onFiles)
            return true
        }
    }
}

/// Real previews of files (PDF pages, photos, video frames) through Quick Look.
struct FileThumb: View {
    let url: URL
    var size: CGFloat = 64
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().aspectRatio(contentMode: .fit)
            }
        }
        .frame(width: size, height: size)
        .task(id: url) {
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size),
                                                       scale: 2, representationTypes: .thumbnail)
            image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }
    }
}

/// Drag-to-reorder for any list of items (home grid squares, merge order).
struct ReorderDelegate<T: Equatable>: DropDelegate {
    let item: T
    @Binding var items: [T]
    @Binding var dragging: T?

    func dropEntered(info: DropInfo) {
        guard let d = dragging, d != item,
              let from = items.firstIndex(of: d),
              let to = items.firstIndex(of: item) else { return }
        withAnimation(.easeOut(duration: 0.15)) {
            items.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

func loadFileURLs(_ providers: [NSItemProvider], _ done: @escaping ([URL]) -> Void) {
    let group = DispatchGroup()
    let lock = NSLock()
    var urls: [URL] = []
    for p in providers where p.canLoadObject(ofClass: URL.self) {
        group.enter()
        _ = p.loadObject(ofClass: URL.self) { url, _ in
            if let url {
                lock.lock(); urls.append(url); lock.unlock()
            }
            group.leave()
        }
    }
    group.notify(queue: .main) { done(urls) }
}

func chooseFiles(_ types: [UTType], multiple: Bool = true) -> [URL] {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = multiple
    panel.canChooseDirectories = false
    if !types.isEmpty { panel.allowedContentTypes = types }
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
    NSApp.activate(ignoringOtherApps: true)
    return panel.runModal() == .OK ? panel.urls : []
}

func revealInFinder(_ url: URL) {
    NSWorkspace.shared.activateFileViewerSelecting([url])
}
