import SwiftUI
import AppKit

final class TimerModel: ObservableObject {
    static let shared = TimerModel()

    enum Mode: String { case pomodoro, plain }
    enum Phase: String {
        case focus = "Focus"
        case shortBreak = "Short break"
        case longBreak = "Long break"
    }

    @Published var mode: Mode = .pomodoro { didSet { if oldValue != mode { reset() } } }
    @Published var phase: Phase = .focus
    @Published var session = 1
    @Published var total: TimeInterval = 25 * 60
    @Published var remaining: TimeInterval = 25 * 60
    @Published var running = false
    @Published var plainLength: TimeInterval = 10 * 60

    private var endDate: Date?
    private var ticker: Timer?
    private var settings: AppSettings { .shared }

    private init() {
        total = Double(AppSettings.shared.focusMin * 60)
        remaining = total
    }

    var showsWings: Bool { running && settings.timerInNotch }
    var fraction: Double { total > 0 ? remaining / total : 0 }
    var remainingString: String { TimerModel.format(remaining) }

    var statusLine: String {
        if mode == .plain { return running ? "Running" : (remaining < total ? "Paused" : "Ready") }
        if !running && remaining == total && phase == .focus && session == 1 { return "Ready" }
        return "\(phase.rawValue) · \(session) of 4"
    }

    static func format(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }

    func length(_ phase: Phase) -> TimeInterval {
        switch phase {
        case .focus: return Double(settings.focusMin * 60)
        case .shortBreak: return Double(settings.shortMin * 60)
        case .longBreak: return Double(settings.longMin * 60)
        }
    }

    func start() {
        guard remaining > 0 else { return }
        endDate = Date().addingTimeInterval(remaining)
        running = true
        ticker?.invalidate()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    func pause() {
        if running, let endDate { remaining = max(0, endDate.timeIntervalSinceNow.rounded(.up)) }
        running = false
        ticker?.invalidate()
        ticker = nil
    }

    func toggle() { running ? pause() : start() }

    func reset() {
        pause()
        if mode == .pomodoro {
            phase = .focus
            session = 1
            total = length(.focus)
        } else {
            total = plainLength
        }
        remaining = total
    }

    func skip() {
        let wasRunning = running
        pause()
        advance()
        if wasRunning { start() }
    }

    func setPlain(_ seconds: TimeInterval) {
        pause()
        plainLength = seconds
        if mode != .plain { mode = .plain }
        total = seconds
        remaining = seconds
    }

    /// Called when the focus/break lengths change in the UI.
    func durationsChanged() {
        guard mode == .pomodoro, !running, remaining == total else { return }
        total = length(phase)
        remaining = total
    }

    private func tick() {
        guard running, let endDate else { return }
        let r = endDate.timeIntervalSinceNow
        if r <= 0 {
            finished()
        } else {
            let shown = r.rounded(.up)
            if shown != remaining { remaining = shown }
        }
    }

    private func finished() {
        ticker?.invalidate()
        ticker = nil
        running = false
        if settings.chime { NSSound(named: "Glass")?.play() }
        if mode == .plain {
            remaining = total
            PanelController.shared.showToast(Toast(title: "Timer done", detail: TimerModel.format(total) + " is up."), duration: 6)
        } else {
            let done = phase
            advance()
            let message = done == .focus
                ? "Focus done. Take a \(phase == .longBreak ? "long" : "short") break."
                : "Break's over. Back to focus."
            PanelController.shared.showToast(Toast(title: message, detail: "Session \(session) of 4"), duration: 6)
            start()
        }
    }

    private func advance() {
        switch phase {
        case .focus:
            phase = session >= 4 ? .longBreak : .shortBreak
        case .shortBreak:
            session += 1
            phase = .focus
        case .longBreak:
            session = 1
            phase = .focus
        }
        total = length(phase)
        remaining = total
    }

    /// Understands "7m", "1h 20", "1h20m", "90s", "25" (minutes), "1:30" (min:sec), "1:00:00".
    static func parse(_ input: String) -> TimeInterval? {
        let text = input.lowercased().trimmingCharacters(in: .whitespaces)
        if text.contains(":") {
            let parts = text.split(separator: ":").compactMap { Double($0) }
            if parts.count == 2 { return parts[0] * 60 + parts[1] }
            if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
            return nil
        }
        guard let regex = try? NSRegularExpression(pattern: "([0-9]+(?:\\.[0-9]+)?)\\s*(h|hr|hrs|hour|hours|m|min|mins|minutes?|s|sec|secs|seconds?)?") else { return nil }
        let ns = text as NSString
        var total: Double = 0
        var lastUnit = ""
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let value = Double(ns.substring(with: match.range(at: 1))) else { continue }
            var unit = match.range(at: 2).location != NSNotFound ? String(ns.substring(with: match.range(at: 2)).prefix(1)) : ""
            if unit.isEmpty { unit = lastUnit == "h" ? "m" : (lastUnit == "m" ? "s" : "m") }
            total += value * (unit == "h" ? 3600 : unit == "m" ? 60 : 1)
            lastUnit = unit
        }
        return total > 0 ? total : nil
    }
}

struct TimerView: View {
    @EnvironmentObject var timer: TimerModel
    @EnvironmentObject var settings: AppSettings
    @State private var custom = ""

    var body: some View {
        VStack(spacing: 0) {
            ToolHeader(title: "Timer") {
                Seg(options: [(TimerModel.Mode.pomodoro, "Pomodoro"), (.plain, "Timer")], selection: $timer.mode)
            }
            if timer.mode == .pomodoro { pomodoro } else { plain }
        }
        .frame(width: UI.width)
    }

    private var controls: some View {
        HStack(spacing: 6) {
            IconButton("arrow.counterclockwise", help: "Reset") { timer.reset() }
            if timer.mode == .pomodoro {
                IconButton("forward.end", help: "Skip to the next part") { timer.skip() }
            }
            Button { timer.toggle() } label: {
                Label(timer.running ? "Pause" : "Start", systemImage: timer.running ? "pause.fill" : "play.fill")
            }
            .buttonStyle(PrimaryButton(full: true))
        }
    }

    private var pomodoro: some View {
        HStack(alignment: .top, spacing: 10) {
            Card {
                VStack(spacing: 0) {
                    ZStack {
                        Circle().stroke(Color.ink.opacity(0.1), lineWidth: 5)
                        Circle()
                            .trim(from: 0, to: timer.fraction)
                            .stroke(settings.accentColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 0.25), value: timer.fraction)
                        VStack(spacing: 1) {
                            Text(timer.remainingString).font(.app(size: 26, weight: .light).monospacedDigit())
                            Text(timer.phase.rawValue).font(.app(size: 10)).foregroundStyle(UI.dim)
                        }
                    }
                    .frame(width: 118, height: 118)
                    HStack(spacing: 4) {
                        ForEach(1...4, id: \.self) { i in
                            Capsule()
                                .fill(i < timer.session ? settings.accentColor.opacity(0.55)
                                      : i == timer.session ? settings.accentColor : Color.ink.opacity(0.15))
                                .frame(width: 16, height: 4)
                        }
                    }
                    .padding(.top, 10)
                    Text("Session \(timer.session) of 4").font(.app(size: 9.5)).foregroundStyle(UI.faint)
                        .padding(.top, 5)
                }
                .frame(maxWidth: .infinity)
            }
            .frame(width: 176)

            Card(padding: 10) {
                VStack(spacing: 0) {
                    SettingRow(label: "Focus", icon: "brain") {
                        Seg(options: [15, 25, 45, 50].map { ($0, "\($0)") }, selection: $settings.focusMin)
                        Text("min").font(.app(size: 9.5)).foregroundStyle(UI.faint)
                    }
                    SettingRow(label: "Short break", icon: "cup.and.saucer") {
                        Seg(options: [3, 5, 10].map { ($0, "\($0)") }, selection: $settings.shortMin)
                        Text("min").font(.app(size: 9.5)).foregroundStyle(UI.faint)
                    }
                    SettingRow(label: "Long break", icon: "sofa") {
                        Seg(options: [15, 20, 30].map { ($0, "\($0)") }, selection: $settings.longMin)
                        Text("min").font(.app(size: 9.5)).foregroundStyle(UI.faint)
                    }
                    SettingRow(label: "Countdown by the notch", icon: "rectangle.topthird.inset.filled") { MacSwitch(isOn: $settings.timerInNotch) }
                    SettingRow(label: "Chime when done", icon: "bell", divider: false) { MacSwitch(isOn: $settings.chime) }
                    controls.padding(.top, 8)
                }
            }
        }
        .onChange(of: settings.focusMin) { timer.durationsChanged() }
        .onChange(of: settings.shortMin) { timer.durationsChanged() }
        .onChange(of: settings.longMin) { timer.durationsChanged() }
    }

    private var plain: some View {
        Card {
            VStack(spacing: 0) {
                Text(TimerModel.format(timer.remaining).count <= 5 ? "00:" + TimerModel.format(timer.remaining) : TimerModel.format(timer.remaining))
                    .font(.app(size: 40, weight: .ultraLight).monospacedDigit())
                HStack(spacing: 6) {
                    ForEach([(60.0, "1", "min"), (300, "5", "min"), (600, "10", "min"),
                             (900, "15", "min"), (1800, "30", "min"), (3600, "1", "hour")], id: \.0) { preset in
                        OptionTile(title: preset.1, subtitle: preset.2,
                                   on: timer.total == preset.0 && !timer.running) {
                            timer.setPlain(preset.0)
                        }
                    }
                }
                .padding(.top, 10)
                HStack(spacing: 6) {
                    Image(systemName: "keyboard").font(.app(size: 10.5)).foregroundStyle(UI.faint)
                    TextField("Or type a time like 7m or 1h 20, then press Return", text: $custom)
                        .textFieldStyle(.plain)
                        .font(.app(size: 11.5))
                        .onSubmit {
                            if let t = TimerModel.parse(custom) {
                                timer.setPlain(t)
                                timer.start()
                                custom = ""
                            }
                        }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.well))
                .padding(.top, 8)
                controls.padding(.top, 10)
            }
        }
    }
}

/// The countdown that sits on either side of the notch while the panel is closed.
struct NotchWings: View {
    /// How far the timer sticks out on each side of the notch.
    static let reach: CGFloat = 70

    @EnvironmentObject var timer: TimerModel
    @EnvironmentObject var state: PanelState
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                Circle().stroke(.white.opacity(0.18), lineWidth: 2.5)
                Circle().trim(from: 0, to: timer.fraction)
                    .stroke(settings.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 14, height: 14)
            .padding(.leading, 16)
            Spacer(minLength: state.notch.rect.width)
            Text(timer.remainingString)
                .font(.app(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.trailing, 14)
        }
        .frame(width: state.notch.rect.width + 2 * Self.reach, height: state.notch.rect.height)
        .contentShape(Rectangle())
        .onTapGesture { PanelController.shared.open(.tool(.timer)) }
    }
}
