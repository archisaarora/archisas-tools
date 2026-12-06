import SwiftUI
import AppKit
import AVFoundation
import PDFKit
import UniformTypeIdentifiers

/// Shrinks a file to fit under a size limit. PDFs, images and videos are re-encoded.
/// Anything else is zipped.
enum Compressor {
    struct Result {
        let url: URL
        let before: Int64
        let after: Int64
        let note: String?
        /// Nothing new was saved because the original was already smaller.
        var kept = false
    }

    static func compress(_ url: URL, target: Int64,
                         progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Result {
        let before = fileSize(url)
        let dir = url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent + " (compressed)"
        switch Converter.kind(of: url) {
        case .pdf: return try compressPDF(url, target: target, before: before, dir: dir, base: base)
        case .image: return try compressImage(url, target: target, before: before, dir: dir, base: base)
        case .video: return try await compressVideo(url, target: target, before: before, dir: dir, base: base, progress: progress)
        default: return try await zip(url, before: before, dir: dir)
        }
    }

    private static func temp(_ ext: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
    }

    private static func place(_ tmp: URL, at out: URL) throws {
        try FileManager.default.moveItem(at: tmp, to: out)
    }

    // MARK: PDF

    private static func compressPDF(_ url: URL, target: Int64, before: Int64, dir: URL, base: String) throws -> Result {
        guard let doc = PDFDocument(url: url) else { throw ConvertError("Couldn't open the PDF.") }
        let out = Converter.uniqueURL(dir: dir, base: base, ext: "pdf")

        // Pass 1: keep text and vectors, recompress embedded images.
        let optimized = temp("pdf")
        doc.write(to: optimized, withOptions: [.saveImagesAsJPEGOption: true, .optimizeImagesForScreenOption: true])
        var best = optimized
        var bestSize = fileSize(optimized)
        if bestSize == 0 { bestSize = .max }

        // Pass 2: if that's not enough, turn pages into images at lower and lower quality.
        var rasterized = false
        if bestSize > target {
            for (dpi, quality) in [(150.0, 0.7), (110.0, 0.6), (80.0, 0.5), (60.0, 0.4)] {
                let t = temp("pdf")
                try rasterize(doc, dpi: dpi, quality: quality, to: t)
                let s = fileSize(t)
                if s < bestSize { best = t; bestSize = s; rasterized = true }
                if s <= target { break }
            }
        }
        try place(best, at: out)
        let after = fileSize(out)
        var notes: [String] = []
        if rasterized { notes.append("Pages were turned into images, so the text can't be selected anymore.") }
        if after > target { notes.append("Couldn't get it under the limit. This is as small as it goes.") }
        return Result(url: out, before: before, after: after, note: notes.isEmpty ? nil : notes.joined(separator: " "))
    }

    private static func rasterize(_ doc: PDFDocument, dpi: Double, quality: Double, to out: URL) throws {
        guard let ctx = CGContext(out as CFURL, mediaBox: nil, nil) else { throw ConvertError("Couldn't write the PDF.") }
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i),
                  let image = Converter.renderPage(page, scale: dpi / 72),
                  let jpeg = Converter.encode(image, type: .jpeg, quality: quality),
                  let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
                  let compressed = CGImageSourceCreateImageAtIndex(source, 0, nil) else { continue }
            var box = CGRect(origin: .zero, size: page.bounds(for: .mediaBox).size)
            ctx.beginPage(mediaBox: &box)
            ctx.draw(compressed, in: box)
            ctx.endPage()
        }
        ctx.closePDF()
    }

    // MARK: Images

    private static func compressImage(_ url: URL, target: Int64, before: Int64, dir: URL, base: String) throws -> Result {
        let isHEIC = ["heic", "heif"].contains(url.pathExtension.lowercased())
        let type: UTType = isHEIC ? .heic : .jpeg
        let out = Converter.uniqueURL(dir: dir, base: base, ext: isHEIC ? "heic" : "jpg")
        let size = Converter.pixelSize(url) ?? CGSize(width: 4000, height: 4000)
        var maxSide = Int(max(size.width, size.height))
        var smallest: Data?
        for _ in 0..<8 {
            let image = Converter.flatten(try Converter.loadImage(url, maxPixel: maxSide))
            for q in [0.9, 0.8, 0.68, 0.55, 0.42] {
                guard let data = Converter.encode(image, type: type, quality: q) else { continue }
                if smallest == nil || data.count < smallest!.count { smallest = data }
                if Int64(data.count) <= target {
                    try data.write(to: out)
                    let note = maxSide < Int(max(size.width, size.height)) ? "Scaled down to \(maxSide) px on the long side." : nil
                    return Result(url: out, before: before, after: fileSize(out), note: note)
                }
            }
            maxSide = Int(Double(maxSide) * 0.75)
            if maxSide < 300 { break }
        }
        guard let smallest else { throw ConvertError("Couldn't compress this image.") }
        try smallest.write(to: out)
        return Result(url: out, before: before, after: fileSize(out), note: "Couldn't get it under the limit. This is as small as it goes.")
    }

    // MARK: Video

    private static func compressVideo(_ url: URL, target: Int64, before: Int64, dir: URL, base: String,
                                      progress: @escaping @Sendable (Double) -> Void) async throws -> Result {
        let out = Converter.uniqueURL(dir: dir, base: base, ext: "mp4")
        let t = temp("mp4")
        defer { try? FileManager.default.removeItem(at: t) }
        let (after, plan) = try await VideoShrinker.shrink(url, target: target, to: t, progress: progress)
        if after >= before {
            return Result(url: url, before: before, after: before,
                          note: "The original is already as small as this video gets, so nothing new was saved.", kept: true)
        }
        try place(t, at: out)
        var note = "\(plan.width)×\(plan.height), \(String(format: "%.1f", plan.videoBitrate / 1_000_000)) Mbps."
        if after > target { note += " Couldn't get it under the limit; this is as small as it goes while still watchable." }
        else if before <= target { note += " It was already under the limit, so this just trims it a little." }
        return Result(url: out, before: before, after: after, note: note)
    }

    // MARK: Anything else

    private static func zip(_ url: URL, before: Int64, dir: URL) async throws -> Result {
        let out = Converter.uniqueURL(dir: dir, base: url.lastPathComponent, ext: "zip")
        try await Converter.run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", url.path, out.path])
        return Result(url: out, before: before, after: fileSize(out), note: "Zipped, since this kind of file can't be re-encoded.")
    }
}

final class CompressModel: ObservableObject {
    static let shared = CompressModel()
    @Published var file: URL?
    @Published var limitMB: Double = 5
    @Published var custom = ""
    @Published var useCustom = false
    @Published var busy = false
    /// 0...1 while compressing a video; nil when it can't be measured (PDFs, images, zips).
    @Published var progress: Double?
    @Published var result: Compressor.Result?
    @Published var error: String?
}

struct CompressView: View {
    @ObservedObject private var model = CompressModel.shared
    @EnvironmentObject var settings: AppSettings

    private var targetBytes: Int64 {
        let mb = model.useCustom ? (Double(model.custom.filter { "0123456789.".contains($0) }) ?? model.limitMB) : model.limitMB
        return Int64(mb * 1_000_000)
    }

    var body: some View {
        VStack(spacing: 0) {
            ToolHeader(title: "Compress")
            if let file = model.file {
                HStack(alignment: .top, spacing: 10) {
                    Card(padding: 10) {
                        VStack(spacing: 6) {
                            FileThumb(url: file, size: 64)
                            Text(file.lastPathComponent).font(.app(size: 11, weight: .semibold))
                                .lineLimit(2).multilineTextAlignment(.center)
                            Text("\(Converter.kind(of: file).rawValue) · \(formatBytes(fileSize(file)))")
                                .font(.app(size: 9.5)).foregroundStyle(UI.dim)
                        }
                        .frame(maxWidth: .infinity, minHeight: 140)
                    }
                    .frame(width: 148)
                    .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                        loadFileURLs(providers) { if let u = $0.first { model.file = u; model.result = nil } }
                        return true
                    }
                    options(file)
                }
            } else {
                DropZone(title: "Drop a file to shrink", subtitle: "PDFs, images and videos get re-encoded. Anything else is zipped.",
                         symbol: "arrow.down.right.and.arrow.up.left") {
                    if let url = $0.first { model.file = url; model.result = nil }
                }
            }
        }
        .frame(width: UI.width)
    }

    private func options(_ file: URL) -> some View {
        Card(padding: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Label("Get it under", systemImage: "scalemass").font(.app(size: 11.5, weight: .semibold))
                HStack(spacing: 6) {
                    ForEach([(25.0, "Email"), (10.0, "Most portals"), (5.0, "Strict uploads")], id: \.0) { preset in
                        OptionTile(title: "\(Int(preset.0)) MB", subtitle: preset.1,
                                   on: !model.useCustom && model.limitMB == preset.0) {
                            model.useCustom = false
                            model.limitMB = preset.0
                        }
                    }
                    OptionTile(title: "Custom", subtitle: "Type a size", on: model.useCustom) { model.useCustom = true }
                }
                .padding(.top, 8)
                if model.useCustom {
                    HStack(spacing: 6) {
                        TextField("e.g. 2", text: $model.custom)
                            .textFieldStyle(.plain).font(.app(size: 11.5))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.well))
                            .frame(width: 70)
                        Text("MB").font(.app(size: 10.5)).foregroundStyle(UI.dim)
                    }
                    .padding(.top, 8)
                }

                if let r = model.result {
                    let saved = r.before > 0 ? Int((100 - Double(r.after) / Double(r.before) * 100).rounded()) : 0
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Symbol("checkmark.circle", size: 12, color: Color(hex: UI.light ? "#248A3D" : "#30D158"))
                            Text("Done").font(.app(size: 11.5, weight: .semibold))
                            Spacer()
                            Text(saved > 0 ? "\(saved)% smaller" : "No smaller")
                                .font(.app(size: 11, weight: .semibold))
                                .foregroundStyle(saved > 0 ? Color(hex: UI.light ? "#248A3D" : "#30D158") : UI.dim)
                        }
                        sizeRow("Before", r.before, of: r.before, color: Color.ink.opacity(0.25))
                        sizeRow("After", r.after, of: r.before, color: Color(hex: UI.light ? "#248A3D" : "#30D158"))
                        if !r.kept {
                            Text("Saved as \(r.url.lastPathComponent)").font(.app(size: 9.5)).foregroundStyle(UI.dim).lineLimit(1)
                        }
                        if let note = r.note {
                            Text(note).font(.app(size: 9.5)).foregroundStyle(UI.faint)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.well))
                    .padding(.top, 10)
                }
                if let e = model.error {
                    Label(e, systemImage: "exclamationmark.triangle").font(.app(size: 10.5))
                        .foregroundStyle(Color(hex: "#FF453A")).padding(.top, 8)
                }

                HStack(spacing: 6) {
                    if model.busy {
                        if let p = model.progress {
                            ProgressView(value: p).controlSize(.small).frame(width: 110)
                            Text("Compressing… \(Int(p * 100))%").font(.app(size: 10.5).monospacedDigit()).foregroundStyle(UI.dim)
                        } else {
                            ProgressView().controlSize(.mini)
                            Text("Compressing…").font(.app(size: 10.5)).foregroundStyle(UI.dim)
                        }
                    }
                    Spacer()
                    if let r = model.result {
                        IconButton("folder", help: "Show in Finder") { revealInFinder(r.url) }
                    }
                    IconButton("xmark", help: "Clear") { model.file = nil; model.result = nil }
                    Button { run(file) } label: { Label("Compress", systemImage: "arrow.down.right.and.arrow.up.left") }
                        .buttonStyle(PrimaryButton())
                        .disabled(model.busy)
                }
                .padding(.top, 10)
            }
        }
    }

    private func sizeRow(_ label: String, _ bytes: Int64, of total: Int64, color: Color) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.app(size: 9.5)).foregroundStyle(UI.dim).frame(width: 40, alignment: .leading)
            GeometryReader { g in
                Capsule().fill(color)
                    .frame(width: max(4, g.size.width * min(1, Double(bytes) / Double(max(total, 1)))))
            }
            .frame(height: 5)
            Text(formatBytes(bytes)).font(.app(size: 10).monospacedDigit()).frame(width: 64, alignment: .trailing)
        }
    }

    private func run(_ file: URL) {
        model.busy = true
        model.error = nil
        model.result = nil
        model.progress = Converter.kind(of: file) == .video ? 0 : nil
        let target = targetBytes
        Task {
            do {
                let r = try await Compressor.compress(file, target: target) { p in
                    Task { @MainActor in CompressModel.shared.progress = p }
                }
                await MainActor.run {
                    let m = CompressModel.shared
                    m.result = r
                    m.busy = false
                    m.progress = nil
                    let saved = r.before > 0 ? Int((100 - Double(r.after) / Double(r.before) * 100).rounded()) : 0
                    // Also say so in the notch, in case the panel was closed while it worked.
                    PanelController.shared.showToast(Toast(title: r.kept ? "Already as small as it gets" : saved > 0 ? "Compressed: \(saved)% smaller" : "Compressed",
                                                           detail: "\(formatBytes(r.before)) → \(formatBytes(r.after)) · \(r.url.lastPathComponent)",
                                                           reveal: r.url), duration: 6)
                }
            } catch {
                await MainActor.run {
                    let m = CompressModel.shared
                    m.error = error.localizedDescription
                    m.busy = false
                    m.progress = nil
                }
            }
        }
    }
}
