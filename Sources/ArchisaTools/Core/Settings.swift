import AppKit
import SwiftUI
import Carbon

enum ToolID: String, CaseIterable, Codable, Identifiable, Hashable {
    // Order here is the default order on the half circle.
    case timer, nowPlaying, notes, clipboard, shelf, keepAwake, mirror
    case textGrab, colorPicker
    case pdfMerge, pdfSign, convert, compress

    var id: String { rawValue }

    var title: String {
        switch self {
        case .timer: return "Timer"
        case .nowPlaying: return "Now Playing"
        case .notes: return "Quick Notes"
        case .clipboard: return "Clipboard"
        case .shelf: return "Shelf"
        case .keepAwake: return "Keep Awake"
        case .mirror: return "Mirror"
        case .textGrab: return "Text Grab"
        case .colorPicker: return "Color Picker"
        case .pdfMerge: return "PDF Merge"
        case .pdfSign: return "PDF Sign"
        case .convert: return "Convert"
        case .compress: return "Compress"
        }
    }

    /// Tools that live inside a group's half circle instead of on the home one.
    var group: ToolGroup? {
        switch self {
        case .textGrab, .colorPicker: return .screen
        case .pdfMerge, .pdfSign, .convert, .compress: return .files
        default: return nil
        }
    }

    /// A plain SF Symbol, drawn small and in one colour.
    var symbol: String {
        switch self {
        case .timer: return "timer"
        case .nowPlaying: return "music.note"
        case .notes: return "note.text"
        case .clipboard: return "list.clipboard"
        case .shelf: return "tray"
        case .keepAwake: return "cup.and.saucer"
        case .mirror: return "oval.portrait"
        case .textGrab: return "text.viewfinder"
        case .colorPicker: return "eyedropper"
        case .pdfMerge: return "doc.on.doc"
        case .pdfSign: return "signature"
        case .convert: return "arrow.triangle.2.circlepath"
        case .compress: return "arrow.down.right.and.arrow.up.left"
        }
    }
}

/// A group of tools that opens its own half circle.
enum ToolGroup: String, CaseIterable, Hashable {
    case screen, files

    var title: String { self == .files ? "File Tools" : "Screen Tools" }
    var symbol: String { self == .files ? "folder" : "macwindow" }
    var tools: [ToolID] { ToolID.allCases.filter { $0.group == self } }
}

enum Route: Hashable {
    case home
    /// A group's half circle (File Tools, Screen Tools).
    case group(ToolGroup)
    case settings
    case tool(ToolID)
}

extension Route {
    var isGroup: Bool { if case .group = self { return true } else { return false } }
}

/// A global keyboard shortcut, stored with Carbon key codes / modifier masks.
struct HotkeyCombo: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var key: String

    init(keyCode: UInt32, modifiers: UInt32, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    /// Builds a combo from a key press. Needs at least one of ⌘ ⌥ ⌃ so it can't swallow normal typing.
    init?(event: NSEvent) {
        let f = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard f.contains(.command) || f.contains(.option) || f.contains(.control) else { return nil }
        var m: UInt32 = 0
        if f.contains(.command) { m |= UInt32(cmdKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.control) { m |= UInt32(controlKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        keyCode = UInt32(event.keyCode)
        modifiers = m
        key = HotkeyCombo.name(for: event)
    }

    static func name(for event: NSEvent) -> String {
        switch Int(event.keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        default: return (event.charactersIgnoringModifiers ?? "?").uppercased()
        }
    }

    var symbols: [String] {
        var s: [String] = []
        if modifiers & UInt32(controlKey) != 0 { s.append("⌃") }
        if modifiers & UInt32(optionKey) != 0 { s.append("⌥") }
        if modifiers & UInt32(shiftKey) != 0 { s.append("⇧") }
        if modifiers & UInt32(cmdKey) != 0 { s.append("⌘") }
        return s
    }

    var parts: [String] { symbols + [key] }
    var display: String { symbols.joined() + (key.count > 1 ? " " + key : key) }

    // ⌃⌥ defaults avoid clashing with built-in shortcuts
    // (⌥⌘Space is Finder search, ⌥⌘V is Finder's "move here").
    static let panelDefault = HotkeyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey), key: "Space")
    static let grabDefault = HotkeyCombo(keyCode: UInt32(kVK_ANSI_G), modifiers: UInt32(controlKey | optionKey), key: "G")
    static let clipDefault = HotkeyCombo(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(controlKey | optionKey), key: "V")
}

/// Every user preference, saved to UserDefaults as soon as it changes.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private static let defaults = UserDefaults.standard

    // Appearance
    /// Your name, shown as "<name>'s Tools". Starts as the first name on this Mac's account.
    @Published var ownerName: String { didSet { save("ownerName", ownerName) } }

    /// The title on the home page, e.g. "Archisa's Tools".
    var toolsTitle: String {
        let name = ownerName.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "My Tools" : "\(name)\u{2019}s Tools"
    }

    /// Light glass with black text (default) or dark glass with white text.
    @Published var lightMode: Bool {
        didSet {
            save("lightMode", lightMode)
            // Swap the background tint along with the mode if it's still a default.
            if lightMode && bgTint.uppercased() == "#1C1C1E" { bgTint = "#FFFFFF" }
            if !lightMode && bgTint.uppercased() == "#FFFFFF" { bgTint = "#1C1C1E" }
        }
    }
    var defaultBackground: String { lightMode ? "#FFFFFF" : "#1C1C1E" }
    @Published var bgTint: String { didSet { save("bgTint", bgTint) } }
    @Published var tileTint: String { didSet { save("tileTint", tileTint) } }
    @Published var accent: String { didSet { save("accent", accent) } }
    @Published var transparency: Double { didSet { save("transparency", transparency) } }
    @Published var blur: Double { didSet { save("blur", blur) } }
    @Published var corners: Int { didSet { save("corners", corners) } }

    // Shortcuts
    @Published var panelHotkey: HotkeyCombo { didSet { saveCodable("panelHotkey", panelHotkey) } }
    @Published var grabHotkey: HotkeyCombo { didSet { saveCodable("grabHotkey", grabHotkey) } }
    @Published var clipHotkey: HotkeyCombo { didSet { saveCodable("clipHotkey", clipHotkey) } }

    // Behavior
    @Published var showHoverArrow: Bool { didSet { save("showHoverArrow", showHoverArrow) } }
    /// Moving the pointer into the notch opens the panel, no click needed.
    @Published var hoverOpens: Bool { didSet { save("hoverOpens", hoverOpens) } }
    @Published var shiftRing: Bool { didSet { save("shiftRing", shiftRing) } }
    /// 0 = never, 1 = after 1 hour, 2 = after 1 day
    @Published var shelfAutoClear: Int { didSet { save("shelfAutoClear", shelfAutoClear) } }
    /// 0 = same folder, 1 = Desktop, 2 = same folder + put on Shelf
    @Published var convertDestination: Int { didSet { save("convertDestination", convertDestination) } }
    /// Where the Clipboard's save button puts things. Asked for the first time, then remembered.
    @Published var clipSaveFolder: String? { didSet { AppSettings.defaults.set(clipSaveFolder, forKey: "clipSaveFolder") } }

    // Timer
    @Published var timerInNotch: Bool { didSet { save("timerInNotch", timerInNotch) } }
    @Published var chime: Bool { didSet { save("chime", chime) } }
    @Published var focusMin: Int { didSet { save("focusMin", focusMin) } }
    @Published var shortMin: Int { didSet { save("shortMin", shortMin) } }
    @Published var longMin: Int { didSet { save("longMin", longMin) } }

    // Home grid
    @Published var toolOrder: [ToolID] { didSet { saveCodable("toolOrder", toolOrder) } }
    @Published var hiddenTools: Set<ToolID> { didSet { saveCodable("hiddenTools", hiddenTools) } }
    /// The colour of the Mirror's ornate frame.
    @Published var mirrorFrame: String { didSet { save("mirrorFrame", mirrorFrame) } }
    static let defaultMirrorFrame = "#C9A227"
    /// Mirror look: a plain camera view (default) or the fancy hand mirror with sparkles.
    @Published var mirrorFancy: Bool { didSet { save("mirrorFancy", mirrorFancy) } }
    /// Border colour of the plain camera view.
    @Published var cameraFrame: String { didSet { save("cameraFrame", cameraFrame) } }
    static let defaultCameraFrame = "#1C1C1E"
    static let cameraFrameChoices = ["#1C1C1E", "#C4C7CE", "#C9A227", "#F2F2F7", "#0A84FF", "#BF5AF2", "#FF375F", "#30D158"]

    var cornerRadius: CGFloat { [16, 26, 34][max(0, min(2, corners))] }
    /// How strongly the background tint covers the blur. Higher transparency = more see-through.
    var tintOpacity: Double {
        // A curve rather than a straight line: the top half of the slider gets
        // noticeably clearer, and 100% is almost pure glass.
        let rest = pow(1 - min(max(transparency, 0), 1), 1.6)
        return lightMode ? 0.04 + 0.82 * rest : 0.03 + 0.82 * rest
    }
    var accentColor: Color { Color(hex: accent) }

    private init() {
        let d = AppSettings.defaults
        ownerName = d.string(forKey: "ownerName")
            ?? NSFullUserName().split(separator: " ").first.map(String.init) ?? ""
        let light = d.object(forKey: "lightMode") as? Bool ?? true
        lightMode = light
        bgTint = d.string(forKey: "bgTint") ?? (light ? "#FFFFFF" : "#1C1C1E")
        tileTint = d.string(forKey: "tileTint") ?? "#FFFFFF"
        accent = d.string(forKey: "accent") ?? "#0A84FF"
        transparency = d.object(forKey: "transparency") as? Double ?? 0.72
        blur = d.object(forKey: "blur") as? Double ?? 0.8
        corners = d.object(forKey: "corners") as? Int ?? 1
        panelHotkey = AppSettings.load("panelHotkey", HotkeyCombo.panelDefault)
        grabHotkey = AppSettings.load("grabHotkey", HotkeyCombo.grabDefault)
        clipHotkey = AppSettings.load("clipHotkey", HotkeyCombo.clipDefault)
        showHoverArrow = d.object(forKey: "showHoverArrow") as? Bool ?? true
        hoverOpens = d.object(forKey: "hoverOpens") as? Bool ?? true
        shiftRing = d.object(forKey: "shiftRing") as? Bool ?? true
        shelfAutoClear = d.object(forKey: "shelfAutoClear") as? Int ?? 1
        convertDestination = d.object(forKey: "convertDestination") as? Int ?? 0
        clipSaveFolder = d.string(forKey: "clipSaveFolder")
        timerInNotch = d.object(forKey: "timerInNotch") as? Bool ?? true
        chime = d.object(forKey: "chime") as? Bool ?? true
        focusMin = d.object(forKey: "focusMin") as? Int ?? 25
        shortMin = d.object(forKey: "shortMin") as? Int ?? 5
        longMin = d.object(forKey: "longMin") as? Int ?? 15
        var order = AppSettings.load("toolOrder", ToolID.allCases)
        let missing = ToolID.allCases.filter { !order.contains($0) }
        if !missing.isEmpty {
            // New tools from an update: loose ones go before the groups, grouped ones join their group.
            order = order.filter { $0.group == nil } + missing.filter { $0.group == nil }
                + order.filter { $0.group != nil } + missing.filter { $0.group != nil }
        }
        toolOrder = order
        mirrorFrame = d.string(forKey: "mirrorFrame") ?? AppSettings.defaultMirrorFrame
        mirrorFancy = d.object(forKey: "mirrorFancy") as? Bool ?? false
        cameraFrame = d.string(forKey: "cameraFrame") ?? AppSettings.defaultCameraFrame
        hiddenTools = AppSettings.load("hiddenTools", Set<ToolID>())
    }

    func resetAppearance() {
        bgTint = defaultBackground; tileTint = "#FFFFFF"; accent = "#0A84FF"
        transparency = 0.72; blur = 0.8; corners = 1
    }

    private func save(_ key: String, _ value: Any) { AppSettings.defaults.set(value, forKey: key) }

    private func saveCodable<T: Encodable>(_ key: String, _ value: T) {
        AppSettings.defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func load<T: Decodable>(_ key: String, _ fallback: T) -> T {
        guard let data = defaults.data(forKey: key),
              let value = try? JSONDecoder().decode(T.self, from: data) else { return fallback }
        return value
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        let v = UInt64(s, radix: 16) ?? 0x1C1C1E
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: 1)
    }

    var hexString: String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "#000000" }
        return String(format: "#%02X%02X%02X",
                      Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()),
                      Int((c.blueComponent * 255).rounded()))
    }
}

/// Folder for app data: ~/Library/Application Support/ArchisaTools
enum AppPaths {
    static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("ArchisaTools", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

func formatBytes(_ n: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
}

func fileSize(_ url: URL) -> Int64 {
    Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
}

func shortAgo(_ date: Date) -> String {
    let s = Int(Date().timeIntervalSince(date))
    if s < 60 { return "just now" }
    if s < 3600 { return "\(s / 60) min" }
    if s < 86400 { return "\(s / 3600) hr" }
    return "\(s / 86400) d"
}
