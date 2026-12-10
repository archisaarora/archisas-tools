import SwiftUI
import AppKit
import ServiceManagement
import AVFoundation

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var state: PanelState
    @State private var dragging: ToolID?
    @State private var refresh = false
    @State private var screenOK = Permissions.screenRecording
    @State private var axOK = Permissions.accessibility
    /// Re-checks permissions every second while Settings is open, so turning one on
    /// in System Settings shows up here right away.
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                IconButton("chevron.left", help: "All tools") { state.route = .home }
                Symbol("gearshape", size: 11.5)
                Text("Settings").font(.app(size: 12.5, weight: .semibold))
                Spacer()
                Seg(options: [(0, "Look"), (1, "Keys"), (2, "Grid"), (3, "General")],
                    selection: $state.settingsTab,
                    symbols: ["paintpalette", "command", "square.grid.2x2", "slider.horizontal.3"])
            }
            .frame(height: 24)
            .padding(.bottom, 10)

            Card(padding: 10) {
                Group {
                    switch state.settingsTab {
                    case 0: look
                    case 1: keys
                    case 2: grid
                    default: general
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .frame(width: UI.width)
        .id(refresh)
        .onAppear { refresh.toggle() }
        .onReceive(tick) { _ in
            guard state.settingsTab == 3 else { return }
            let s = Permissions.screenRecording, a = Permissions.accessibility
            if s != screenOK { screenOK = s }
            if a != axOK { axOK = a }
        }
    }

    // MARK: Tabs

    private var look: some View {
        VStack(spacing: 0) {
            SettingRow(label: "Mode", icon: "circle.lefthalf.filled") {
                Seg(options: [(true, "Light"), (false, "Dark")], selection: $settings.lightMode, symbols: ["sun.max", "moon"])
            }
            SettingRow(label: "Background", icon: "rectangle.fill") { ColorChooser(hex: $settings.bgTint, first: settings.defaultBackground) }
            SettingRow(label: "Squares", icon: "square.grid.2x2") { ColorChooser(hex: $settings.tileTint, first: "#FFFFFF") }
            SettingRow(label: "Accent", icon: "paintbrush.pointed") { ColorChooser(hex: $settings.accent, first: "#8E8E93") }
            SettingRow(label: "Mirror", icon: ToolID.mirror.symbol) {
                Seg(options: [(false, "Camera"), (true, "Fancy")], selection: $settings.mirrorFancy, symbols: ["camera", "sparkles"])
            }
            SettingRow(label: "Mirror frame", icon: "square.dashed") {
                if settings.mirrorFancy {
                    ColorChooser(hex: $settings.mirrorFrame, first: AppSettings.defaultMirrorFrame)
                } else {
                    ColorChooser(hex: $settings.cameraFrame, first: AppSettings.defaultCameraFrame, choices: AppSettings.cameraFrameChoices)
                }
            }
            SettingRow(label: "See-through", icon: "drop") {
                Slider(value: $settings.transparency, in: 0...1).controlSize(.small).frame(width: 170)
                percent(settings.transparency)
            }
            SettingRow(label: "Frost", icon: "sparkles") {
                Slider(value: $settings.blur, in: 0...1).controlSize(.small).frame(width: 170)
                percent(settings.blur)
            }
            SettingRow(label: "Corners", icon: "square", divider: false) {
                Seg(options: [(0, "Subtle"), (1, "Mac"), (2, "Round")], selection: $settings.corners)
            }
            HStack {
                Spacer()
                Button { settings.resetAppearance() } label: { Label("Reset to Mac defaults", systemImage: "arrow.counterclockwise") }
                    .buttonStyle(PillButton())
            }
            .padding(.top, 6)
        }
    }

    private var keys: some View {
        VStack(spacing: 0) {
            SettingRow(label: "Open panel", icon: "rectangle.topthird.inset.filled") { ShortcutRecorder(combo: $settings.panelHotkey) }
            SettingRow(label: "Text Grab", icon: ToolID.textGrab.symbol) { ShortcutRecorder(combo: $settings.grabHotkey) }
            SettingRow(label: "Clipboard", icon: ToolID.clipboard.symbol) { ShortcutRecorder(combo: $settings.clipHotkey) }
            SettingRow(label: "Open when the pointer enters the notch", icon: "cursorarrow.motionlines") { MacSwitch(isOn: $settings.hoverOpens) }
            SettingRow(label: "Show arrow when hovering the notch", icon: "chevron.compact.down") { MacSwitch(isOn: $settings.showHoverArrow) }
            SettingRow(label: "Hold ⇧ while dragging a file to convert", icon: "circle.dashed", divider: false) {
                MacSwitch(isOn: $settings.shiftRing)
            }
        }
    }

    private var grid: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Drag to reorder. Click to hide or show.").font(.app(size: 10.5)).foregroundStyle(UI.faint)
            FlowChips(dragging: $dragging)
        }
        .padding(.vertical, 2)
    }

    private var general: some View {
        VStack(spacing: 0) {
            SettingRow(label: "Your name", icon: "person") {
                TextField("Name", text: $settings.ownerName)
                    .textFieldStyle(.plain).font(.app(size: 11.5))
                    .multilineTextAlignment(.trailing)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.well))
                    .frame(width: 140)
                Text("\u{2019}s Tools").font(.app(size: 11.5)).foregroundStyle(UI.dim)
            }
            SettingRow(label: "Launch at login", icon: "power") { MacSwitch(isOn: launchAtLogin) }
            SettingRow(label: "Clear the shelf", icon: ToolID.shelf.symbol) {
                Seg(options: [(0, "Never"), (1, "After 1 hour"), (2, "After 1 day")], selection: $settings.shelfAutoClear)
            }
            SettingRow(label: "Save converted files to", icon: "folder") {
                Seg(options: [(0, "Same folder"), (1, "Desktop"), (2, "Shelf")], selection: $settings.convertDestination)
            }
            SettingRow(label: "Screen Recording, for Text Grab", icon: "rectangle.dashed") {
                status(screenOK)
                Button("Open") { Permissions.openScreenRecording() }.buttonStyle(PillButton())
            }
            SettingRow(label: "Camera, for Mirror", icon: "camera") {
                status(AVCaptureDevice.authorizationStatus(for: .video) == .authorized)
                Button("Open") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                }.buttonStyle(PillButton())
            }
            SettingRow(label: "Accessibility, for auto-paste", icon: "hand.point.up.left", divider: false) {
                status(axOK)
                Button("Open") { Permissions.openAccessibility() }.buttonStyle(PillButton())
            }
            HStack {
                Text("Archisa Tools \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")").font(.app(size: 10)).foregroundStyle(UI.faint)
                Spacer()
                if !screenOK || !axOK {
                    Button { Permissions.relaunch() } label: { Label("Reopen app", systemImage: "arrow.clockwise") }
                        .buttonStyle(PillButton())
                        .help("Just turned a permission on? macOS sometimes needs the app reopened.")
                }
                Button { NSApp.terminate(nil) } label: { Label("Quit", systemImage: "power") }
                    .buttonStyle(PillButton())
            }
            .padding(.top, 6)
        }
    }

    // MARK: Helpers

    private func percent(_ v: Double) -> some View {
        Text("\(Int(v * 100))%").font(.app(size: 10.5).monospacedDigit()).foregroundStyle(UI.dim)
            .frame(width: 32, alignment: .trailing)
    }

    private func status(_ ok: Bool) -> some View {
        Text(ok ? "Allowed" : "Off")
            .font(.app(size: 10.5))
            .foregroundStyle(ok ? Color(hex: UI.light ? "#248A3D" : "#30D158") : Color(hex: UI.light ? "#C93400" : "#FF9F0A"))
    }

    private var launchAtLogin: Binding<Bool> {
        Binding(
            get: { SMAppService.mainApp.status == .enabled },
            set: { on in
                do {
                    if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                } catch {
                    PanelController.shared.showToast(Toast(title: "Couldn't change launch at login",
                                                           detail: "Move Archisa Tools into Applications and try again."))
                }
                refresh.toggle()
            })
    }
}

private struct FlowChips: View {
    @EnvironmentObject var settings: AppSettings
    @Binding var dragging: ToolID?

    var body: some View {
        let rows = stride(from: 0, to: settings.toolOrder.count, by: 4).map {
            Array(settings.toolOrder[$0..<min($0 + 4, settings.toolOrder.count)])
        }
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row) { tool in
                        let hidden = settings.hiddenTools.contains(tool)
                        HStack(spacing: 6) {
                            Symbol(hidden ? "eye.slash" : tool.symbol, size: 10.5)
                            Text(tool.title).font(.app(size: 11.5))
                                .strikethrough(hidden)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(hidden ? UI.faint : Color.ink)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .frame(width: (UI.width - 20 - 18) / 4)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(hex: settings.tileTint).opacity(hidden ? UI.tile * 0.3 : UI.tile)))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UI.line, lineWidth: 0.5))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if hidden { settings.hiddenTools.remove(tool) } else { settings.hiddenTools.insert(tool) }
                        }
                        .onDrag {
                            dragging = tool
                            return NSItemProvider(object: tool.rawValue as NSString)
                        }
                        .onDrop(of: [.text], delegate: ReorderDelegate(item: tool, items: $settings.toolOrder, dragging: $dragging))
                    }
                }
            }
        }
    }
}

struct ShortcutRecorder: View {
    static var isRecording = false
    @Binding var combo: HotkeyCombo
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            if recording {
                Text("Press keys…").font(.app(size: 10.5)).foregroundStyle(UI.dim)
            } else {
                Keys(parts: combo.parts)
            }
            Button(recording ? "Cancel" : "Change") { recording ? stop() : start() }.buttonStyle(PillButton())
        }
    }

    private func start() {
        recording = true
        ShortcutRecorder.isRecording = true
        HotKeyCenter.shared.suspendAll()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil }
            if let c = HotkeyCombo(event: event) {
                combo = c
                stop()
            }
            return nil
        }
    }

    private func stop() {
        recording = false
        ShortcutRecorder.isRecording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        AppDelegate.registerHotkeys()
    }
}
