import SwiftUI
import AppKit

final class ConvertModel: ObservableObject {
    static let shared = ConvertModel()

    @Published var file: URL?
    @Published var formats: [Format] = []
    @Published var selected: Format?
    @Published var quality = 0.85
    @Published var resize: Resize = .original
    @Published var busy = false
    @Published var info = ""

    func load(_ url: URL) {
        file = url
        formats = Converter.targets(for: url)
        selected = formats.first { Converter.isAvailable($0) }
        let kind = Converter.kind(of: url)
        var parts = [kind.rawValue]
        if kind == .image, let size = Converter.pixelSize(url) { parts.append("\(Int(size.width)) × \(Int(size.height))") }
        parts.append(formatBytes(fileSize(url)))
        info = parts.joined(separator: " · ")
    }
}

struct ConvertView: View {
    @ObservedObject private var model = ConvertModel.shared
    @EnvironmentObject var settings: AppSettings
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 0) {
            ToolHeader(title: "Convert")
            if let file = model.file {
                HStack(alignment: .top, spacing: 10) {
                    source(file).frame(width: 148)
                    options(file)
                }
            } else {
                DropZone(title: "Drop any file here", subtitle: "or click to choose. Images, videos, audio, PDFs and documents.",
                         symbol: "arrow.triangle.2.circlepath") {
                    if let url = $0.first { model.load(url) }
                }
            }
        }
        .frame(width: UI.width)
    }

    private func source(_ file: URL) -> some View {
        Card(padding: 10) {
            VStack(spacing: 6) {
                FileThumb(url: file, size: 76)
                Text(file.lastPathComponent).font(.app(size: 11, weight: .semibold))
                    .lineLimit(2).multilineTextAlignment(.center)
                Text(model.info).font(.app(size: 9.5)).foregroundStyle(UI.dim).multilineTextAlignment(.center)
                Label("Drop to replace", systemImage: "arrow.down.doc").font(.app(size: 9)).foregroundStyle(UI.faint)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, minHeight: 170)
        }
        .overlay(RoundedRectangle(cornerRadius: UI.radius, style: .continuous)
            .strokeBorder(targeted ? settings.accentColor : .clear, lineWidth: 1.5))
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            loadFileURLs(providers) { if let url = $0.first { model.load(url) } }
            return true
        }
    }

    private func options(_ file: URL) -> some View {
        let kind = Converter.kind(of: file)
        let lossy = ["jpg", "heic", "webp", "avif"].contains(model.selected?.ext ?? "")
        return Card(padding: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Label("Convert to", systemImage: "arrow.right").font(.app(size: 11.5, weight: .semibold))
                if model.formats.isEmpty {
                    Text("This kind of file can't be converted yet.")
                        .font(.app(size: 11)).foregroundStyle(UI.dim).padding(.top, 8)
                } else {
                    // Plain rows (not a lazy grid): the panel sizes itself to its content,
                    // and lazy grids can't be measured that way.
                    let rows = stride(from: 0, to: model.formats.count, by: 4).map {
                        Array(model.formats[$0..<min($0 + 4, model.formats.count)])
                    }
                    VStack(spacing: 6) {
                        ForEach(rows.indices, id: \.self) { r in
                            HStack(spacing: 6) {
                                ForEach(rows[r]) { f in
                                    let missing = !Converter.isAvailable(f)
                                    OptionTile(title: f.label, subtitle: missing ? Converter.unavailableReason(f) : f.hint,
                                               on: model.selected == f, disabled: missing) { model.selected = f }
                                        .frame(width: 91)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    .padding(.top, 8)
                }
                VStack(spacing: 0) {
                    if kind == .image && lossy {
                        SettingRow(label: "Quality", icon: "dial.medium") {
                            Slider(value: $model.quality, in: 0.3...1).controlSize(.small).frame(width: 150)
                            Text("\(Int(model.quality * 100))%").font(.app(size: 10.5).monospacedDigit()).foregroundStyle(UI.dim)
                                .frame(width: 32, alignment: .trailing)
                        }
                    }
                    if (kind == .image || kind == .video) && model.selected?.ext != "gif" {
                        SettingRow(label: "Size", icon: "arrow.up.left.and.arrow.down.right") {
                            Seg(options: Resize.allCases.map { ($0, $0.label) }, selection: $model.resize)
                        }
                    }
                    SettingRow(label: "Save to", icon: "folder", divider: false) {
                        Seg(options: [(0, "Same folder"), (1, "Desktop"), (2, "Shelf")], selection: $settings.convertDestination)
                    }
                }
                .padding(.top, 6)
                HStack(spacing: 6) {
                    if model.busy { ProgressView().controlSize(.mini); Text("Converting…").font(.app(size: 10.5)).foregroundStyle(UI.dim) }
                    Spacer()
                    IconButton("xmark", help: "Clear") { model.file = nil }
                    Button {
                        guard let f = model.selected else { return }
                        model.busy = true
                        QuickConvert.run(file, to: f, quality: model.quality, resize: model.resize) { _ in model.busy = false }
                    } label: { Label("Convert to \(model.selected?.label ?? "…")", systemImage: "arrow.triangle.2.circlepath") }
                    .buttonStyle(PrimaryButton())
                    .disabled(model.selected == nil || model.busy)
                }
                .padding(.top, 6)
            }
        }
    }
}

// MARK: - The ⇧ ring that appears around the cursor while you drag a file

final class RingController {
    static let shared = RingController()
    private var panel: NSPanel?
    private let size: CGFloat = 460

    var isVisible: Bool { panel?.isVisible == true }

    func show(at point: NSPoint, files: [URL]) {
        guard !isVisible, let file = files.first else { return }
        let formats = Array(Converter.targets(for: file)
            .filter { Converter.isAvailable($0) }
            .prefix(8))
        guard !formats.isEmpty else { return }

        let panel = self.panel ?? makePanel()
        self.panel = panel
        let root = RingView(file: file, formats: formats)
            .environment(\.colorScheme, .dark)
            .environmentObject(AppSettings.shared)
        panel.contentView = NSHostingView(rootView: root)
        panel.setFrame(NSRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size), display: true)
        panel.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: size, height: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.hidesOnDeactivate = false
        return p
    }
}

struct RingView: View {
    let file: URL
    let formats: [Format]
    private let center: CGFloat = 230
    private let radius: CGFloat = 150

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [.black.opacity(0.22), .clear], center: .center, startRadius: 0, endRadius: 210))
                .overlay(Circle().strokeBorder(.white.opacity(0.12), lineWidth: 1))
                .frame(width: 420, height: 420)
                .position(x: center, y: center)
            ForEach(Array(formats.enumerated()), id: \.offset) { i, format in
                RingItem(file: file, format: format).position(position(i))
            }
            HStack(spacing: 6) {
                Kbd("⇧")
                Text("\(file.lastPathComponent): release on a format").lineLimit(1)
            }
            .font(.app(size: 12))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(.black.opacity(0.55)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
            .frame(maxWidth: 420)
            .position(x: center, y: 26)
        }
        .frame(width: 460, height: 460)
    }

    private func position(_ i: Int) -> CGPoint {
        let angle = -Double.pi / 2 + Double(i) * 2 * .pi / Double(formats.count) - .pi / Double(formats.count)
        return CGPoint(x: center + radius * cos(angle), y: center + radius * sin(angle))
    }
}

private struct RingItem: View {
    @EnvironmentObject var settings: AppSettings
    let file: URL
    let format: Format
    @State private var hot = false

    var body: some View {
        VStack(spacing: 2) {
            Text(format.label).font(.app(size: 14, weight: .bold))
            Text(format.hint).font(.app(size: 9.5))
                .foregroundStyle(hot ? .white.opacity(0.85) : .white.opacity(0.6))
                .lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, 6)
        }
        .foregroundStyle(.white)
        .frame(width: hot ? 98 : 84, height: hot ? 98 : 84)
        .background(
            ZStack {
                VisualEffect()
                (hot ? settings.accentColor : Color.black.opacity(0.3))
            }
            .clipShape(Circle())
        )
        .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
        .animation(.easeOut(duration: 0.12), value: hot)
        .onDrop(of: [.fileURL], isTargeted: $hot) { _ in
            RingController.shared.hide()
            QuickConvert.run(file, to: format)
            return true
        }
    }
}
