import SwiftUI

/// The gallery's last tile, which opens the Custom Graph. Its picture is an empty canvas waiting for a chart.
struct CustomGraphTile: View {
    var body: some View {
        NavigationLink(value: DataRoute.customGraph(nil)) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Custom Graph").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Text("Build your own").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                EmptyCanvas()
                    .aspectRatio(1.7, contentMode: .fit)
                    .padding(.top, 4)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .powerJackGroupedCard()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Custom Graph")
        .accessibilityHint("Opens a graph you build from any metric and axis.")
        .accessibilityIdentifier("data.customGraph.tile")
    }
}

/// Bare axes inside a dashed frame, with a plus in the middle.
private struct EmptyCanvas: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .foregroundStyle(.tertiary)
            GeometryReader { proxy in
                let size = proxy.size
                Path { path in
                    path.move(to: CGPoint(x: 0.14 * size.width, y: 0.18 * size.height))
                    path.addLine(to: CGPoint(x: 0.14 * size.width, y: 0.8 * size.height))
                    path.addLine(to: CGPoint(x: 0.86 * size.width, y: 0.8 * size.height))
                }
                .stroke(.tertiary, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }
}

/// A saved Custom Graph in the gallery: its name, its dates and a small copy of the graph.
struct SavedGraphTile: View {
    let saved: SavedGraph
    let history: StudyHistory
    /// While the gallery is being rearranged, holding the tile picks it up instead of opening its menu.
    var rearranging = false
    let unfavorite: () -> Void
    let delete: () -> Void

    var body: some View {
        let config = saved.config
        let graph = CustomGraph(sets: GraphSet.sets(in: history), settings: config.settings,
                                interval: config.interval(today: history.today, calendar: history.calendar),
                                unit: history.unit, calendar: history.calendar)
        NavigationLink(value: DataRoute.customGraph(saved.id)) {
            VStack(alignment: .leading, spacing: 4) {
                Text(saved.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(config.spanName(today: history.today, calendar: history.calendar))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                CustomGraphFigure(graph: graph, compact: true)
                    .aspectRatio(1.7, contentMode: .fit)
                    .padding(.top, 4)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .powerJackGroupedCard()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if !rearranging {
                if saved.isFavorite {
                    Button("Remove from Favorites", systemImage: "star.slash", role: .destructive, action: unfavorite)
                }
                Button("Delete Chart", systemImage: "trash", role: .destructive, action: delete)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(saved.name)
        .accessibilityHint("Opens your saved chart.")
        .accessibilityIdentifier("data.customGraph.saved")
    }
}
