import AppKit

// Archisa Tools runs as a background "accessory" app: no Dock icon, no menu bar menu.
// Everything lives in the panel that drops down from the notch.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
