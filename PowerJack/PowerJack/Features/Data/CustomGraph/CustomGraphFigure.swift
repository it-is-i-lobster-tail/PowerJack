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
                                       description: Text("Nothing logged matches. Try a longer range or other exercises."))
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

    /// Lifts and muscles run down the side as rows. Names sit in their own column at the left, up to two lines,
    /// and the plot starts after them, so 0 is never under a name. Each row's line runs through its marks.
    private var rows: some View {
        let settings = graph.settings
        let chart = Chart {
            ForEach(graph.names, id: \.self) { name in
                RuleMark(y: .value(settings.axis.label, name))
                    .foregroundStyle(Color.secondary.opacity(compact ? 0 : 0.3))
                    .lineStyle(StrokeStyle(lineWidth: 0.5))
            }
            ForEach(graph.points) { point in
                rowMark(point).foregroundStyle(by: .value("Series", point.group))
            }
        }
        .chartYScale(domain: graph.names)
        // A touch of room at the right, so the biggest dot isn't cut by the edge.
        .chartXScale(range: .plotDimension(endPadding: 8))
        .chartYAxis(.hidden)
        .chartXAxis(compact ? .hidden : .automatic)
        .chartXAxisLabel(compact ? "" : settings.metric.axisUnit(graph.unit))
        .modifier(SeriesColors(graph: graph, compact: compact))
        return Group {
            if compact {
                chart
            } else {
                // The plot is exactly one row tall per name, so the name column beside it lines up.
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(graph.names, id: \.self) { name in
                            Text(Self.rowName(name))
                                .font(.caption).foregroundStyle(.secondary)
                                .lineLimit(2)
                                .frame(width: Self.nameWidth, height: Self.rowHeight, alignment: .leading)
                        }
                    }
                    chart.chartPlotStyle { $0.frame(height: CGFloat(graph.names.count) * Self.rowHeight) }
                }
            }
        }
    }

    private static let rowHeight: CGFloat = 40

    /// Wide enough for a 30-character name over two lines.
    private static let nameWidth: CGFloat = 112
    static let nameLimit = 30

    /// A row's name, cut to 30 characters.
    static func rowName(_ name: String) -> String {
        name.count > nameLimit ? String(name.prefix(nameLimit - 1)).trimmingCharacters(in: .whitespaces) + "…" : name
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
        .chartYAxisLabel(compact ? "" : graph.settings.metric.axisUnit(graph.unit))
        .chartXAxisLabel(compact ? "" : graph.settings.axis.metric?.axisUnit(graph.unit) ?? (graph.settings.axis.isWeight ? graph.unit.symbol : ""))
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
