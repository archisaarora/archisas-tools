import SwiftUI

/// The home page: a half circle hanging from the notch, with the tools on an arc.
struct HomeView: View {
    @EnvironmentObject var state: PanelState
    @EnvironmentObject var settings: AppSettings
    @State private var dragging: ToolID?

    private var tools: [ToolID] { settings.toolOrder.filter { !settings.hiddenTools.contains($0) } }

    /// The page is sized so the panel around it is exactly a half circle.
    private var size: CGSize {
        let r = UI.semicircleRadius
        let height = r + UI.shoulder - state.notch.rect.height - 4 - 14
        return CGSize(width: UI.width, height: max(height, 200))
    }

    /// The circle's centre in this page's coordinates: top middle of the panel.
    private var centre: CGPoint { CGPoint(x: size.width / 2, y: -(state.notch.rect.height + 4)) }

    private func position(_ i: Int, of count: Int) -> CGPoint {
        // Spread the tools evenly along the arc, from just below the notch on one side to the other.
        let start = 18.0, end = 162.0
        let t = count > 1 ? Double(i) / Double(count - 1) : 0.5
        let angle = (start + (end - start) * (1 - t)) * .pi / 180
        let radius = UI.semicircleRadius - 64
        return CGPoint(x: centre.x + radius * cos(angle), y: centre.y + radius * sin(angle))
    }

    var body: some View {
        ZStack {
            hub.position(x: centre.x, y: centre.y + 116)
            ForEach(Array(tools.enumerated()), id: \.element) { i, tool in
                ToolTile(tool: tool)
                    .onTapGesture { state.route = .tool(tool) }
                    .onDrag {
                        dragging = tool
                        return NSItemProvider(object: tool.rawValue as NSString)
                    }
                    .onDrop(of: [.text], delegate: ReorderDelegate(item: tool, items: $settings.toolOrder, dragging: $dragging))
                    .position(position(i, of: tools.count))
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// The middle of the half circle: name, settings and a hint.
    private var hub: some View {
        VStack(spacing: 8) {
            Text(settings.toolsTitle).font(.app(size: 12.5, weight: .semibold)).lineLimit(1)
            IconButton("gearshape", help: "Settings") { state.route = .settings }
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

/// One tool on the arc: a small rounded square with an icon and a name.
struct ToolTile: View {
    let tool: ToolID
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var timer: TimerModel
    @ObservedObject private var shelf = ShelfStore.shared
    @State private var hover = false

    static let side: CGFloat = 66
    private var live: Bool { tool == .timer && timer.running }

    var body: some View {
        VStack(spacing: 5) {
            if live {
                Text(timer.remainingString).font(.app(size: 13, weight: .semibold).monospacedDigit())
            } else {
                Symbol(tool.symbol, size: 16, color: Color.ink.opacity(hover ? 0.95 : 0.7))
                    .frame(height: 18)
            }
            Text(tool.title).font(.app(size: 9.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            if tool == .shelf && shelf.count > 0 {
                Text("\(shelf.count)/3").font(.app(size: 8.5)).foregroundStyle(UI.dim)
            }
        }
        .padding(.horizontal, 4)
        .frame(width: ToolTile.side, height: ToolTile.side)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(live ? settings.accentColor.opacity(0.24)
                  : Color(hex: settings.tileTint).opacity(hover ? UI.tileHover : UI.tile)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(live ? settings.accentColor.opacity(0.6) : UI.line, lineWidth: 0.5))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .scaleEffect(hover ? 1.08 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hover)
        .onHover { hover = $0 }
        .help(tool.title)
    }
}
