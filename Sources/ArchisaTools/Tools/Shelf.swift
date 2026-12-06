import AppKit
import SwiftUI

/// Three slots that hold files for a while, so you can park a file, go
/// somewhere else, and drag it out again.
final class ShelfStore: ObservableObject {
    static let shared = ShelfStore()

    struct Item: Codable, Equatable {
        var path: String
        var added: Date
        var url: URL { URL(fileURLWithPath: path) }
    }

    @Published var slots: [Item?] = [nil, nil, nil] { didSet { save() } }
    private var timer: Timer?

    var count: Int { slots.compactMap { $0 }.count }

    func start() {
        if let data = UserDefaults.standard.data(forKey: "shelf"),
           let saved = try? JSONDecoder().decode([Item?].self, from: data), saved.count == 3 {
            slots = saved
        }
        prune()
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.prune() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    @discardableResult
    func add(_ urls: [URL]) -> Int {
        var added = 0
        for url in urls {
            guard !slots.contains(where: { $0?.path == url.path }),
                  let i = slots.firstIndex(where: { $0 == nil }) else { continue }
            slots[i] = Item(path: url.path, added: Date())
            added += 1
        }
        return added
    }

    func remove(at index: Int) { slots[index] = nil }
    func clear() { slots = [nil, nil, nil] }

    /// Removes files that no longer exist, and old ones if auto-clear is on.
    private func prune() {
        let maxAge: TimeInterval? = [nil, 3600, 86400][AppSettings.shared.shelfAutoClear]
        for i in slots.indices {
            guard let item = slots[i] else { continue }
            let missing = !FileManager.default.fileExists(atPath: item.path)
            let expired = maxAge.map { Date().timeIntervalSince(item.added) > $0 } ?? false
            if missing || expired { slots[i] = nil }
        }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(slots), forKey: "shelf")
    }
}

struct ShelfView: View {
    @ObservedObject private var shelf = ShelfStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ToolHeader(title: "Shelf") {
                Button { shelf.clear() } label: { Label("Clear all", systemImage: "xmark") }.buttonStyle(PillButton())
            }
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { i in ShelfSlot(index: i, large: true) }
            }
            Text("Drag a file out of a slot into any app. It leaves the shelf when you do. Drag files onto the notch to add them.")
                .font(.app(size: 10)).foregroundStyle(UI.faint)
                .padding(.top, 8).padding(.horizontal, 2)
        }
        .frame(width: UI.width)
    }
}

/// The compact drop zone that opens when you drag a file to the notch.
struct ShelfDropView: View {
    @ObservedObject private var shelf = ShelfStore.shared
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { i in ShelfSlot(index: i, large: false) }
            }
            Label(shelf.count == 3 ? "Shelf is full. Drag something out first." : "Shelf · \(shelf.count) of 3 used",
                  systemImage: "tray")
                .font(.app(size: 10.5)).foregroundStyle(UI.dim)
        }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            loadFileURLs(providers) { ShelfStore.shared.add($0) }
            return true
        }
    }
}

struct ShelfSlot: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject private var shelf = ShelfStore.shared
    let index: Int
    let large: Bool
    @State private var targeted = false

    var body: some View {
        let w: CGFloat = large ? (UI.width - 16) / 3 : 100
        let h: CGFloat = large ? 118 : 68
        Group {
            if let item = shelf.slots[index] {
                ZStack(alignment: .topTrailing) {
                    VStack(spacing: large ? 6 : 4) {
                        FileThumb(url: item.url, size: large ? 52 : 30)
                        VStack(spacing: 2) {
                            Text(item.url.lastPathComponent)
                                .font(.app(size: large ? 11 : 9.5, weight: .semibold))
                                .lineLimit(1).truncationMode(.middle)
                            if large {
                                Text("\(formatBytes(fileSize(item.url))) · \(shortAgo(item.added))")
                                    .font(.app(size: 9.5)).foregroundStyle(UI.faint)
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                    .frame(width: w, height: h)
                    // Invisible AppKit view on top that starts a real file drag.
                    .overlay(FileDragSource(url: item.url) { moved in
                        if moved { shelf.remove(at: index) }
                    })
                    if large {
                        IconButton("xmark", help: "Remove") { shelf.remove(at: index) }
                            .scaleEffect(0.8)
                            .padding(4)
                    }
                }
                .background(RoundedRectangle(cornerRadius: large ? 13 : 11, style: .continuous)
                    .fill(Color(hex: settings.tileTint).opacity(large ? UI.tile : UI.tileHover)))
                .overlay(RoundedRectangle(cornerRadius: large ? 13 : 11, style: .continuous)
                    .strokeBorder(UI.line, lineWidth: 0.5))
            } else {
                Image(systemName: targeted ? "arrow.down" : "plus")
                    .font(.app(size: 13, weight: .light))
                    .foregroundStyle(targeted ? Color.ink : UI.faint)
                    .frame(width: w, height: h)
                    .background(RoundedRectangle(cornerRadius: large ? 13 : 11, style: .continuous)
                        .fill(targeted ? settings.accentColor.opacity(0.22) : .clear))
                    .overlay(RoundedRectangle(cornerRadius: large ? 13 : 11, style: .continuous)
                        .strokeBorder(targeted ? settings.accentColor : Color.ink.opacity(0.22),
                                      style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
                    .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
                        loadFileURLs(providers) { ShelfStore.shared.add($0) }
                        return true
                    }
            }
        }
    }
}

/// Lets SwiftUI start a real Finder-style file drag, and tells us when it lands.
struct FileDragSource: NSViewRepresentable {
    let url: URL
    let onEnd: (Bool) -> Void

    func makeNSView(context: Context) -> DragSourceView {
        let v = DragSourceView()
        v.url = url
        v.onEnd = onEnd
        return v
    }

    func updateNSView(_ v: DragSourceView, context: Context) {
        v.url = url
        v.onEnd = onEnd
    }
}

final class DragSourceView: NSView, NSDraggingSource {
    var url: URL?
    var onEnd: ((Bool) -> Void)?
    private var downEvent: NSEvent?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) { downEvent = event }

    override func mouseDragged(with event: NSEvent) {
        guard let down = downEvent, let url else { return }
        downEvent = nil
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 64, height: 64)
        let p = convert(down.locationInWindow, from: nil)
        item.setDraggingFrame(NSRect(x: p.x - 32, y: p.y - 32, width: 64, height: 64), contents: icon)
        beginDraggingSession(with: [item], event: down, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        // A plain click opens the file.
        if downEvent != nil, let url { NSWorkspace.shared.open(url) }
        downEvent = nil
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .generic] : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onEnd?(operation != [])
    }
}
