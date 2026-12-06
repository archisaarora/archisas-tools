import AppKit

/// Where the notch is. On Macs without a notch, a 200 pt "virtual notch"
/// in the middle of the menu bar is used instead.
struct NotchGeometry {
    var screen: NSScreen
    var rect: CGRect      // screen coordinates (origin bottom-left)
    var hasNotch: Bool

    static func current() -> NotchGeometry {
        let screens = NSScreen.screens
        let screen = screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? screens[0]
        let f = screen.frame
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            let w = f.width - left.width - right.width
            let h = screen.safeAreaInsets.top
            return NotchGeometry(screen: screen,
                                 rect: CGRect(x: f.midX - w / 2, y: f.maxY - h, width: w, height: h),
                                 hasNotch: true)
        }
        let bar = max(f.maxY - screen.visibleFrame.maxY, 24)
        return NotchGeometry(screen: screen,
                             rect: CGRect(x: f.midX - 100, y: f.maxY - bar, width: 200, height: bar),
                             hasNotch: false)
    }
}
