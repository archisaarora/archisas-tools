import SwiftUI
import AppKit
import CoreText

/// The app's typeface: JetBrains Mono (bundled, SIL Open Font License).
enum AppFont {
    static let family = "JetBrains Mono"
    /// Mono letters are wider than the system font, so sizes are trimmed a little.
    static let scale: CGFloat = 0.92
    private(set) static var available = false

    /// Makes the bundled font files usable by this app (no install needed).
    static func register() {
        let fm = FileManager.default
        // Inside the .app, or next to the sources when running with `swift run`.
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
            URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("../../../Resources/Fonts").standardizedFileURL,
        ].compactMap { $0 }
        if let dir = candidates.first(where: { fm.fileExists(atPath: $0.path) }),
           let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension.lowercased() == "ttf" {
                CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
            }
        }
        available = NSFontManager.shared.availableMembers(ofFontFamily: family) != nil
    }

    static func nsFont(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let name: String
        switch weight {
        case .bold, .heavy, .black: name = "JetBrainsMono-Bold"
        case .semibold: name = "JetBrainsMono-SemiBold"
        case .medium: name = "JetBrainsMono-Medium"
        case .light: name = "JetBrainsMono-Light"
        case .ultraLight: name = "JetBrainsMono-ExtraLight"
        case .thin: name = "JetBrainsMono-Thin"
        default: name = "JetBrainsMono-Regular"
        }
        return NSFont(name: name, size: size * scale) ?? .systemFont(ofSize: size, weight: weight)
    }
}

extension Font {
    /// JetBrains Mono at the given size and weight (falls back to the system font).
    static func app(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        guard AppFont.available else { return .system(size: size, weight: weight) }
        return .custom(AppFont.family, size: size * AppFont.scale).weight(weight)
    }
}
