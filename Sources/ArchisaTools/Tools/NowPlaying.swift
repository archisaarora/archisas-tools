import SwiftUI
import AppKit

/// Runs a command in the background and returns what it printed (nil if it failed).
enum Shell {
    static func output(_ bin: String, _ args: [String]) async -> String? {
        await withCheckedContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: bin)
                p.arguments = args
                let out = Pipe()
                p.standardOutput = out
                p.standardError = FileHandle.nullDevice
                guard (try? p.run()) != nil else { c.resume(returning: nil); return }
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                c.resume(returning: p.terminationStatus == 0 ? text : nil)
            }
        }
    }
}

/// What's playing in Apple Music or Spotify, with play/pause and skip.
/// It asks the apps directly (macOS asks you once to allow that), and only while
/// Now Playing is on screen. It never opens a music app that isn't already running.
@MainActor
final class NowPlaying: ObservableObject {
    static let shared = NowPlaying()

    enum Player: String, CaseIterable {
        case spotify = "com.spotify.client", music = "com.apple.Music"
        var name: String { self == .spotify ? "Spotify" : "Music" }
        var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
    }

    struct Track: Equatable {
        var id: String
        var title: String
        var artist: String
        var playing: Bool
        var duration: Double
        var position: Double
        var fetched: Date
        var player: Player
        var artwork: NSImage?

        /// Where the song is now, counting the time since the last check.
        func position(at date: Date) -> Double {
            min(duration, position + (playing ? date.timeIntervalSince(fetched) : 0))
        }
    }

    enum Status: Equatable { case nothingOpen, notAllowed, idle, playing }

    @Published private(set) var track: Track?
    @Published private(set) var status: Status = .nothingOpen
    /// Turned on the first time you open Now Playing, so the home square
    /// doesn't trigger macOS's permission question by itself.
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey: "nowPlayingEnabled")

    private var watchers = 0
    private var timer: Timer?
    private var artworkFor: String?

    func enable() {
        guard !enabled else { return }
        enabled = true
        UserDefaults.standard.set(true, forKey: "nowPlayingEnabled")
        refresh()
    }

    func watch() {
        watchers += 1
        guard watchers == 1 else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            Task { @MainActor in NowPlaying.shared.refresh() }
        }
    }

    func unwatch() {
        watchers = max(0, watchers - 1)
        if watchers == 0 { timer?.invalidate(); timer = nil }
    }

    func refresh() {
        guard enabled, !DevTools.active else { return }
        Task { await poll() }
    }

    private func poll() async {
        let running = Player.allCases.filter(\.isRunning)
        guard !running.isEmpty else { track = nil; status = .nothingOpen; return }
        var found: [Track] = []
        var failed = false
        for player in running {
            guard let out = await Shell.output("/usr/bin/osascript", ["-e", NowPlaying.script(for: player)]) else {
                failed = true
                continue
            }
            if let t = NowPlaying.parse(out, player: player) { found.append(t) }
        }
        // Prefer whichever app is actually playing.
        guard var best = found.first(where: \.playing) ?? found.first else {
            track = nil
            status = failed ? .notAllowed : .idle
            return
        }
        best.artwork = best.id == track?.id ? track?.artwork : nil
        track = best
        status = best.playing ? .playing : .idle
        if artworkFor != best.id { artworkFor = best.id; loadArtwork(for: best) }
    }

    private static func script(for player: Player) -> String {
        let artwork = player == .spotify ? "(artwork url of t)" : "\"\""
        let duration = player == .spotify ? "((duration of t) / 1000)" : "(duration of t)"
        let id = player == .spotify ? "(id of t)" : "((database ID of t) as string)"
        return """
        tell application id "\(player.rawValue)"
            set s to player state as string
            if s is "stopped" then return "stopped"
            set t to current track
            return s & linefeed & (name of t) & linefeed & (artist of t) & linefeed & \(artwork) & linefeed & (\(duration) as string) & linefeed & ((player position) as string) & linefeed & \(id)
        end tell
        """
    }

    private static func parse(_ out: String, player: Player) -> Track? {
        let lines = out.components(separatedBy: "\n")
        guard lines.count >= 7 else { return nil }
        let number = { (s: String) in Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        var t = Track(id: player.rawValue + lines[6], title: lines[1], artist: lines[2],
                      playing: lines[0] == "playing", duration: number(lines[4]), position: number(lines[5]),
                      fetched: Date(), player: player, artwork: nil)
        if !lines[3].isEmpty { t.artwork = nil; artworkURLs[t.id] = lines[3] }
        return t
    }

    private static var artworkURLs: [String: String] = [:]

    private func loadArtwork(for track: Track) {
        let id = track.id
        Task {
            var image: NSImage?
            if track.player == .spotify, let s = NowPlaying.artworkURLs[id], let url = URL(string: s),
               let (data, _) = try? await URLSession.shared.data(from: url) {
                image = NSImage(data: data)
            } else if track.player == .music {
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("archisa-artwork.dat")
                try? FileManager.default.removeItem(at: file)
                let script = """
                tell application id "com.apple.Music" to set d to raw data of artwork 1 of current track
                set f to open for access (POSIX file "\(file.path)") with write permission
                set eof f to 0
                write d to f
                close access f
                """
                if await Shell.output("/usr/bin/osascript", ["-e", script]) != nil {
                    image = NSImage(contentsOf: file)
                }
            }
            if self.track?.id == id { self.track?.artwork = image }
        }
    }

    func send(_ command: String) {
        guard let player = track?.player ?? Player.allCases.first(where: \.isRunning) else { return }
        if command == "playpause" { track?.playing.toggle(); track?.fetched = Date() }
        Task {
            _ = await Shell.output("/usr/bin/osascript", ["-e", "tell application id \"\(player.rawValue)\" to \(command)"])
            try? await Task.sleep(for: .milliseconds(300))
            refresh()
        }
    }

    static func time(_ s: Double) -> String {
        let s = max(0, Int(s))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct NowPlayingView: View {
    @ObservedObject private var music = NowPlaying.shared
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(spacing: 0) {
            ToolHeader(title: "Now Playing") {
                if let t = music.track {
                    Text(t.player.name).font(.app(size: 10)).foregroundStyle(UI.faint)
                }
            }
            Card {
                if let t = music.track { player(t) } else { empty }
            }
        }
        .frame(width: UI.width)
        .onAppear { music.enable(); music.watch() }
        .onDisappear { music.unwatch() }
    }

    private func player(_ t: NowPlaying.Track) -> some View {
        HStack(spacing: 14) {
            Group {
                if let art = t.artwork {
                    Image(nsImage: art).resizable().scaledToFill()
                } else {
                    ZStack { Color.well; Symbol("music.note", size: 26, color: UI.faint) }
                }
            }
            .frame(width: 96, height: 96)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(UI.line, lineWidth: 0.5))

            VStack(alignment: .leading, spacing: 6) {
                Text(t.title).font(.app(size: 14, weight: .semibold)).lineLimit(1)
                Text(t.artist).font(.app(size: 11)).foregroundStyle(UI.dim).lineLimit(1)
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    let pos = t.position(at: context.date)
                    VStack(spacing: 3) {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.well)
                                Capsule().fill(settings.accentColor)
                                    .frame(width: t.duration > 0 ? g.size.width * pos / t.duration : 0)
                            }
                        }
                        .frame(height: 4)
                        HStack {
                            Text(NowPlaying.time(pos))
                            Spacer()
                            Text(NowPlaying.time(t.duration))
                        }
                        .font(.app(size: 9).monospacedDigit()).foregroundStyle(UI.faint)
                    }
                }
                HStack(spacing: 10) {
                    Spacer()
                    IconButton("backward.fill", help: "Previous") { music.send("previous track") }
                    Button { music.send("playpause") } label: {
                        Image(systemName: t.playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 14))
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(settings.accentColor))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    IconButton("forward.fill", help: "Next") { music.send("next track") }
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Symbol("music.note", size: 24, color: UI.faint)
            switch music.status {
            case .notAllowed:
                Text("Allow Archisa Tools to control Music or Spotify").font(.app(size: 12, weight: .medium))
                Text("System Settings › Privacy & Security › Automation").font(.app(size: 10)).foregroundStyle(UI.dim)
                Button("Open Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                }
                .buttonStyle(PillButton())
            default:
                Text("Nothing playing").font(.app(size: 12, weight: .medium))
                Text("Play something in Music or Spotify and it shows up here.")
                    .font(.app(size: 10)).foregroundStyle(UI.dim)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 110)
    }
}
