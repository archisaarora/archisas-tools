import AppKit
import SwiftUI
import PDFKit

/// Developer helpers, run from Terminal:
///   ArchisaTools --snapshot <folder>   draws every screen to PNGs (no permissions needed)
///   ArchisaTools --selftest            exercises the converters, compressor, merge, sign and OCR on sample files
enum DevTools {
    /// True while drawing snapshots or running the self-test: the camera and music
    /// players are left alone so nothing pops up a permission prompt.
    static var active = false

    static func handle(_ args: [String]) -> Bool {
        AppFont.register()
        active = args.contains("--snapshot") || args.contains("--selftest")
        if let i = args.firstIndex(of: "--snapshot") {
            let dir = URL(fileURLWithPath: i + 1 < args.count ? args[i + 1] : "snapshots")
            let only = i + 2 < args.count ? args[i + 2] : nil
            DispatchQueue.main.async { snapshot(to: dir, only: only) }
            return true
        }
        // `--compress <file> <MB>`: compress one file from the command line and print the result.
        if let i = args.firstIndex(of: "--compress"), i + 2 < args.count, let mb = Double(args[i + 2]) {
            let url = URL(fileURLWithPath: args[i + 1])
            Task {
                do {
                    let r = try await Compressor.compress(url, target: Int64(mb * 1_000_000))
                    print("\(formatBytes(r.before)) -> \(formatBytes(r.after))  \(r.url.lastPathComponent)  \(r.note ?? "")")
                } catch { print("FAIL \(error.localizedDescription)") }
                exit(0)
            }
            return true
        }
        if args.contains("--selftest") {
            Task { await selfTest(); exit(0) }
            return true
        }
        return false
    }

    // MARK: Snapshots

    /// Draws both mirrors with a stand-in webcam picture (a 16:9 frame with a head
    /// and shoulders), to check the framing without a real camera.
    @MainActor private static func mirrorTest(_ dir: URL) {
        let w = 1280, h = 720
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.55, green: 0.62, blue: 0.70, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(red: 0.25, green: 0.30, blue: 0.45, alpha: 1))   // shoulders
        ctx.fillEllipse(in: CGRect(x: 640 - 330, y: -260, width: 660, height: 520))
        ctx.setFillColor(CGColor(red: 0.93, green: 0.76, blue: 0.64, alpha: 1))   // face
        ctx.fillEllipse(in: CGRect(x: 640 - 115, y: 250, width: 230, height: 290))
        ctx.setFillColor(CGColor(red: 1, green: 0.3, blue: 0.3, alpha: 1))       // a red mark on the left edge
        ctx.fill(CGRect(x: 0, y: 0, width: 40, height: h))
        MirrorFeed.shared.frame = ctx.makeImage()
        MirrorFeed.shared.status = .authorized
        let settings = AppSettings.shared
        let looks: [(String, Bool, CGSize, Bool)] = [
            ("mirror-test-camera", false, MirrorView.box, false), ("mirror-test-camera-big", false, CGSize(width: 468, height: 852), true),
            ("mirror-test-fancy", true, MirrorView.box, false), ("mirror-test-fancy-big", true, CGSize(width: 414, height: 852), true)]
        for (name, fancy, box, big) in looks {
            settings.mirrorFancy = fancy
            let view = MirrorPiece(box: box, big: big)
                .environmentObject(settings)
                .padding(60)
                .background(Color(hex: "#3B2F7A"))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            if let image = renderer.nsImage, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
            }
        }
        settings.mirrorFancy = false
        exit(0)
    }

    private static func snapshot(to dir: URL, only: String? = nil) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if only == "mirror-test" { MainActor.assumeIsolated { mirrorTest(dir) }; return }
        let state = PanelController.shared.state
        state.mode = .open
        var screens: [(String, Route, () -> Void)] = [("home", .home, {}), ("files", .group(.files), {}), ("screen", .group(.screen), {})]
        for tab in 0..<4 { screens.append(("settings-\(tab)", .settings, { state.settingsTab = tab })) }
        screens += ToolID.allCases.map { tool in (tool.rawValue, .tool(tool), {}) }
        // The same pages again with sample files loaded.
        let samples = makeSamples()
        screens += [
            ("pdfMerge-filled", .tool(.pdfMerge), {
                MergeModel.shared.add(samples.pdfs)
                MergeModel.shared.selectAll(MergeModel.shared.docs[0])
                MergeModel.shared.toggle(MergeModel.shared.docs[1], page: 1)
            }),
            ("pdfSign-filled", .tool(.pdfSign), { SignModel.shared.open(samples.pdfs[0]); SignModel.shared.placeDate() }),
            ("convert-filled", .tool(.convert), { ConvertModel.shared.load(samples.image) }),
            ("convert-pdf", .tool(.convert), { ConvertModel.shared.load(samples.pdfs[0]) }),
            ("compress-filled", .tool(.compress), { CompressModel.shared.file = samples.pdfs[0] }),
            ("compress-done", .tool(.compress), {
                CompressModel.shared.file = samples.pdfs[0]
                CompressModel.shared.result = Compressor.Result(url: URL(fileURLWithPath: "/tmp/Lease agreement (compressed).pdf"),
                                                                before: 48_200_000, after: 9_100_000, note: "1440×810, 3.4 Mbps.")
            }),
            ("timer-plain", .tool(.timer), { TimerModel.shared.mode = .plain }),
        ]
        for (name, route, prepare) in screens where only == nil || name == only {
            state.route = route
            prepare()
            let size = NSSize(width: 1180, height: 720)
            let view = ZStack(alignment: .top) {
                LinearGradient(colors: [Color(hex: "#7a3b5c"), Color(hex: "#3b2a8a"), Color(hex: "#0a5fa8")],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RootView()
                    .environmentObject(state)
                    .environmentObject(AppSettings.shared)
                    .environmentObject(TimerModel.shared)
                UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12).fill(.black)
                    .frame(width: state.notch.rect.width, height: state.notch.rect.height)
            }
            .frame(width: size.width, height: size.height)
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: size.width, height: size.height),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            window.orderBack(nil)
            RunLoop.main.run(until: Date().addingTimeInterval(only == nil ? 0.6 : 2.5))
            host.layoutSubtreeIfNeeded()
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
            }
            window.orderOut(nil)
        }
        print("Snapshots written to \(dir.path)")
        exit(0)
    }

    /// A two- and a five-page PDF and a PNG, for the "-filled" snapshots.
    private static func makeSamples() -> (pdfs: [URL], image: URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("archisa-samples")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func page(_ text: String) -> NSImage {
            NSImage(size: NSSize(width: 612, height: 792), flipped: false) { r in
                NSColor.white.setFill(); r.fill()
                NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 40, weight: .bold)])
                    .draw(at: NSPoint(x: 60, y: 680))
                NSColor(white: 0.85, alpha: 1).setFill()
                for i in 0..<14 { NSRect(x: 60, y: 620 - i * 36, width: 480 - (i % 3) * 60, height: 12).fill() }
                return true
            }
        }
        var pdfs: [URL] = []
        for (name, count) in [("Lease agreement", 5), ("Cover letter", 2)] {
            let doc = PDFDocument()
            for i in 0..<count { if let p = PDFPage(image: page("\(name) \(i + 1)")) { doc.insert(p, at: i) } }
            let url = dir.appendingPathComponent("\(name).pdf")
            doc.write(to: url)
            pdfs.append(url)
        }
        let image = dir.appendingPathComponent("Screenshot.png")
        if let cg = page("Photo").cgImage(forProposedRect: nil, context: nil, hints: nil) {
            try? Converter.encode(cg, type: .png, quality: 1)?.write(to: image)
        }
        return (pdfs, image)
    }

    // MARK: Self-test

    private static func check(_ name: String, _ body: () async throws -> String) async {
        do {
            let detail = try await body()
            print("PASS  \(name)  \(detail)")
        } catch {
            print("FAIL  \(name)  \(error.localizedDescription)")
        }
    }

    private static func selfTest() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("archisa-selftest-\(UUID().uuidString.prefix(6))")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        print("Working in \(dir.path)")

        // Only the arrow and the notch take clicks while the arrow shows; the clear
        // area around the arrow has to let them through to the app below.
        await check("clicks around the arrow pass through") {
            try await MainActor.run {
                let c = PanelController.shared, r = c.state.notch.rect
                let before = c.state.mode
                defer { c.state.mode = before }
                let arrowY = r.minY - 15
                let cases: [(String, PanelState.Mode, CGPoint, Bool)] = [
                    ("arrow", .hint, CGPoint(x: r.midX, y: arrowY), true),
                    ("notch", .hint, CGPoint(x: r.midX, y: r.midY), true),
                    ("left of arrow", .hint, CGPoint(x: r.midX - 45, y: arrowY), false),
                    ("right of arrow", .hint, CGPoint(x: r.midX + 45, y: arrowY), false),
                    ("below arrow", .hint, CGPoint(x: r.midX, y: r.minY - 40), false),
                    ("arrow's spot when hidden", .hidden, CGPoint(x: r.midX, y: arrowY), false),
                ]
                for (name, mode, p, expected) in cases {
                    c.state.mode = mode
                    if c.catchesClicks(at: p) != expected {
                        throw NSError(domain: "selftest", code: 1, userInfo: [NSLocalizedDescriptionKey: "wrong at: \(name)"])
                    }
                }
                return "\(cases.count) spots"
            }
        }

        // Sample image with text on it (also used for OCR).
        let imageURL = dir.appendingPathComponent("sample.png")
        let textImage = NSImage(size: NSSize(width: 900, height: 300), flipped: false) { r in
            NSColor.white.setFill(); r.fill()
            let s = NSAttributedString(string: "Market equilibrium happens\nwhere supply meets demand.",
                                       attributes: [.font: NSFont.systemFont(ofSize: 44), .foregroundColor: NSColor.black])
            s.draw(at: NSPoint(x: 30, y: 90))
            return true
        }
        let cg = textImage.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        try? Converter.encode(cg, type: .png, quality: 1)?.write(to: imageURL)

        // Sample documents.
        let mdURL = dir.appendingPathComponent("notes.md")
        try? "# Notes\n\nSome **bold** text and a list.\n\n- one\n- two\n".write(to: mdURL, atomically: true, encoding: .utf8)
        let txtURL = dir.appendingPathComponent("essay.txt")
        try? String(repeating: "This is a paragraph of an essay. ", count: 200).write(to: txtURL, atomically: true, encoding: .utf8)

        for f in ["jpg", "heic", "pdf", "tiff", "gif", "icns", "bmp"] {
            await check("image → \(f)") {
                let out = try await Converter.convert(imageURL, to: Converter.imageFormats.first { $0.ext == f }!, destination: dir)
                return "\(out.lastPathComponent) \(formatBytes(fileSize(out)))"
            }
        }
        for format in Converter.imageFormats where format.ffmpeg {
            guard Converter.isAvailable(format) else { print("SKIP  image → \(format.ext) (\(Converter.unavailableReason(format)))"); continue }
            await check("image → \(format.ext) (ffmpeg)") {
                let out = try await Converter.convert(imageURL, to: format, destination: dir)
                return "\(out.lastPathComponent) \(formatBytes(fileSize(out)))"
            }
        }

        var essayPDF: URL?
        for f in ["pdf", "docx", "rtf", "html", "odt"] {
            await check("text → \(f)") {
                let out = try await Converter.convert(txtURL, to: Converter.documentFormats.first { $0.ext == f }!, destination: dir)
                if f == "pdf" { essayPDF = out }
                return "\(out.lastPathComponent) \(formatBytes(fileSize(out)))"
            }
        }
        await check("markdown → docx") {
            let out = try await Converter.convert(mdURL, to: Converter.documentFormats.first { $0.ext == "docx" }!, destination: dir)
            return out.lastPathComponent
        }
        await check("docx → markdown") {
            let docx = dir.appendingPathComponent("trip.docx")
            try await MainActor.run {
                let styled = NSMutableAttributedString()
                styled.append(NSAttributedString(string: "Trip Plan\n", attributes: [.font: NSFont.boldSystemFont(ofSize: 24)]))
                styled.append(NSAttributedString(string: "Pack the ", attributes: [.font: NSFont.systemFont(ofSize: 12)]))
                styled.append(NSAttributedString(string: "passport", attributes: [.font: NSFont.boldSystemFont(ofSize: 12)]))
                styled.append(NSAttributedString(string: " and charger.\n", attributes: [.font: NSFont.systemFont(ofSize: 12)]))
                try Converter.writeRich(styled, ext: "docx", out: docx)
            }
            let out = try await Converter.convert(docx, to: Converter.documentFormats.first { $0.ext == "md" }!, destination: dir)
            let md = try String(contentsOf: out, encoding: .utf8)
            guard md.contains("# Trip Plan"), md.contains("**passport**") else { throw ConvertError("got: \(md)") }
            return md.replacingOccurrences(of: "\n", with: " ⏎ ")
        }
        print("SKIP  docx → pages (needs to drive the Pages app; not run in tests)")
        let imagePDF = dir.appendingPathComponent("sample.pdf")
        if let essayPDF {
            await check("pdf pages") { "\(PDFDocument(url: essayPDF)?.pageCount ?? 0) pages" }
            await check("pdf → png") {
                let out = try await Converter.convert(essayPDF, to: Converter.pdfFormats.first { $0.ext == "png" }!, destination: dir)
                let n = (try? FileManager.default.contentsOfDirectory(atPath: out.path).count) ?? 1
                return "\(out.lastPathComponent) (\(n) files)"
            }
            await check("pdf → txt") {
                let out = try await Converter.convert(essayPDF, to: Converter.pdfFormats.first { $0.ext == "txt" }!, destination: dir)
                return "\(formatBytes(fileSize(out)))"
            }
            for f in ["docx", "rtf", "html"] {
                await check("pdf → \(f)") {
                    let out = try await Converter.convert(essayPDF, to: Converter.pdfFormats.first { $0.ext == f }!, destination: dir)
                    let back = try await MainActor.run { try Converter.loadAttributed(out).string }
                    guard back.count > 200 else { throw ConvertError("only \(back.count) characters came through") }
                    return "\(out.lastPathComponent) \(formatBytes(fileSize(out))), \(back.count) characters"
                }
            }
            if Converter.isAvailable(Converter.pdfFormats.first { $0.ext == "mp3" }!) {
                await check("pdf → mp3 (read aloud)") {
                    let out = try await Converter.convert(essayPDF, to: Converter.pdfFormats.first { $0.ext == "mp3" }!, destination: dir)
                    return "\(out.lastPathComponent) \(formatBytes(fileSize(out)))"
                }
            }
            await check("merge") {
                await MainActor.run {
                    let m = MergeModel.shared
                    m.clear()
                    m.add([essayPDF, imagePDF])
                    m.selectAll(m.docs[1])
                    m.toggle(m.docs[0], page: 0)
                    m.name = "Merged-test"
                }
                let out = try await MainActor.run { try MergeModel.shared.merge() }
                return "\(out.lastPathComponent) \(PDFDocument(url: out)?.pageCount ?? 0) pages"
            }
            await check("sign") {
                let out = try await MainActor.run { () throws -> URL in
                    let s = SignModel.shared
                    s.open(essayPDF)
                    s.placeDate()
                    s.placeText("Archisa")
                    return try s.save()
                }
                return "\(out.lastPathComponent) \(PDFDocument(url: out)?.pageCount ?? 0) pages"
            }
            await check("compress pdf (to 20 KB)") {
                let r = try await Compressor.compress(essayPDF, target: 20_000)
                return "\(formatBytes(r.before)) → \(formatBytes(r.after)) \(r.note ?? "")"
            }
        }
        await check("compress image (to 30 KB)") {
            let r = try await Compressor.compress(imageURL, target: 30_000)
            return "\(formatBytes(r.before)) → \(formatBytes(r.after))"
        }
        await check("zip other file") {
            let r = try await Compressor.compress(mdURL, target: 1_000)
            return r.url.lastPathComponent
        }
        // Video and audio (sample clips are generated with ffmpeg when it's installed).
        if let ff = Converter.ffmpegPath {
            let video = dir.appendingPathComponent("clip.mp4")
            let audio = dir.appendingPathComponent("tone.wav")
            try? await Converter.run(ff, ["-y", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc=duration=3:size=640x360:rate=24",
                                          "-f", "lavfi", "-i", "sine=frequency=440:duration=3", "-c:v", "libx264", "-pix_fmt", "yuv420p",
                                          "-c:a", "aac", "-shortest", video.path])
            try? await Converter.run(ff, ["-y", "-loglevel", "error", "-f", "lavfi", "-i", "sine=frequency=440:duration=3", audio.path])
            for format in Converter.videoFormats where Converter.isAvailable(format) {
                await check("video → \(format.ext)") {
                    let out = try await Converter.convert(video, to: format, resize: .half, destination: dir)
                    return "\(out.lastPathComponent) \(formatBytes(fileSize(out)))"
                }
            }
            for format in Converter.audioFormats where Converter.isAvailable(format) {
                await check("audio → \(format.ext)") {
                    let out = try await Converter.convert(audio, to: format, destination: dir)
                    return "\(out.lastPathComponent) \(formatBytes(fileSize(out)))"
                }
            }
            await check("compress video (to 100 KB)") {
                let r = try await Compressor.compress(video, target: 100_000)
                return "\(formatBytes(r.before)) → \(formatBytes(r.after))"
            }
        }
        await check("OCR") {
            let text = TextGrab.recognize(cg, keepLines: false)
            guard text.lowercased().contains("supply") else { throw ConvertError("got: \(text)") }
            return "“\(text)”"
        }
        await check("clipboard save to folder") {
            let out = dir.appendingPathComponent("clip-saves")
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            let previous = AppSettings.shared.clipSaveFolder
            defer { AppSettings.shared.clipSaveFolder = previous }
            AppSettings.shared.clipSaveFolder = out.path
            await MainActor.run {
                ClipboardStore.shared.saveToFolder(ClipItem(kind: .image, text: "Image", imageFile: imageURL.path))
                ClipboardStore.shared.saveToFolder(ClipItem(kind: .text, text: "Meeting notes: call back at 3pm"))
            }
            let names = try FileManager.default.contentsOfDirectory(atPath: out.path).sorted()
            guard names.count == 2 else { throw ConvertError("got \(names)") }
            return names.joined(separator: ", ")
        }
        await check("color formats") {
            let hex = ColorPick.hex(NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1)) ?? ""
            let all = ColorPick.Style.allCases.map { ColorPick.format(hex, $0) }
            guard all == ["#FF8000", "rgb(255, 128, 0)", "hsl(30, 100%, 50%)"] else { throw ConvertError("got \(all)") }
            return all.joined(separator: "  ")
        }
        await check("keep awake") {
            await MainActor.run { KeepAwake.shared.start(minutes: 1) }
            let on = await Shell.output("/usr/bin/pmset", ["-g", "assertions"]) ?? ""
            await MainActor.run { KeepAwake.shared.stop() }
            let off = await Shell.output("/usr/bin/pmset", ["-g", "assertions"]) ?? ""
            guard on.contains("Archisa Tools: Keep Awake"), !off.contains("Archisa Tools: Keep Awake") else {
                throw ConvertError("sleep block didn't turn on and off")
            }
            return "blocks sleep while on, released when off"
        }
        await check("timer parse") {
            let cases = ["7m": 420.0, "1h 20": 4800, "90s": 90, "25": 1500, "1:30": 90, "1h20m": 4800]
            for (input, want) in cases where TimerModel.parse(input) != want {
                throw ConvertError("\(input) → \(String(describing: TimerModel.parse(input)))")
            }
            return "\(cases.count) cases"
        }
        await check("clipboard classify") {
            guard ClipboardStore.classify("https://apple.com") == .link,
                  ClipboardStore.classify("#0A84FF") == .color,
                  ClipboardStore.classify("hello there") == .text else { throw ConvertError("wrong kind") }
            return "ok"
        }
        print("Done. Output files are in \(dir.path)")
    }
}
