import Charts
import SwiftUI

/// The gallery tile that opens the Custom Graph, laid out like the chart tiles beside it.
struct CustomGraphTile: View {
    @Environment(\.colorScheme) private var scheme

    /// A made-up shape that hints at mixing chart types: stacked bars under a line.
    private static let sample: [(x: Int, low: Double, high: Double, line: Double)] = [
        (0, 3, 2, 4), (1, 4, 2, 5), (2, 3, 3, 5.5), (3, 5, 2, 6.5), (4, 4, 4, 7), (5, 6, 3, 8.5),
    ]

    var body: some View {
        NavigationLink(value: DataRoute.customGraph) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Custom Graph").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Text("Any metric, any axis").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Chart(Self.sample, id: \.x) { bar in
                    BarMark(x: .value("X", "\(bar.x)"), yStart: .value("Y", 0), yEnd: .value("Y", bar.low), width: .ratio(0.6))
                        .foregroundStyle(ChartPalette.color(at: 0, scheme: scheme).opacity(0.8))
                    BarMark(x: .value("X", "\(bar.x)"), yStart: .value("Y", bar.low), yEnd: .value("Y", bar.low + bar.high),
                            width: .ratio(0.6))
                        .foregroundStyle(ChartPalette.color(at: 2, scheme: scheme).opacity(0.8))
                    LineMark(x: .value("X", "\(bar.x)"), y: .value("Line", bar.line + 2))
                        .foregroundStyle(ChartPalette.color(at: 1, scheme: scheme))
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                        .interpolationMethod(.monotone)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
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
