import AppKit
import AVFoundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

struct ConvertError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum FileKind: String {
    case image = "Image", video = "Video", audio = "Audio", pdf = "PDF", document = "Document", other = "File"
}

struct Format: Hashable, Identifiable {
    let ext: String
    let label: String
    let hint: String
    var ffmpeg = false
    var id: String { ext + label }
}

enum Resize: Int, CaseIterable {
    case original, half, hd
    var label: String { ["Original", "50%", "1080p"][rawValue] }
}

/// Every file conversion. Built on macOS's own frameworks (ImageIO, AVFoundation,
/// PDFKit, AppKit text). WebP, AVIF, MP3, FLAC and WebM output also need ffmpeg.
enum Converter {
    static var ffmpegPath: String? {
        ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Encoders the installed ffmpeg was built with (checked once).
    static let ffmpegEncoders: Set<String> = {
        guard let bin = ffmpegPath else { return [] }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: bin)
        process.arguments = ["-hide_banner", "-encoders"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        // Reading to the end returns once ffmpeg exits. (waitUntilExit would spin the
        // run loop, letting the UI redraw and ask for this list again mid-check.)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let lines = String(data: data, encoding: .utf8)?.split(separator: "\n") ?? []
        return Set(lines.compactMap { line in
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            return parts.count >= 2 ? String(parts[1]) : nil
        })
    }()

    private static let encoderChoices: [String: [String]] = [
        "webp": ["libwebp"], "avif": ["libaom-av1", "libsvtav1", "librav1e"],
        "mp3": ["libmp3lame"], "flac": ["flac"], "webm": ["libvpx-vp9", "libvpx"],
    ]

    static func ffmpegEncoder(for ext: String) -> String? {
        encoderChoices[ext]?.first { ffmpegEncoders.contains($0) }
    }

    /// Google's cwebp (brew install webp). Used for WebP when ffmpeg can't make it.
    static var cwebpPath: String? {
        ["/opt/homebrew/bin/cwebp", "/usr/local/bin/cwebp"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Whether this Mac can make the format right now.
    static func isAvailable(_ format: Format) -> Bool {
        if format.ext == "pages" { return pagesApp != nil }
        if !format.ffmpeg { return true }
        if format.ext == "webp" && cwebpPath != nil { return true }
        return ffmpegEncoder(for: format.ext) != nil
    }

    static func unavailableReason(_ format: Format) -> String {
        if format.ext == "pages" { return "Needs the Pages app" }
        if format.ext == "webp" { return "brew install webp" }
        return ffmpegPath == nil ? "brew install ffmpeg" : "Not in your ffmpeg"
    }

    static let documentExtensions: Set<String> = ["docx", "doc", "rtf", "rtfd", "txt", "md", "markdown", "html", "htm", "odt"]

    static func kind(of url: URL) -> FileKind {
        let ext = url.pathExtension.lowercased()
        guard let type = UTType(filenameExtension: ext) else { return .other }
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .movie) { return .video }
        if type.conforms(to: .audio) { return .audio }
        if documentExtensions.contains(ext) || type.conforms(to: .plainText) { return .document }
        return .other
    }

    static let imageFormats = [
        Format(ext: "jpg", label: "JPEG", hint: "Smaller, universal"),
        Format(ext: "png", label: "PNG", hint: "Lossless"),
        Format(ext: "heic", label: "HEIC", hint: "Small, Apple"),
        Format(ext: "pdf", label: "PDF", hint: "One-page document"),
        Format(ext: "tiff", label: "TIFF", hint: "Print / archive"),
        Format(ext: "gif", label: "GIF", hint: "Static"),
        Format(ext: "icns", label: "ICNS", hint: "Mac app icon"),
        Format(ext: "bmp", label: "BMP", hint: "Uncompressed"),
        Format(ext: "webp", label: "WebP", hint: "Web-friendly", ffmpeg: true),
        Format(ext: "avif", label: "AVIF", hint: "Smallest", ffmpeg: true),
    ]
    static let videoFormats = [
        Format(ext: "mp4", label: "MP4", hint: "Plays everywhere"),
        Format(ext: "mov", label: "MOV", hint: "Apple / editing"),
        Format(ext: "mp3", label: "MP3", hint: "Just the audio", ffmpeg: true),
        Format(ext: "m4a", label: "M4A", hint: "Audio, Apple"),
        Format(ext: "gif", label: "GIF", hint: "First 15 seconds"),
        Format(ext: "webm", label: "WebM", hint: "Web video", ffmpeg: true),
    ]
    static let audioFormats = [
        Format(ext: "mp3", label: "MP3", hint: "Plays everywhere", ffmpeg: true),
        Format(ext: "m4a", label: "M4A", hint: "Small, Apple"),
        Format(ext: "wav", label: "WAV", hint: "Uncompressed"),
        Format(ext: "aiff", label: "AIFF", hint: "Uncompressed, Mac"),
        Format(ext: "caf", label: "CAF", hint: "Core Audio"),
        Format(ext: "flac", label: "FLAC", hint: "Lossless", ffmpeg: true),
    ]
    static let pdfFormats = [
        Format(ext: "docx", label: "Word", hint: "Editable text"),
        Format(ext: "rtf", label: "RTF", hint: "Rich text"),
        Format(ext: "html", label: "HTML", hint: "Web page"),
        Format(ext: "txt", label: "Text", hint: "Just the words"),
        Format(ext: "png", label: "PNG", hint: "Each page"),
        Format(ext: "jpg", label: "JPEG", hint: "Each page"),
        Format(ext: "mp3", label: "MP3", hint: "Read aloud", ffmpeg: true),
    ]
    static let documentFormats = [
        Format(ext: "pdf", label: "PDF", hint: "Ready to share"),
        Format(ext: "docx", label: "Word", hint: "Microsoft Word"),
        Format(ext: "rtf", label: "RTF", hint: "Rich text"),
        Format(ext: "txt", label: "Text", hint: "Plain text"),
        Format(ext: "html", label: "HTML", hint: "Web page"),
        Format(ext: "md", label: "Markdown", hint: "Plain text, formatted"),
        Format(ext: "pages", label: "Pages", hint: "Apple Pages"),
        Format(ext: "odt", label: "ODT", hint: "OpenDocument"),
        Format(ext: "mp3", label: "MP3", hint: "Read aloud", ffmpeg: true),
    ]

    private static func same(_ a: String, _ b: String) -> Bool {
        let groups: [Set<String>] = [["jpg", "jpeg"], ["tif", "tiff"], ["htm", "html"], ["aif", "aiff"], ["heic", "heif"], ["md", "markdown"]]
        return a == b || groups.contains { $0.contains(a) && $0.contains(b) }
    }

    static func targets(for url: URL) -> [Format] {
        let ext = url.pathExtension.lowercased()
        let list: [Format]
        switch kind(of: url) {
        case .image: list = imageFormats
        case .video: list = videoFormats
        case .audio: list = audioFormats
        case .pdf: list = pdfFormats
        case .document: list = documentFormats
        case .other: list = []
        }
        return list.filter { !same($0.ext, ext) }
    }

    static func uniqueURL(dir: URL, base: String, ext: String) -> URL {
        var url = dir.appendingPathComponent(base).appendingPathExtension(ext)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(base) \(n)").appendingPathExtension(ext)
            n += 1
        }
        return url
    }

    static func destination(for url: URL) -> URL {
        AppSettings.shared.convertDestination == 1
            ? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
            : url.deletingLastPathComponent()
    }

    // MARK: Entry point

    static func convert(_ url: URL, to format: Format, quality: Double = 0.85,
                        resize: Resize = .original, destination: URL) async throws -> URL {
        let base = url.deletingPathExtension().lastPathComponent
        let out = uniqueURL(dir: destination, base: base, ext: format.ext)
        let k = kind(of: url)
        if format.ext == "pages" { try await exportToPages(url, out: out); return out }
        if format.ext == "mp3" && (k == .pdf || k == .document) { try await readAloud(url, out: out); return out }
        if k == .pdf && ["docx", "rtf", "html"].contains(format.ext) {
            try await MainActor.run { try writeRich(pdfText(url), ext: format.ext, out: out) }
            return out
        }
        if format.ffmpeg { return try await ffmpeg(url, format, quality, out) }

        switch kind(of: url) {
        case .image: try convertImage(url, ext: format.ext, quality: quality, resize: resize, out: out)
        case .video: try await convertVideo(url, ext: format.ext, resize: resize, out: out)
        case .audio: try await convertAudio(url, ext: format.ext, out: out)
        case .pdf: return try convertPDF(url, ext: format.ext, destination: destination)
        case .document: try await MainActor.run { try convertDocument(url, ext: format.ext, out: out) }
        case .other: throw ConvertError("This file type can't be converted.")
        }
        return out
    }

    // MARK: Images

    static func pixelSize(_ url: URL) -> CGSize? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return CGSize(width: w, height: h)
    }

    /// Loads an image with its EXIF rotation applied, optionally scaled down.
    static func loadImage(_ url: URL, maxPixel: Int? = nil) throws -> CGImage {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw ConvertError("Couldn't open the image.") }
        let size = pixelSize(url) ?? CGSize(width: 4096, height: 4096)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel ?? Int(max(size.width, size.height)),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else {
            throw ConvertError("Couldn't read the image.")
        }
        return image
    }

    static func maxPixel(for resize: Resize, size: CGSize?) -> Int? {
        guard let size else { return nil }
        let long = max(size.width, size.height), short = min(size.width, size.height)
        switch resize {
        case .original: return nil
        case .half: return Int(long / 2)
        case .hd: return Int(long * min(1, min(1920 / long, 1080 / short)))
        }
    }

    /// Puts the image on white (for formats without transparency).
    static func flatten(_ image: CGImage) -> CGImage {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? image
    }

    static func encode(_ image: CGImage, type: UTType, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    static func writeImage(_ image: CGImage, type: UTType, quality: Double, to out: URL) throws {
        guard let data = encode(image, type: type, quality: quality) else {
            throw ConvertError("This Mac can't write \(type.preferredFilenameExtension?.uppercased() ?? "that format").")
        }
        try data.write(to: out)
    }

    static func convertImage(_ url: URL, ext: String, quality: Double, resize: Resize, out: URL) throws {
        let image = try loadImage(url, maxPixel: maxPixel(for: resize, size: pixelSize(url)))
        switch ext {
        case "jpg": try writeImage(flatten(image), type: .jpeg, quality: quality, to: out)
        case "png": try writeImage(image, type: .png, quality: 1, to: out)
        case "heic": try writeImage(image, type: .heic, quality: quality, to: out)
        case "tiff": try writeImage(image, type: .tiff, quality: 1, to: out)
        case "gif": try writeImage(image, type: .gif, quality: 1, to: out)
        case "bmp": try writeImage(flatten(image), type: .bmp, quality: 1, to: out)
        case "icns": try makeICNS(squareIcon(image), out: out)
        case "pdf":
            var box = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            guard let ctx = CGContext(out as CFURL, mediaBox: &box, nil) else { throw ConvertError("Couldn't create the PDF.") }
            ctx.beginPDFPage(nil)
            ctx.draw(image, in: box)
            ctx.endPDFPage()
            ctx.closePDF()
        default: throw ConvertError("Unsupported format.")
        }
    }

    /// Builds a full .iconset (16 px to 1024 px) and packs it with Apple's iconutil.
    private static func makeICNS(_ image: CGImage, out: URL) throws {
        let set = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iconset")
        try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: set) }
        for base in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let px = base * scale
                guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
                ctx.interpolationQuality = .high
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: px, height: px))
                guard let scaled = ctx.makeImage() else { continue }
                let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
                try writeImage(scaled, type: .png, quality: 1, to: set.appendingPathComponent(name))
            }
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        process.arguments = ["-c", "icns", set.path, "-o", out.path]
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        try process.run()
        done.wait() // blocks without spinning the run loop
        guard process.terminationStatus == 0 else { throw ConvertError("Couldn't build the icon file.") }
    }

    private static func squareIcon(_ image: CGImage) -> CGImage {
        let side = 1024
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        let scale = CGFloat(side) / CGFloat(max(image.width, image.height))
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: (CGFloat(side) - w) / 2, y: (CGFloat(side) - h) / 2, width: w, height: h))
        return ctx.makeImage() ?? image
    }

    // MARK: Video and audio

    static func export(_ asset: AVAsset, preset: String, type: AVFileType, to out: URL) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw ConvertError("This video can't be exported that way.")
        }
        session.outputURL = out
        session.outputFileType = type
        session.shouldOptimizeForNetworkUse = true
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously { c.resume() }
        }
        if session.status != .completed {
            try? FileManager.default.removeItem(at: out)
            throw ConvertError(session.error?.localizedDescription ?? "Export failed.")
        }
    }

    static func convertVideo(_ url: URL, ext: String, resize: Resize, out: URL) async throws {
        let asset = AVURLAsset(url: url)
        switch ext {
        case "mp4", "mov":
            let preset = resize == .original ? AVAssetExportPresetHighestQuality
                : resize == .hd ? AVAssetExportPreset1920x1080 : AVAssetExportPreset1280x720
            try await export(asset, preset: preset, type: ext == "mp4" ? .mp4 : .mov, to: out)
        case "m4a":
            try await export(asset, preset: AVAssetExportPresetAppleM4A, type: .m4a, to: out)
        case "gif":
            try await makeGIF(asset, out: out)
        default:
            throw ConvertError("Unsupported format.")
        }
    }

    static func makeGIF(_ asset: AVAsset, out: URL) async throws {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 480)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let duration = try await asset.load(.duration).seconds
        let fps = 10.0
        let frames = max(1, Int(min(duration, 15) * fps))
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.gif.identifier as CFString, frames, nil) else {
            throw ConvertError("Couldn't create the GIF.")
        }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps]] as CFDictionary
        for i in 0..<frames {
            let time = CMTime(seconds: Double(i) / fps, preferredTimescale: 600)
            if let (image, _) = try? await generator.image(at: time) {
                CGImageDestinationAddImage(dest, image, frameProps)
            }
        }
        guard CGImageDestinationFinalize(dest) else { throw ConvertError("Couldn't write the GIF.") }
    }

    static func convertAudio(_ url: URL, ext: String, out: URL) async throws {
        if ext == "m4a" {
            try await export(AVURLAsset(url: url), preset: AVAssetExportPresetAppleM4A, type: .m4a, to: out)
            return
        }
        // WAV / AIFF / CAF: decode and re-encode as 16-bit PCM.
        let input = try AVAudioFile(forReading: url)
        let format = input.processingFormat
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: ext == "aiff",
            AVLinearPCMIsNonInterleaved: false,
        ]
        let output = try AVAudioFile(forWriting: out, settings: settings,
                                     commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65536) else {
            throw ConvertError("Couldn't read the audio.")
        }
        while input.framePosition < input.length {
            try input.read(into: buffer)
            if buffer.frameLength == 0 { break }
            try output.write(from: buffer)
        }
    }

    // MARK: PDF

    static func renderPage(_ page: PDFPage, scale: CGFloat) -> CGImage? {
        let b = page.bounds(for: .mediaBox)
        let image = page.thumbnail(of: CGSize(width: b.width * scale, height: b.height * scale), for: .mediaBox)
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil).map(flatten)
    }

    static func convertPDF(_ url: URL, ext: String, destination: URL) throws -> URL {
        guard let doc = PDFDocument(url: url) else { throw ConvertError("Couldn't open the PDF.") }
        let base = url.deletingPathExtension().lastPathComponent
        if ext == "txt" {
            let out = uniqueURL(dir: destination, base: base, ext: "txt")
            try (doc.string ?? "").write(to: out, atomically: true, encoding: .utf8)
            return out
        }
        let type: UTType = ext == "png" ? .png : .jpeg
        if doc.pageCount == 1, let page = doc.page(at: 0), let image = renderPage(page, scale: 2) {
            let out = uniqueURL(dir: destination, base: base, ext: ext)
            try writeImage(image, type: type, quality: 0.9, to: out)
            return out
        }
        // Several pages: one image per page, in a new folder.
        var folder = destination.appendingPathComponent("\(base) pages")
        var n = 2
        while FileManager.default.fileExists(atPath: folder.path) {
            folder = destination.appendingPathComponent("\(base) pages \(n)")
            n += 1
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i), let image = renderPage(page, scale: 2) else { continue }
            try writeImage(image, type: type, quality: 0.9,
                           to: folder.appendingPathComponent(String(format: "page-%03d.%@", i + 1, ext)))
        }
        return folder
    }

    // MARK: Documents (Word, RTF, text, HTML, Markdown)

    static func loadAttributed(_ url: URL) throws -> NSAttributedString {
        let ext = url.pathExtension.lowercased()
        if ext == "md" || ext == "markdown" {
            let source = try String(contentsOf: url, encoding: .utf8)
            let parsed = (try? AttributedString(markdown: source,
                                                options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                .map { NSMutableAttributedString($0) } ?? NSMutableAttributedString(string: source)
            parsed.addAttribute(.font, value: NSFont.systemFont(ofSize: 12), range: NSRange(location: 0, length: parsed.length))
            return parsed
        }
        return try NSAttributedString(url: url, options: [:], documentAttributes: nil)
    }

    static func convertDocument(_ url: URL, ext: String, out: URL) throws {
        let text = try loadAttributed(url)
        let range = NSRange(location: 0, length: text.length)
        switch ext {
        case "pdf":
            try printToPDF(text, out: out)
        case "txt":
            try text.string.write(to: out, atomically: true, encoding: .utf8)
        case "md":
            try markdown(from: text).write(to: out, atomically: true, encoding: .utf8)
        default:
            _ = range
            try writeRich(text, ext: ext, out: out)
        }
    }

    static func writeRich(_ text: NSAttributedString, ext: String, out: URL) throws {
        let types: [String: NSAttributedString.DocumentType] = ["docx": .officeOpenXML, "rtf": .rtf, "html": .html, "odt": .openDocument]
        guard let type = types[ext] else { throw ConvertError("Unsupported format.") }
        let data = try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: type])
        try data.write(to: out)
    }

    /// The text of a PDF with its fonts and styles, page after page.
    static func pdfText(_ url: URL) throws -> NSAttributedString {
        guard let doc = PDFDocument(url: url) else { throw ConvertError("Couldn't open the PDF.") }
        let all = NSMutableAttributedString()
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i), let text = page.attributedString else { continue }
            if all.length > 0 { all.append(NSAttributedString(string: "\n\n")) }
            all.append(text)
        }
        guard all.length > 0 else {
            throw ConvertError("This PDF has no selectable text. It's probably a scan; try Text Grab on it.")
        }
        return all
    }

    /// Turns styled text into Markdown: headings from big fonts, **bold**, *italic*, links and lists.
    static func markdown(from text: NSAttributedString) -> String {
        let ns = text.string as NSString
        var blocks: [String] = []
        var lastWasList = false
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byParagraphs) { _, range, _, _ in
            guard range.length > 0 else { lastWasList = false; return }
            var line = ""
            var biggest: CGFloat = 0
            var allBold = true
            text.enumerateAttributes(in: range) { attrs, r, _ in
                var piece = ns.substring(with: r)
                let font = attrs[.font] as? NSFont
                let traits = font.map { NSFontManager.shared.traits(of: $0) } ?? []
                biggest = max(biggest, font?.pointSize ?? 12)
                let bold = traits.contains(.boldFontMask), italic = traits.contains(.italicFontMask)
                if !bold && !piece.trimmingCharacters(in: .whitespaces).isEmpty { allBold = false }
                let trimmed = piece.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty {
                    var core = trimmed
                    if italic { core = "*\(core)*" }
                    if bold { core = "**\(core)**" }
                    if let link = attrs[.link] { core = "[\(core)](\(link))" }
                    piece = piece.replacingOccurrences(of: trimmed, with: core)
                }
                line += piece
            }
            let style = text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            if let list = style?.textLists.last {
                // Drop the list marker Word puts in the text ("•", "1.") and write our own.
                let body = line.replacingOccurrences(of: #"^\s*(\t?[•◦▪\-–]|\t?\d+[.)])\s*"#, with: "", options: .regularExpression)
                let numbered = list.markerFormat.rawValue.contains("decimal")
                let indent = String(repeating: "  ", count: max(0, (style?.textLists.count ?? 1) - 1))
                let item = indent + (numbered ? "1. " : "- ") + body
                if lastWasList, let prev = blocks.popLast() { blocks.append(prev + "\n" + item) } else { blocks.append(item) }
                lastWasList = true
                return
            }
            lastWasList = false
            let plain = line.replacingOccurrences(of: "**", with: "")
            if biggest >= 20 { blocks.append("# " + plain) }
            else if biggest >= 16 { blocks.append("## " + plain) }
            else if biggest >= 13.5 && allBold { blocks.append("### " + plain) }
            else { blocks.append(line) }
        }
        return blocks.joined(separator: "\n\n") + "\n"
    }

    // MARK: Pages

    static let pagesBundleIDs = ["com.apple.Pages", "com.apple.iWork.Pages"]
    static var pagesApp: String? {
        pagesBundleIDs.first { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
    }

    /// Has Pages open the file and save it as a .pages document (Pages is the only app that can write them).
    static func exportToPages(_ url: URL, out: URL) async throws {
        guard let app = pagesApp else { throw ConvertError("Making a Pages file needs the Pages app.") }
        var input = url
        var temp: URL?
        // Pages opens Word, RTF and text directly; anything else goes through Word first.
        if !["docx", "doc", "rtf", "txt"].contains(url.pathExtension.lowercased()) {
            let t = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                .appendingPathComponent(url.deletingPathExtension().lastPathComponent + ".docx")
            try FileManager.default.createDirectory(at: t.deletingLastPathComponent(), withIntermediateDirectories: true)
            try await MainActor.run { try convertDocument(url, ext: "docx", out: t) }
            input = t
            temp = t
        }
        defer { if let temp { try? FileManager.default.removeItem(at: temp.deletingLastPathComponent()) } }
        let script = """
        on run argv
            set inFile to POSIX file (item 1 of argv)
            set outFile to POSIX file (item 2 of argv)
            tell application id "\(app)"
                set d to open inFile
                save d in outFile
                close d saving no
            end tell
        end run
        """
        do {
            try await run("/usr/bin/osascript", ["-e", script, input.path, out.path])
        } catch {
            throw ConvertError("Pages couldn't save it. If macOS asked to let Archisa Tools control Pages, allow it in System Settings › Privacy & Security › Automation, then try again.")
        }
    }

    // MARK: Read aloud

    /// Reads a PDF or document aloud with the Mac's voice and saves it as an MP3.
    static func readAloud(_ url: URL, out: URL) async throws {
        let text: String = kind(of: url) == .pdf
            ? (PDFDocument(url: url)?.string ?? "")
            : try await MainActor.run { try loadAttributed(url).string }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConvertError("There's no text in this file to read.")
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let txt = dir.appendingPathComponent("text.txt"), aiff = dir.appendingPathComponent("speech.aiff")
        try text.write(to: txt, atomically: true, encoding: .utf8)
        try await run("/usr/bin/say", ["-f", txt.path, "-o", aiff.path])
        _ = try await ffmpeg(aiff, Format(ext: "mp3", label: "MP3", hint: "", ffmpeg: true), 0.85, out)
    }

    /// Lays the text out on US Letter pages and saves it as a PDF.
    static func printToPDF(_ text: NSAttributedString, out: URL) throws {
        let info = NSPrintInfo(dictionary: [.jobSavingURL: out])
        info.jobDisposition = .save
        info.paperSize = NSSize(width: 612, height: 792)
        info.topMargin = 54; info.bottomMargin = 54; info.leftMargin = 54; info.rightMargin = 54
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false

        let width: CGFloat = 612 - 108
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        view.appearance = NSAppearance(named: .aqua)
        view.textContainerInset = .zero
        view.isVerticallyResizable = true
        view.textContainer?.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.textStorage?.setAttributedString(text)
        if let container = view.textContainer { view.layoutManager?.ensureLayout(for: container) }
        view.sizeToFit()

        let op = NSPrintOperation(view: view, printInfo: info)
        op.showsPrintPanel = false
        op.showsProgressPanel = false
        guard op.run() else { throw ConvertError("Couldn't create the PDF.") }
    }

    // MARK: ffmpeg (optional)

    static func ffmpeg(_ url: URL, _ format: Format, _ quality: Double, _ out: URL) async throws -> URL {
        let bin = ffmpegPath ?? ""
        guard !bin.isEmpty || (format.ext == "webp" && cwebpPath != nil) else {
            throw ConvertError("\(format.label) needs ffmpeg. Install it with: brew install ffmpeg")
        }
        var input = url
        var temp: URL?
        if kind(of: url) == .image {
            // Hand ffmpeg a plain PNG so HEIC and friends always work.
            let t = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
            try convertImage(url, ext: "png", quality: 1, resize: .original, out: t)
            input = t
            temp = t
        }
        defer { if let temp { try? FileManager.default.removeItem(at: temp) } }

        if format.ext == "webp", ffmpegEncoder(for: "webp") == nil, let cwebp = cwebpPath {
            try await run(cwebp, ["-quiet", "-q", "\(Int(quality * 100))", input.path, "-o", out.path])
            return out
        }
        guard let encoder = ffmpegEncoder(for: format.ext) else {
            throw ConvertError("Your ffmpeg can't make \(format.label) files.")
        }
        var args = ["-y", "-hide_banner", "-loglevel", "error", "-i", input.path]
        switch format.ext {
        case "webp": args += ["-c:v", encoder, "-quality", "\(Int(quality * 100))"]
        case "avif":
            args += ["-c:v", encoder, "-crf", "\(Int((1 - quality) * 40) + 18)", "-pix_fmt", "yuv420p", "-frames:v", "1"]
            if encoder == "libaom-av1" { args += ["-still-picture", "1"] }
        case "mp3": args += ["-vn", "-codec:a", "libmp3lame", "-q:a", "2"]
        case "flac": args += ["-vn", "-codec:a", "flac"]
        case "webm": args += ["-c:v", encoder, "-crf", "32", "-b:v", "0", "-c:a", "libopus"]
        default: break
        }
        args.append(out.path)
        try await run(bin, args)
        return out
    }

    static func run(_ bin: String, _ args: [String]) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: bin)
            process.arguments = args
            let pipe = Pipe()
            process.standardError = pipe
            process.standardOutput = FileHandle.nullDevice
            process.terminationHandler = { p in
                if p.terminationStatus == 0 {
                    c.resume()
                } else {
                    let message = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    let name = URL(fileURLWithPath: bin).lastPathComponent
                    c.resume(throwing: ConvertError("\(name) failed: \(message.prefix(200))"))
                }
            }
            do { try process.run() } catch { c.resume(throwing: error) }
        }
    }
}

/// Runs a conversion and reports the result from the notch.
enum QuickConvert {
    static func run(_ url: URL, to format: Format, quality: Double = 0.85, resize: Resize = .original,
                    completion: ((URL?) -> Void)? = nil) {
        Task {
            do {
                let out = try await Converter.convert(url, to: format, quality: quality, resize: resize,
                                                      destination: Converter.destination(for: url))
                await MainActor.run {
                    if AppSettings.shared.convertDestination == 2 { ShelfStore.shared.add([out]) }
                    PanelController.shared.showToast(Toast(title: "Converted to \(format.label)",
                                                           detail: out.lastPathComponent, reveal: out), duration: 5)
                    completion?(out)
                }
            } catch {
                await MainActor.run {
                    PanelController.shared.showToast(Toast(title: "Couldn't convert", detail: error.localizedDescription), duration: 6)
                    completion?(nil)
                }
            }
        }
    }
}
