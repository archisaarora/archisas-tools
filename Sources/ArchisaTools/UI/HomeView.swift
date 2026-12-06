import SwiftUI

/// Something that sits on a half circle: one tool, or the "File Tools" group.
enum ArcItem: Hashable {
    case tool(ToolID)
    case group(ToolGroup)
}

/// A half circle hanging from the notch with items spread along its arc and
/// something in the middle. Used by the home page and the File Tools page.
struct ArcPage<Hub: View>: View {
    @EnvironmentObject var state: PanelState
    @EnvironmentObject var settings: AppSettings
    let items: [ArcItem]
    @ViewBuilder var hub: Hub
    @State private var dragging: ToolID?

    /// Sized so the panel around it is exactly a half circle.
    private var size: CGSize {
        let height = UI.semicircleRadius + UI.shoulder - state.notch.rect.height - 4 - 14
        return CGSize(width: UI.width, height: max(height, 200))
    }

    /// The circle's centre in this page's coordinates: top middle of the panel.
    private var centre: CGPoint { CGPoint(x: size.width / 2, y: -(state.notch.rect.height + 4)) }

    private func position(_ i: Int, of count: Int) -> CGPoint {
        // Fewer items sit closer together around the bottom instead of spreading to the edges.
        let spread = min(144.0, Double(max(count - 1, 1)) * 30)
        let start = 90 - spread / 2, end = 90 + spread / 2
        let t = count > 1 ? Double(i) / Double(count - 1) : 0.5
        let angle = (start + (end - start) * (1 - t)) * .pi / 180
        let radius = UI.semicircleRadius - 58
        return CGPoint(x: centre.x + radius * cos(angle), y: centre.y + radius * sin(angle))
    }

    var body: some View {
        ZStack {
            hub.position(x: centre.x, y: centre.y + 112)
            ForEach(Array(items.enumerated()), id: \.element) { i, item in
                tile(item).position(position(i, of: items.count))
            }
        }
        .frame(width: size.width, height: size.height)
    }

    @ViewBuilder private func tile(_ item: ArcItem) -> some View {
        switch item {
        case .group(let g):
            ArcTile(symbol: g.symbol, title: g.title, note: nil)
                .onTapGesture { state.route = .group(g) }
        case .tool(let tool):
            ToolTile(tool: tool)
                .onTapGesture { state.route = .tool(tool) }
                .onDrag {
                    dragging = tool
                    return NSItemProvider(object: tool.rawValue as NSString)
                }
                .onDrop(of: [.text], delegate: ReorderDelegate(item: tool, items: $settings.toolOrder, dragging: $dragging))
        }
    }
}

/// The home page: everyday tools, plus one square per group (File Tools, Screen Tools).
struct HomeView: View {
    @EnvironmentObject var state: PanelState
    @EnvironmentObject var settings: AppSettings

    private var items: [ArcItem] {
        var items: [ArcItem] = []
        var added: Set<ToolGroup> = []
        for tool in settings.toolOrder where !settings.hiddenTools.contains(tool) {
            if let g = tool.group {
                // A group takes the spot of its first tool in your order.
                if added.insert(g).inserted { items.append(.group(g)) }
            } else {
                items.append(.tool(tool))
            }
        }
        return items
    }

    var body: some View {
        ArcPage(items: items) {
            VStack(spacing: 8) {
                Text(settings.toolsTitle).font(.app(size: 12.5, weight: .semibold)).lineLimit(1)
                IconButton("gearshape", help: "Settings") { state.route = .settings }
            }
        }
    }
}

/// A group's own half circle, e.g. File Tools: PDF Merge, PDF Sign, Convert and Compress.
struct GroupView: View {
    let group: ToolGroup
    @EnvironmentObject var state: PanelState
    @EnvironmentObject var settings: AppSettings

    private var items: [ArcItem] {
        settings.toolOrder.filter { $0.group == group && !settings.hiddenTools.contains($0) }.map { .tool($0) }
    }

    var body: some View {
        ArcPage(items: items) {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Symbol(group.symbol, size: 11.5)
                    Text(group.title).font(.app(size: 12.5, weight: .semibold))
                }
                IconButton("chevron.left", help: "All tools") { state.route = .home }
                if group == .files {
                    HStack(spacing: 4) {
                        Kbd("⇧")
                        Text("while dragging a file to convert")
                    }
                    .font(.app(size: 9))
                    .foregroundStyle(UI.faint)
                    .padding(.top, 4)
                }
            }
        }
    }
}

/// A small rounded square with an icon and a name.
struct ArcTile<Accessory: View>: View {
    let symbol: String
    let title: String
    var note: String?
    var highlighted: Color? = nil
    @ViewBuilder var accessory: Accessory
    @EnvironmentObject var settings: AppSettings
    @State private var hover = false

    static var side: CGFloat { 62 }

    var body: some View {
        VStack(spacing: 5) {
            if Accessory.self == EmptyView.self {
                Symbol(symbol, size: 16, color: Color.ink.opacity(hover ? 0.95 : 0.7)).frame(height: 18)
            } else {
                accessory
            }
            Text(title).font(.app(size: 9.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            if let note { Text(note).font(.app(size: 8.5)).foregroundStyle(UI.dim) }
        }
        .padding(.horizontal, 4)
        .frame(width: ArcTile.side, height: ArcTile.side)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(highlighted.map { $0.opacity(0.24) }
                  ?? Color(hex: settings.tileTint).opacity(hover ? UI.tileHover : UI.tile)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(highlighted.map { $0.opacity(0.6) } ?? UI.line, lineWidth: 0.5))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .scaleEffect(hover ? 1.08 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hover)
        .onHover { hover = $0 }
        .help(title)
    }
}

extension ArcTile where Accessory == EmptyView {
    init(symbol: String, title: String, note: String?, highlighted: Color? = nil) {
        self.init(symbol: symbol, title: title, note: note, highlighted: highlighted) { EmptyView() }
    }
}

/// One tool on the arc, with live state: the timer's countdown, how full the shelf is,
/// whether Keep Awake is on, what's playing.
struct ToolTile: View {
    let tool: ToolID
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var timer: TimerModel
    @ObservedObject private var shelf = ShelfStore.shared
    @ObservedObject private var awake = KeepAwake.shared
    @ObservedObject private var music = NowPlaying.shared

    var body: some View {
        switch tool {
        case .timer where timer.running:
            ArcTile(symbol: tool.symbol, title: tool.title, note: nil, highlighted: settings.accentColor) {
                Text(timer.remainingString).font(.app(size: 13, weight: .semibold).monospacedDigit())
            }
        case .keepAwake where awake.isOn:
            ArcTile(symbol: tool.symbol, title: tool.title, note: nil, highlighted: settings.accentColor) {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(awake.remainingShort).font(.app(size: 12, weight: .semibold).monospacedDigit())
                }
            }
        case .nowPlaying:
            ArcTile(symbol: tool.symbol, title: music.track?.title ?? tool.title, note: nil) {
                if let art = music.track?.artwork {
                    Image(nsImage: art).resizable().scaledToFill()
                        .frame(width: 20, height: 20)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                } else {
                    Symbol(music.track?.playing == true ? "waveform" : tool.symbol, size: 16, color: Color.ink.opacity(0.7))
                        .frame(height: 18)
                }
            }
            .onAppear { music.watch() }
            .onDisappear { music.unwatch() }
        default:
            ArcTile(symbol: tool.symbol, title: tool.title,
                    note: tool == .shelf && shelf.count > 0 ? "\(shelf.count)/3" : nil)
        }
    }
}
