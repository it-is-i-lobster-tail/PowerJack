import Charts
import SwiftUI

/// Draws a Custom Graph full size on its page, or small and bare on a gallery tile.
struct CustomGraphFigure: View {
    let graph: CustomGraph
    var compact = false
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .caption) private var chartHeight: CGFloat = 280

    var body: some View {
        if graph.isEmpty {
            if compact {
                Text("No sets in these dates.").font(.footnote).foregroundStyle(.secondary)
            } else {
                ContentUnavailableView("No Sets", systemImage: "chart.xyaxis.line",
                                       description: Text("Nothing logged matches. Try a longer range or other lifts."))
                    .frame(height: chartHeight)
            }
        } else if graph.settings.style == .pie {
            StudyPiesView(pies: [graph.pie()], note: nil, compact: compact)
        } else if graph.settings.axis.isCategory {
            rows
        } else {
            columns
        }
    }

    /// Lifts and muscles run down the side as rows. Each row has a line through its middle, where its dots
    /// and bars sit, with the name just above it at the left, so long names never squeeze the marks.
    private var rows: some View {
        let settings = graph.settings
        return Chart {
            ForEach(graph.names, id: \.self) { name in
                RuleMark(y: .value(settings.axis.label, name))
                    .foregroundStyle(Color.secondary.opacity(compact ? 0 : 0.3))
                    .lineStyle(StrokeStyle(lineWidth: 0.5))
                    .annotation(position: .top, alignment: .leading, spacing: settings.style == .bar ? 12 : 4) {
                        if !compact {
                            Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
            }
            ForEach(graph.points) { point in
                rowMark(point).foregroundStyle(by: .value("Series", point.group))
            }
        }
        .chartYScale(domain: graph.names)
        .chartYAxis(.hidden)
        .chartXAxis(compact ? .hidden : .automatic)
        .chartXAxisLabel(settings.metric.isWeight && !compact ? graph.unit.symbol : "")
        .modifier(SeriesColors(graph: graph, compact: compact))
        .frame(height: compact ? nil : max(160, CGFloat(graph.names.count) * 44 + 30))
    }

    @ChartContentBuilder private func rowMark(_ point: CustomGraph.Point) -> some ChartContent {
        let settings = graph.settings
        let x = PlottableValue.value(settings.metric.label, graph.shown(point.value))
        let y = PlottableValue.value(settings.axis.label, point.name ?? "")
        switch settings.style {
        case .line:
            LineMark(x: x, y: y).symbol(.circle).symbolSize(30)
        case .scatter:
            PointMark(x: x, y: y).symbolSize(50)
        default:
            BarMark(x: x, y: y)
                .position(by: .value("Series", settings.metric.adds ? "" : point.group))
                .cornerRadius(3)
        }
    }

    /// Dates, weekdays and numbers run along the bottom.
    private var columns: some View {
        Chart(graph.points) { point in
            mark(point).foregroundStyle(by: .value("Series", point.group))
        }
        .modifier(XScale(axis: graph.settings.axis, names: graph.names))
        .chartXAxis(compact ? .hidden : .automatic)
        .chartYAxis(compact ? .hidden : .automatic)
        .chartYAxisLabel(graph.settings.metric.isWeight && !compact ? graph.unit.symbol : "")
        .chartXAxisLabel(graph.settings.axis.isWeight && !compact ? graph.unit.symbol : "")
        .modifier(SeriesColors(graph: graph, compact: compact))
        .frame(height: compact ? nil : chartHeight)
    }

    /// Bars of a best stand side by side. Bars of a total stack.
    @ChartContentBuilder private func mark(_ point: CustomGraph.Point) -> some ChartContent {
        let settings = graph.settings
        let y = PlottableValue.value(settings.metric.label, graph.shown(point.value))
        let position = settings.metric.adds ? "" : point.group
        let dot: CGFloat = compact ? 12 : 40
        switch (settings.axis, settings.style) {
        case (.date, .bar):
            BarMark(x: .value("Date", point.date ?? .now, unit: graph.bucket), y: y)
                .position(by: .value("Series", position)).cornerRadius(2)
        case (.date, .line):
            LineMark(x: .value("Date", point.date ?? .now, unit: graph.bucket), y: y)
                .interpolationMethod(.monotone).symbol(.circle).symbolSize(compact ? 0 : 20)
        case (.date, _):
            PointMark(x: .value("Date", point.date ?? .now, unit: graph.bucket), y: y).symbolSize(dot)
        case (.weekday, .bar):
            BarMark(x: .value("Weekday", point.name ?? ""), y: y)
                .position(by: .value("Series", position)).cornerRadius(3)
        case (.weekday, .line):
            LineMark(x: .value("Weekday", point.name ?? ""), y: y).symbol(.circle).symbolSize(compact ? 0 : 30)
        case (.weekday, _):
            PointMark(x: .value("Weekday", point.name ?? ""), y: y).symbolSize(dot)
        case (_, .bar):
            BarMark(x: .value(settings.axis.label, graph.shownAlong(point.number ?? 0)), y: y, width: .fixed(barWidth))
                .position(by: .value("Series", position)).cornerRadius(2)
        case (_, .line):
            LineMark(x: .value(settings.axis.label, graph.shownAlong(point.number ?? 0)), y: y)
                .symbol(.circle).symbolSize(compact ? 0 : 20)
        default:
            PointMark(x: .value(settings.axis.label, graph.shownAlong(point.number ?? 0)), y: y).symbolSize(dot)
        }
    }

    /// Thin bars when many numbers run along the bottom, so neighbors never overlap.
    private var barWidth: CGFloat {
        let count = Set(graph.points.compactMap(\.number)).count
        let width: CGFloat = count > 30 ? 4 : count > 15 ? 8 : 14
        return compact ? width / 2 : width
    }
}

/// One palette color per series, in order, with the legend only when there are series and room for it.
private struct SeriesColors: ViewModifier {
    let graph: CustomGraph
    let compact: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let domain = graph.groups.isEmpty ? [""] : graph.groups
        content
            .chartForegroundStyleScale(domain: domain, range: domain.indices.map { ChartPalette.color(at: $0, scheme: scheme) })
            .chartLegend(graph.groups.isEmpty || compact ? .hidden : .visible)
    }
}

/// Weekdays run from the week's first day, not A to Z, with each day's grid line through its marks. Numbers start near the smallest, not at zero.
private struct XScale: ViewModifier {
    let axis: GraphAxis
    let names: [String]

    func body(content: Content) -> some View {
        if axis == .weekday {
            content.chartXScale(domain: names)
                .chartXAxis {
                    AxisMarks { _ in
                        AxisGridLine(centered: true)
                        AxisValueLabel(centered: true)
                    }
                }
        } else if axis.isNumber {
            content.chartXScale(domain: .automatic(includesZero: false))
        } else {
            content
        }
    }
}
