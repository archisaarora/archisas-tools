import AppKit

/// Watches for files being dragged anywhere on screen (for example out of Finder).
///  - Dragging near the notch opens the Shelf drop zone.
///  - Holding ⇧ while dragging shows the quick-convert ring.
final class DragWatcher {
    static let shared = DragWatcher()

    private(set) var isDragging = false
    private(set) var files: [URL] = []
    private var changeCountAtMouseDown = 0
    private var monitors: [Any] = []

    func start() {
        func add(_ m: Any?) { if let m { monitors.append(m) } }

        add(NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            self?.changeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
            self?.isDragging = false
        })
        add(NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in self?.dragged() })
        add(NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in self?.ended() })
        add(NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] e in self?.modifiers(e.modifierFlags) })
    }

    private func dragged() {
        let pb = NSPasteboard(name: .drag)
        if !isDragging {
            // The drag pasteboard changes when a new drag starts.
            guard pb.changeCount != changeCountAtMouseDown else { return }
            let urls = (pb.readObjects(forClasses: [NSURL.self],
                                       options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
            guard !urls.isEmpty else { return }
            isDragging = true
            files = urls
            if PanelController.shared.state.mode == .hint { PanelController.shared.state.mode = .hidden }
        }

        let p = NSEvent.mouseLocation
        let n = PanelController.shared.state.notch.rect
        let near = CGRect(x: n.minX - 140, y: n.minY - 90, width: n.width + 280, height: n.height + 92)
        let leave = near.insetBy(dx: -120, dy: -120)
        if near.contains(p) {
            PanelController.shared.beginShelfDrop()
        } else if !leave.contains(p) {
            PanelController.shared.endShelfDrop()
        }
        modifiers(NSEvent.modifierFlags)
    }

    private func modifiers(_ flags: NSEvent.ModifierFlags) {
        guard isDragging, AppSettings.shared.shiftRing else { return }
        if flags.contains(.shift) {
            RingController.shared.show(at: NSEvent.mouseLocation, files: files)
        } else {
            RingController.shared.hide()
        }
    }

    private func ended() {
        guard isDragging else { return }
        isDragging = false
        // Give the drop a moment to land before tidying up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            RingController.shared.hide()
            PanelController.shared.endShelfDrop()
        }
    }
}
