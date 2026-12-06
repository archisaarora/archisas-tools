import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppFont.register()
        // Look up which formats ffmpeg can make, off the main thread, before anything asks.
        DispatchQueue.global(qos: .utility).async { _ = Converter.ffmpegEncoders }
        if DevTools.handle(CommandLine.arguments) { return }
        PanelController.shared.setup()
        ClipboardStore.shared.start()
        ShelfStore.shared.start()
        DragWatcher.shared.start()
        AppDelegate.registerHotkeys()

        // Developer helper: `ArchisaTools --open timer` opens straight to a screen.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--open") {
            let name = i + 1 < args.count ? args[i + 1] : "home"
            let route: Route = name == "home" ? .home : name == "settings" ? .settings
                : ToolGroup(rawValue: name).map { .group($0) }
                ?? ToolID(rawValue: name).map { .tool($0) } ?? .home
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { PanelController.shared.open(route) }
            return
        }

        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "didFirstLaunch") {
            defaults.set(true, forKey: "didFirstLaunch")
            // "Start on setup": turn on launch-at-login the first time the app runs.
            try? SMAppService.mainApp.register()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                PanelController.shared.showToast(
                    Toast(title: "\(AppSettings.shared.toolsTitle) is running",
                          detail: "Hover the notch or press \(AppSettings.shared.panelHotkey.display) to open it."),
                    duration: 6)
            }
        }
    }

    // Opening the app again (from Finder or Spotlight) just opens the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        PanelController.shared.open()
        return false
    }

    static func registerHotkeys() {
        let s = AppSettings.shared
        HotKeyCenter.shared.register(id: 1, combo: s.panelHotkey) { PanelController.shared.toggle() }
        HotKeyCenter.shared.register(id: 2, combo: s.grabHotkey) { TextGrab.start() }
        HotKeyCenter.shared.register(id: 3, combo: s.clipHotkey) { PanelController.shared.toggle(.tool(.clipboard)) }
    }
}
