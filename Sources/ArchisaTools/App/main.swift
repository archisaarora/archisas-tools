import AppKit

// Archisa Tools runs as a background "accessory" app: no Dock icon, no menu bar menu.
// Everything lives in the panel that drops down from the notch.
// Started by "Reopen app": wait for the old copy to finish quitting first, so the two
// never hold the same shortcuts or notch window at once.
if let i = CommandLine.arguments.firstIndex(of: "--after-pid"), i + 1 < CommandLine.arguments.count,
   let old = pid_t(CommandLine.arguments[i + 1]) {
    let deadline = Date().addingTimeInterval(5)
    while kill(old, 0) == 0 && Date() < deadline { usleep(50_000) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
