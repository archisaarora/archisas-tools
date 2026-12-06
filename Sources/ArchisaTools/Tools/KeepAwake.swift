import SwiftUI
import IOKit.pwr_mgt

/// Stops the Mac from going to sleep for a while (like the `caffeinate` command).
@MainActor
final class KeepAwake: ObservableObject {
    static let shared = KeepAwake()

    @Published private(set) var isOn = false
    /// When it switches itself off; nil means "until I turn it off".
    @Published private(set) var until: Date?
    /// Keep the screen on too, not just the Mac.
    @Published var screenOn: Bool {
        didSet {
            UserDefaults.standard.set(screenOn, forKey: "keepAwakeScreen")
            if isOn { restart() }
        }
    }

    private var assertion: IOPMAssertionID = 0
    private var timer: Timer?

    private init() {
        screenOn = UserDefaults.standard.object(forKey: "keepAwakeScreen") as? Bool ?? true
    }

    /// Turns it on for some minutes, or until turned off when `minutes` is nil.
    func start(minutes: Int?) {
        stop()
        let type = (screenOn ? kIOPMAssertionTypePreventUserIdleDisplaySleep
                             : kIOPMAssertionTypePreventUserIdleSystemSleep) as CFString
        guard IOPMAssertionCreateWithName(type, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                          "Archisa Tools: Keep Awake" as CFString, &assertion) == kIOReturnSuccess
        else {
            PanelController.shared.showToast(Toast(title: "Couldn't keep the Mac awake"))
            return
        }
        isOn = true
        until = minutes.map { Date().addingTimeInterval(Double($0) * 60) }
        if let until {
            timer = Timer.scheduledTimer(withTimeInterval: max(1, until.timeIntervalSinceNow), repeats: false) { _ in
                Task { @MainActor in KeepAwake.shared.stop() }
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
        isOn = false
        until = nil
    }

    private func restart() {
        let minutes = until.map { Int(ceil($0.timeIntervalSinceNow / 60)) }
        start(minutes: minutes)
    }

    /// "1:24:05", or "On" with no end.
    var remaining: String {
        guard let until else { return "On" }
        let s = max(0, Int(until.timeIntervalSinceNow))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// "45m", "2h", or "∞": fits on the tile.
    var remainingShort: String {
        guard let until else { return "∞" }
        let m = Int(ceil(max(0, until.timeIntervalSinceNow) / 60))
        return m >= 60 ? "\(m / 60)h\(m % 60 == 0 ? "" : "\(m % 60)")" : "\(m)m"
    }
}

struct KeepAwakeView: View {
    @ObservedObject private var awake = KeepAwake.shared
    @EnvironmentObject var settings: AppSettings

    private let choices: [(Int?, String)] = [(30, "30 min"), (60, "1 hour"), (120, "2 hours"), (240, "4 hours"), (nil, "No limit")]

    var body: some View {
        VStack(spacing: 0) {
            ToolHeader(title: "Keep Awake")
            HStack(alignment: .top, spacing: 10) {
                Card {
                    VStack(spacing: 8) {
                        Symbol(awake.isOn ? "cup.and.heat.waves" : "cup.and.saucer", size: 30,
                               color: awake.isOn ? settings.accentColor : UI.dim)
                            .frame(height: 40)
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            Text(awake.isOn ? awake.remaining : "Off")
                                .font(.app(size: 22, weight: .semibold).monospacedDigit())
                        }
                        Text(awake.isOn ? (awake.until == nil ? "Until you turn it off" : "left") : "Your Mac sleeps as usual")
                            .font(.app(size: 10)).foregroundStyle(UI.dim)
                        if awake.isOn {
                            Button { awake.stop() } label: { Label("Turn off", systemImage: "moon.zzz") }
                                .buttonStyle(PillButton())
                                .padding(.top, 2)
                        }
                    }
                    .frame(width: 170, height: 150)
                }
                Card(padding: 10) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Stay awake for").font(.app(size: 11, weight: .semibold)).foregroundStyle(UI.dim)
                        HStack(spacing: 6) {
                            ForEach(choices.indices, id: \.self) { i in
                                Button(choices[i].1) { awake.start(minutes: choices[i].0) }
                                    .buttonStyle(PillButton())
                            }
                        }
                        SettingRow(label: "Keep the screen on too", icon: "sun.max", divider: false) {
                            MacSwitch(isOn: $awake.screenOn)
                        }
                        .padding(.top, 4)
                        Text(awake.screenOn ? "The screen stays on and the Mac won't sleep." : "The screen can dim, but the Mac keeps running (downloads, music).")
                            .font(.app(size: 9.5)).foregroundStyle(UI.faint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(width: UI.width)
    }
}
