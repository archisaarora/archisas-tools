import SwiftUI
import AppKit

/// Pick any colour on screen with the system magnifier, copy it, and keep recent ones.
@MainActor
final class ColorPick: ObservableObject {
    static let shared = ColorPick()

    enum Style: Int, CaseIterable { case hex, rgb, hsl }

    @Published private(set) var recent: [String] {
        didSet { UserDefaults.standard.set(recent, forKey: "recentColors") }
    }
    @Published var style: Style {
        didSet { UserDefaults.standard.set(style.rawValue, forKey: "colorStyle") }
    }

    private init() {
        recent = UserDefaults.standard.stringArray(forKey: "recentColors") ?? []
        style = Style(rawValue: UserDefaults.standard.integer(forKey: "colorStyle")) ?? .hex
    }

    /// Hides the panel, shows the magnifier, copies whatever you click.
    func pick() {
        PanelController.shared.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            NSApp.activate()
            NSColorSampler().show { color in
                guard let color, let hex = ColorPick.hex(color) else { return }
                Task { @MainActor in ColorPick.shared.picked(hex) }
            }
        }
    }

    func picked(_ hex: String) {
        recent.removeAll { $0 == hex }
        recent.insert(hex, at: 0)
        if recent.count > 12 { recent.removeLast(recent.count - 12) }
        copy(hex)
    }

    func copy(_ hex: String) {
        let text = ColorPick.format(hex, style)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        PanelController.shared.showToast(Toast(title: "Copied \(text)"), duration: 2.5)
    }

    func remove(_ hex: String) { recent.removeAll { $0 == hex } }
    func clear() { recent = [] }

    // MARK: Formatting

    nonisolated static func hex(_ color: NSColor) -> String? {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        let v = [c.redComponent, c.greenComponent, c.blueComponent].map { Int(round(min(max($0, 0), 1) * 255)) }
        return String(format: "#%02X%02X%02X", v[0], v[1], v[2])
    }

    nonisolated static func rgb(_ hex: String) -> (Int, Int, Int) {
        let n = Int(hex.dropFirst(), radix: 16) ?? 0
        return (n >> 16 & 255, n >> 8 & 255, n & 255)
    }

    nonisolated static func format(_ hex: String, _ style: Style) -> String {
        let (r, g, b) = rgb(hex)
        switch style {
        case .hex: return hex
        case .rgb: return "rgb(\(r), \(g), \(b))"
        case .hsl:
            let rf = Double(r) / 255, gf = Double(g) / 255, bf = Double(b) / 255
            let mx = max(rf, gf, bf), mn = min(rf, gf, bf), l = (mx + mn) / 2, d = mx - mn
            var h = 0.0, s = 0.0
            if d > 0 {
                s = d / (1 - abs(2 * l - 1))
                switch mx {
                case rf: h = 60 * ((gf - bf) / d).truncatingRemainder(dividingBy: 6)
                case gf: h = 60 * ((bf - rf) / d + 2)
                default: h = 60 * ((rf - gf) / d + 4)
                }
                if h < 0 { h += 360 }
            }
            return "hsl(\(Int(round(h))), \(Int(round(s * 100)))%, \(Int(round(l * 100)))%)"
        }
    }
}

struct ColorPickerView: View {
    @ObservedObject private var picker = ColorPick.shared
    @State private var hovered: String?

    private var current: String? { hovered ?? picker.recent.first }

    var body: some View {
        VStack(spacing: 0) {
            ToolHeader(title: "Color Picker") {
                Seg(options: [(ColorPick.Style.hex, "HEX"), (.rgb, "RGB"), (.hsl, "HSL")], selection: $picker.style)
            }
            HStack(alignment: .top, spacing: 10) {
                Card {
                    VStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(current.map { Color(hex: $0) } ?? Color.well)
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(UI.line, lineWidth: 0.5))
                            .overlay {
                                if current == nil { Symbol("eyedropper", size: 22, color: UI.faint) }
                            }
                            .frame(width: 146, height: 78)
                        Button { picker.pick() } label: { Label("Pick a colour", systemImage: "eyedropper") }
                            .buttonStyle(PrimaryButton(full: true))
                    }
                    .frame(width: 146)
                }
                Card(padding: 10) {
                    VStack(alignment: .leading, spacing: 8) {
                        if let current {
                            ForEach(ColorPick.Style.allCases, id: \.self) { style in
                                valueRow(ColorPick.format(current, style), on: style == picker.style)
                            }
                        } else {
                            Text("Click Pick a colour, then click anywhere on screen. The colour is copied right away.")
                                .font(.app(size: 10.5)).foregroundStyle(UI.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if !picker.recent.isEmpty {
                            HStack {
                                Text("Recent").font(.app(size: 10, weight: .semibold)).foregroundStyle(UI.faint)
                                Spacer()
                                Button("Clear") { picker.clear() }.buttonStyle(PillButton())
                            }
                            .padding(.top, 2)
                            HStack(spacing: 6) {
                                ForEach(picker.recent, id: \.self) { hex in
                                    Circle().fill(Color(hex: hex))
                                        .overlay(Circle().strokeBorder(Color.ink.opacity(0.15), lineWidth: 0.5))
                                        .frame(width: 20, height: 20)
                                        .onHover { hovered = $0 ? hex : nil }
                                        .onTapGesture { picker.copy(hex) }
                                        .contextMenu { Button("Remove") { picker.remove(hex) } }
                                        .help("Click to copy \(ColorPick.format(hex, picker.style))")
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(width: UI.width)
    }

    private func valueRow(_ text: String, on: Bool) -> some View {
        HStack {
            Text(text).font(.app(size: 11.5, weight: on ? .semibold : .regular)).textSelection(.enabled)
            Spacer()
            IconButton("doc.on.doc", help: "Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                PanelController.shared.showToast(Toast(title: "Copied \(text)"), duration: 2)
            }
        }
    }
}
