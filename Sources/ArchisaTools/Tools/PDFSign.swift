import SwiftUI
import AppKit
import PDFKit

/// Your saved signature: drawn strokes, typed text in a script font, or a photo.
/// It's kept on this Mac only, in Application Support.
struct SignatureSpec: Codable {
    enum Kind: String, Codable { case drawn, typed, photo }
    var kind: Kind
    var strokes: [[CGPoint]] = []
    var text: String = ""
    var photoPath: String?

    static let ink = NSColor(red: 0.106, green: 0.165, blue: 0.42, alpha: 1)

    var image: NSImage? {
        switch kind {
        case .drawn: return SignatureSpec.render(strokes)
        case .typed: return SignatureSpec.renderText(text, font: NSFont(name: "Snell Roundhand", size: 54) ?? .systemFont(ofSize: 40))
        case .photo: return photoPath.flatMap { NSImage(contentsOfFile: $0) }
        }
    }

    static func render(_ strokes: [[CGPoint]]) -> NSImage? {
        let points = strokes.flatMap { $0 }
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return nil }
        let pad: CGFloat = 4
        let size = NSSize(width: maxX - minX + pad * 2, height: maxY - minY + pad * 2)
        // Drawn with a handler so it stays sharp (vector) when placed in the PDF.
        return NSImage(size: size, flipped: true) { _ in
            ink.setStroke()
            for stroke in strokes where !stroke.isEmpty {
                let path = NSBezierPath()
                path.lineWidth = 2.4
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.move(to: CGPoint(x: stroke[0].x - minX + pad, y: stroke[0].y - minY + pad))
                for p in stroke.dropFirst() { path.line(to: CGPoint(x: p.x - minX + pad, y: p.y - minY + pad)) }
                if stroke.count == 1 { path.line(to: CGPoint(x: stroke[0].x - minX + pad + 0.5, y: stroke[0].y - minY + pad)) }
                path.stroke()
            }
            return true
        }
    }

    static func renderText(_ text: String, font: NSFont, color: NSColor = ink) -> NSImage? {
        guard !text.isEmpty else { return nil }
        let s = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let size = s.size()
        return NSImage(size: NSSize(width: ceil(size.width) + 4, height: ceil(size.height) + 2), flipped: false) { _ in
            s.draw(at: NSPoint(x: 2, y: 1))
            return true
        }
    }
}

final class SignModel: ObservableObject {
    static let shared = SignModel()

    struct Placement: Identifiable {
        let id = UUID()
        var page: Int
        var image: NSImage
        var center: CGPoint   // 0...1, origin top-left of the page
        var width: CGFloat    // fraction of the page width
        var aspect: CGFloat { image.size.width > 0 ? image.size.height / image.size.width : 0.3 }
    }

    @Published var url: URL?
    @Published var pageIndex = 0
    @Published var pageImage: NSImage?
    @Published var thumbs: [NSImage] = []
    @Published var placements: [Placement] = []
    @Published var selected: UUID?
    @Published var signature: SignatureSpec? { didSet { saveSignature() } }
    private(set) var pdf: PDFDocument?

    private var signatureFile: URL { AppPaths.support.appendingPathComponent("signature.json") }

    init() {
        if let data = try? Data(contentsOf: signatureFile) {
            signature = try? JSONDecoder().decode(SignatureSpec.self, from: data)
        }
    }

    var pageAspect: CGFloat {
        guard let page = pdf?.page(at: pageIndex) else { return 1.294 }
        let b = page.bounds(for: .mediaBox)
        return b.width > 0 ? b.height / b.width : 1.294
    }

    func open(_ url: URL) {
        guard let doc = PDFDocument(url: url) else { return }
        self.url = url
        pdf = doc
        placements = []
        selected = nil
        thumbs = (0..<doc.pageCount).map { doc.page(at: $0)?.thumbnail(of: CGSize(width: 104, height: 136), for: .mediaBox) ?? NSImage() }
        show(page: max(0, doc.pageCount - 1)) // signature lines are usually on the last page
    }

    func show(page: Int) {
        guard let p = pdf?.page(at: page) else { return }
        pageIndex = page
        pageImage = p.thumbnail(of: CGSize(width: 800, height: 1040), for: .mediaBox)
    }

    func place(_ image: NSImage, width: CGFloat) {
        let p = Placement(page: pageIndex, image: image, center: CGPoint(x: 0.35, y: 0.82), width: width)
        placements.append(p)
        selected = p.id
    }

    func placeSignature() {
        guard let img = signature?.image else { return }
        place(img, width: 0.34)
    }

    func placeDate() {
        let f = DateFormatter()
        f.dateStyle = .short
        if let img = SignatureSpec.renderText(f.string(from: Date()), font: .systemFont(ofSize: 28), color: SignatureSpec.ink) {
            place(img, width: 0.18)
        }
    }

    func placeText(_ text: String) {
        if let img = SignatureSpec.renderText(text, font: .systemFont(ofSize: 28), color: .black) {
            place(img, width: min(0.8, 0.018 * CGFloat(text.count) + 0.06))
        }
    }

    func deleteSelected() {
        placements.removeAll { $0.id == selected }
        selected = nil
    }

    /// Writes a new PDF with your signature, dates and text drawn onto the pages.
    func save() throws -> URL {
        guard let pdf, let url else { throw ConvertError("Open a PDF first.") }
        guard !placements.isEmpty else { throw ConvertError("Place your signature on the page first.") }
        let out = Converter.uniqueURL(dir: url.deletingLastPathComponent(),
                                      base: url.deletingPathExtension().lastPathComponent + " (signed)", ext: "pdf")
        guard let ctx = CGContext(out as CFURL, mediaBox: nil, nil) else { throw ConvertError("Couldn't write the PDF.") }
        for i in 0..<pdf.pageCount {
            guard let page = pdf.page(at: i) else { continue }
            var box = page.bounds(for: .mediaBox)
            ctx.beginPage(mediaBox: &box)
            page.draw(with: .mediaBox, to: ctx)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            for p in placements where p.page == i {
                let w = p.width * box.width
                let h = w * p.aspect
                let cx = box.minX + p.center.x * box.width
                let cy = box.maxY - p.center.y * box.height
                p.image.draw(in: NSRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h))
            }
            NSGraphicsContext.restoreGraphicsState()
            ctx.endPage()
        }
        ctx.closePDF()
        return out
    }

    private func saveSignature() {
        if let signature, let data = try? JSONEncoder().encode(signature) {
            try? data.write(to: signatureFile, options: .atomic)
        }
    }
}

struct PDFSignView: View {
    @ObservedObject private var model = SignModel.shared
    @EnvironmentObject var settings: AppSettings
    @State private var textToAdd = ""

    var body: some View {
        VStack(spacing: 0) {
            ToolHeader(title: "PDF Sign") {
                if let url = model.url {
                    Text("\(url.lastPathComponent) · page \(model.pageIndex + 1) of \(model.thumbs.count)")
                        .font(.app(size: 10)).foregroundStyle(UI.faint).lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: 230, alignment: .trailing)
                }
            }
            HStack(alignment: .top, spacing: 10) {
                if model.url == nil {
                    DropZone(title: "Drop a PDF to sign", subtitle: "or click to choose", types: [.pdf], height: 318,
                             symbol: "signature") {
                        if let u = $0.first { model.open(u) }
                    }
                } else {
                    pageArea
                }
                VStack(spacing: 8) {
                    SignatureCard()
                    actions
                }
                .frame(width: 236)
            }
        }
        .frame(width: UI.width)
    }

    private var pageArea: some View {
        let maxH: CGFloat = 300
        let width: CGFloat = min(232, maxH / model.pageAspect)
        let height = width * model.pageAspect
        return Card(padding: 8) {
            HStack(alignment: .top, spacing: 8) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(0..<model.thumbs.count, id: \.self) { i in
                            Image(nsImage: model.thumbs[i]).resizable().aspectRatio(contentMode: .fit)
                                .frame(width: 30, height: 40)
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(i == model.pageIndex ? settings.accentColor : .clear, lineWidth: 1.5).padding(-2.5))
                                .opacity(i == model.pageIndex ? 1 : 0.55)
                                .onTapGesture { model.show(page: i) }
                        }
                    }
                    .padding(4)
                }
                .frame(width: 40, height: maxH)

                ZStack {
                    if let img = model.pageImage {
                        Image(nsImage: img).resizable().frame(width: width, height: height)
                    }
                    ForEach($model.placements) { $p in
                        if p.page == model.pageIndex {
                            Image(nsImage: p.image).resizable()
                                .frame(width: p.width * width, height: p.width * width * p.aspect)
                                .padding(2)
                                .overlay(RoundedRectangle(cornerRadius: 3)
                                    .strokeBorder(model.selected == p.id ? settings.accentColor : .clear, lineWidth: 1))
                                .position(x: p.center.x * width, y: p.center.y * height)
                                .gesture(DragGesture(coordinateSpace: .named("page")).onChanged { v in
                                    model.selected = p.id
                                    p.center = CGPoint(x: min(max(v.location.x / width, 0), 1),
                                                       y: min(max(v.location.y / height, 0), 1))
                                })
                                .onTapGesture { model.selected = p.id }
                        }
                    }
                }
                .frame(width: width, height: height)
                .coordinateSpace(name: "page")
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 5, y: 3)
                .frame(maxWidth: .infinity, minHeight: maxH, alignment: .top)
                .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                    loadFileURLs(providers) { if let u = $0.first { model.open(u) } }
                    return true
                }
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            Card(padding: 8) {
                VStack(spacing: 0) {
                    SettingRow(label: "Signature", icon: "signature") {
                        Button("Place") { model.placeSignature() }.buttonStyle(PillButton())
                            .disabled(model.signature == nil || model.url == nil)
                    }
                    SettingRow(label: "Date", icon: "calendar") {
                        Button("Place") { model.placeDate() }.buttonStyle(PillButton()).disabled(model.url == nil)
                    }
                    SettingRow(label: "Text", icon: "textformat", divider: model.selected != nil) {
                        TextField("Type…", text: $textToAdd)
                            .textFieldStyle(.plain).font(.app(size: 11))
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.well))
                            .frame(width: 84)
                        Button("Place") { model.placeText(textToAdd); textToAdd = "" }.buttonStyle(PillButton())
                            .disabled(textToAdd.isEmpty || model.url == nil)
                    }
                    if let id = model.selected, let i = model.placements.firstIndex(where: { $0.id == id }) {
                        SettingRow(label: "Size", icon: "arrow.up.left.and.arrow.down.right", divider: false) {
                            Slider(value: $model.placements[i].width, in: 0.06...0.9).controlSize(.mini).frame(width: 80)
                            IconButton("trash", help: "Remove") { model.deleteSelected() }.scaleEffect(0.85)
                        }
                    }
                }
            }
            HStack(spacing: 6) {
                if model.url != nil {
                    IconButton("xmark", help: "Close PDF") { model.url = nil; model.placements = [] }
                }
                Button {
                    do {
                        let out = try model.save()
                        PanelController.shared.showToast(Toast(title: "Saved \(out.lastPathComponent)", reveal: out), duration: 6)
                    } catch {
                        PanelController.shared.showToast(Toast(title: "Couldn't save", detail: error.localizedDescription))
                    }
                } label: { Label("Save signed PDF", systemImage: "square.and.arrow.down") }
                .buttonStyle(PrimaryButton(full: true))
                .disabled(model.url == nil)
            }
            Text("Drag items on the page to move them. Your original PDF isn't changed.")
                .font(.app(size: 9.5)).foregroundStyle(UI.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SignatureCard: View {
    @ObservedObject private var model = SignModel.shared
    @State private var mode: SignatureSpec.Kind = .drawn
    @State private var editing = false
    @State private var strokes: [[CGPoint]] = []
    @State private var drawing = false
    @State private var typed = ""

    var body: some View {
        Card(padding: 8) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Your signature").font(.app(size: 11.5, weight: .semibold))
                    Spacer()
                    if editing || model.signature == nil {
                        Seg(options: [(SignatureSpec.Kind.drawn, ""), (.typed, ""), (.photo, "")], selection: $mode,
                            symbols: ["scribble", "character.cursor.ibeam", "photo"])
                    } else {
                        Button { editing = true; strokes = [] } label: { Label("Redo", systemImage: "arrow.counterclockwise") }
                            .buttonStyle(PillButton())
                    }
                }
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white)
                    if !editing, let img = model.signature?.image {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).padding(8)
                    } else {
                        editor
                    }
                }
                .frame(height: 64)
                if editing || model.signature == nil {
                    HStack(spacing: 6) {
                        Text(hint).font(.app(size: 9.5)).foregroundStyle(UI.faint).lineLimit(1)
                        Spacer()
                        if mode == .drawn { Button("Clear") { strokes = [] }.buttonStyle(PillButton()) }
                        Button("Save") { save() }.buttonStyle(PillButton()).disabled(!canSave)
                    }
                } else {
                    Label("Saved on this Mac only", systemImage: "lock").font(.app(size: 9.5)).foregroundStyle(UI.faint)
                }
            }
        }
    }

    private var hint: String {
        switch mode {
        case .drawn: return "Draw with trackpad or mouse"
        case .typed: return "Type your name"
        case .photo: return "Photo on white paper"
        }
    }

    private var canSave: Bool {
        switch mode {
        case .drawn: return !strokes.isEmpty
        case .typed: return !typed.isEmpty
        case .photo: return true
        }
    }

    @ViewBuilder private var editor: some View {
        switch mode {
        case .drawn:
            Canvas { ctx, _ in
                for s in strokes where !s.isEmpty {
                    var path = Path()
                    path.addLines(s)
                    ctx.stroke(path, with: .color(Color(nsColor: SignatureSpec.ink)),
                               style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                if !drawing { strokes.append([v.location]); drawing = true } else { strokes[strokes.count - 1].append(v.location) }
            }.onEnded { _ in drawing = false })
        case .typed:
            TextField("Your name", text: $typed)
                .textFieldStyle(.plain)
                .font(.custom("Snell Roundhand", size: 26))
                .foregroundStyle(Color(nsColor: SignatureSpec.ink))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
        case .photo:
            Button("Choose image…") { save() }.buttonStyle(GhostButton())
        }
    }

    private func save() {
        switch mode {
        case .drawn:
            model.signature = SignatureSpec(kind: .drawn, strokes: strokes)
        case .typed:
            model.signature = SignatureSpec(kind: .typed, text: typed)
        case .photo:
            guard let url = chooseFiles([.image], multiple: false).first else { return }
            let dest = AppPaths.support.appendingPathComponent("signature-photo.png")
            if let img = try? Converter.loadImage(url, maxPixel: 1200),
               let data = Converter.encode(img, type: .png, quality: 1) {
                try? data.write(to: dest)
                model.signature = SignatureSpec(kind: .photo, photoPath: dest.path)
            }
        }
        editing = false
    }
}
