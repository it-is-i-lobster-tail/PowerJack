import Charts
import SwiftUI

/// Draws a Custom Graph full size on its page, or small and bare on a gallery tile.
struct CustomGraphFigure: View {
    let graph: CustomGraph
    var compact = false
    /// Search shows a short ranking above its link to the full graph.
    var preview = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .caption) private var preferredHeight: CGFloat = 280
    @ScaledMetric(relativeTo: .caption) private var symbolSide: CGFloat = 6
    private var chartHeight: CGFloat { min(preferredHeight, 420) }
    private var markArea: CGFloat { pow(min(11, symbolSide), 2) }
    private var keySide: CGFloat { min(16, symbolSide + 4) }

    @State private var selectedID: String?

    private static let symbols: [BasicChartSymbolShape] = [.circle, .diamond, .square, .triangle, .plus, .cross]
    private static let axisInk = Color.primary.opacity(0.74)
    private func symbol(for group: String) -> BasicChartSymbolShape {
        Self.symbols[graph.groups.firstIndex(of: group) ?? 0]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            plot
            if !compact && graph.settings.axis == .eachSetReps && graph.peakObservations > 1 {
                Text("Larger dots show more sets logged at the same values.")
                    .font(.caption).foregroundStyle(Self.axisInk)
            }
            if !compact, let selectedID, let selected = graph.points.first(where: { $0.id == selectedID }) {
                GraphPointDetail(graph: graph, point: selected)
            }
            if !compact && !graph.groups.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { legendItems.fixedSize() }
                    VStack(alignment: .leading, spacing: 4) { legendItems }
                }
            }
        }
        .onChange(of: graph.settings) { selectedID = nil }
        .onChange(of: graph.dateDomain) { selectedID = nil }
    }

    @ViewBuilder private var plot: some View {
        if graph.isEmpty {
            if compact {
                Text("No sets in these dates.").font(.footnote).foregroundStyle(Self.axisInk)
            } else {
                ContentUnavailableView("No plotted values", systemImage: "chart.xyaxis.line",
                                       description: Text(graph.emptyReason))
                    .frame(height: chartHeight)
            }
        } else if graph.settings.style == .pie {
            StudyPiesView(pies: [graph.pie()], note: nil, compact: compact)
        } else if !compact && usesRows && graph.settings.style == .bar && graph.groups.isEmpty {
            ranking
        } else if usesRows {
            rows
        } else {
            columns
        }
    }

    private var usesRows: Bool {
        graph.settings.axis.isCategory || (graph.settings.axis == .weekday && typeSize.isAccessibilitySize)
    }

    /// Name and exact value live outside the bar, where both can wrap at any text size.
    private var ranking: some View {
        let shown = preview && graph.settings.axis.isCategory ? Array(graph.points.prefix(4)) : graph.points
        let maximum = graph.points.map(\.value).max() ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(shown) { point in
                VStack(alignment: .leading, spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(point.name ?? "").fixedSize()
                            Spacer(minLength: 8)
                            Text(graph.valueText(point.value)).monospacedDigit().fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(point.name ?? "")
                            Text(graph.valueText(point.value)).monospacedDigit()
                        }
                    }.font(.subheadline)
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.quaternary)
                            Capsule().fill(ChartPalette.color(at: 0, scheme: scheme))
                                .frame(width: maximum > 0 ? proxy.size.width * point.value / maximum : 0)
                        }
                    }.frame(height: 7).accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
            }
            if preview && graph.settings.axis.isCategory && shown.count < graph.categoryCount {
                let noun = graph.settings.axis == .lift ? "exercises" : "muscles"
                Text("Top \(shown.count) of \(graph.categoryCount) \(noun)").font(.caption).foregroundStyle(Self.axisInk)
            }
        }
    }

    /// Lifts and muscles run down the side as rows. Names wrap in their own column at the left,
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
                    .accessibilityLabel(pointLabel(point))
                    .accessibilityValue(graph.valueText(point.value))
            }
        }
        .chartYScale(domain: graph.names)
        .chartXScale(range: .plotDimension(startPadding: 10, endPadding: 14))
        .chartYAxis(.hidden)
        .chartXAxis(compact ? .hidden : .automatic)
        .modifier(SeriesColors(graph: graph))
        return Group {
            if compact {
                chart
            } else {
                // A row's label can wrap to its natural height. Uniform slots keep labels aligned with marks.
                let scale = valueAxis(maximumTicks: 4)
                // The category column leaves room for the two endpoint labels at accessibility sizes.
                let ticks = typeSize.isAccessibilitySize && scale.ticks.count > 2
                    ? [scale.ticks[0], scale.ticks[scale.ticks.count - 1]] : scale.ticks
                let font = UIFont.preferredFont(forTextStyle: .caption1)
                let width: CGFloat = typeSize.isAccessibilitySize ? 145 : 114
                let tallest = graph.names.map { name in
                    (name as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                        options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font], context: nil).height
                }.max() ?? 0
                let height = max(40, ceil(tallest) + 12)
                VStack(alignment: .leading, spacing: 6) {
                    Text(graph.alongAxisTitle).font(.caption).foregroundStyle(Self.axisInk)
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(graph.names, id: \.self) { name in
                                Text(name).font(.caption)
                                    .frame(width: width, height: height, alignment: .leading)
                            }
                        }
                        chart
                            .chartXScale(domain: scale.domain)
                            .chartXAxis {
                                AxisMarks(values: ticks) { value in
                                    AxisGridLine()
                                    if let n = value.as(Double.self) {
                                        AxisValueLabel(anchor: n == scale.ticks.first ? .topLeading :
                                                        n == scale.ticks.last ? .topTrailing : .top,
                                                       collisionResolution: .disabled) {
                                            Text(n.formatted(.number.notation(.compactName))).foregroundStyle(Self.axisInk)
                                        }
                                    }
                                }
                            }
                            .chartPlotStyle { $0.frame(height: CGFloat(graph.names.count) * height) }
                    }
                    Text(graph.valueAxisTitle).font(.caption).foregroundStyle(Self.axisInk)
                }
            }
        }
    }

    @ChartContentBuilder private func rowMark(_ point: CustomGraph.Point) -> some ChartContent {
        let settings = graph.settings
        let x = PlottableValue.value(settings.metric.label, graph.shown(point.value))
        let y = PlottableValue.value(settings.axis.label, point.name ?? "")
        switch settings.style {
        case .line:
            LineMark(x: x, y: y, series: .value("Series", point.group)).symbol(symbol(for: point.group)).symbolSize(markArea)
        case .scatter:
            PointMark(x: x, y: y).symbol(symbol(for: point.group)).symbolSize(markArea * 1.2)
        default:
            BarMark(x: x, y: y)
                .position(by: .value("Series", settings.metric.adds ? "" : point.group))
                .cornerRadius(3)
        }
    }

    /// Dates, weekdays and numbers run along the bottom.
    private var columns: some View {
        let scale = valueAxis()
        let along = numericAxis
        let ticks = dateTicks
        let chart = Chart(graph.points) { point in
            mark(point).foregroundStyle(by: .value("Series", point.group))
                .accessibilityLabel(pointLabel(point))
                .accessibilityValue(pointValue(point))
        }
        .modifier(XScale(axis: graph.settings.axis, names: graph.names, numeric: along, dates: datePlotDomain))
        .modifier(SeriesColors(graph: graph))
        return Group {
            if compact {
                chart.chartXAxis(.hidden).chartYAxis(.hidden)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(graph.valueAxisTitle).font(.caption.weight(.medium)).foregroundStyle(Self.axisInk)
                    chart
                        .chartYScale(domain: scale.domain)
                        .chartXScale(range: .plotDimension(startPadding: 18, endPadding: 18))
                        .chartYAxis {
                            AxisMarks(position: .leading, values: scale.ticks) { value in
                                AxisGridLine()
                                if let n = value.as(Double.self) {
                                    AxisValueLabel { Text(n.formatted(.number.notation(.compactName))).foregroundStyle(Self.axisInk) }
                                }
                            }
                        }
                        .chartXAxis {
                            if graph.settings.axis == .date {
                                AxisMarks(values: ticks) { value in
                                    AxisTick()
                                    if let date = value.as(Date.self) {
                                        AxisValueLabel(anchor: ticks.count == 1 ? .top : date == ticks.first ? .topLeading : date == ticks.last ? .topTrailing : .top,
                                                       collisionResolution: .disabled) {
                                            VStack(spacing: 0) {
                                                Text(date, format: graph.bucket == .month ? .dateTime.month(.abbreviated) : .dateTime.month(.abbreviated).day())
                                                Text(date, format: .dateTime.year())
                                            }.foregroundStyle(Self.axisInk)
                                        }
                                    }
                                }
                            } else if graph.settings.axis == .weekday {
                                AxisMarks(values: graph.names) { value in
                                    if let name = value.as(String.self) { AxisValueLabel { Text(name).foregroundStyle(Self.axisInk) } }
                                }
                            } else if let along {
                                AxisMarks(values: along.ticks) { value in
                                    AxisTick()
                                    if let n = value.as(Double.self) {
                                        AxisValueLabel(anchor: n == along.ticks.first ? .topLeading :
                                                        n == along.ticks.last ? .topTrailing : .top,
                                                       collisionResolution: .disabled) {
                                            Text(n.formatted(.number.notation(.compactName))).foregroundStyle(Self.axisInk)
                                        }
                                    }
                                }
                            }
                        }
                        .chartOverlay { proxy in
                            if graph.settings.axis == .date || graph.settings.style == .scatter {
                                pointOverlay(proxy)
                            }
                        }
                        .frame(height: preview ? chartHeight * 0.68 : chartHeight)
                    Text(graph.alongAxisTitle).font(.caption).foregroundStyle(Self.axisInk)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var numericAxis: StudyAxisPlan.ValueAxis? {
        let axis = graph.settings.axis
        guard axis.isNumber else { return nil }
        let values = graph.points.compactMap(\.number).map(graph.shownAlong)
        let counts = axis == .reps || axis == .eachSetReps || axis == .workoutSets || axis == .workoutReps || axis == .workoutMaximumReps
        return StudyAxisPlan.valueAxis(values: values, kind: counts ? .count : .measure(unit: graph.unit.symbol),
                                       includesZero: false, maximumTicks: typeSize.isAccessibilitySize ? 3 : 4)
    }

    private func valueAxis(maximumTicks: Int = 5) -> StudyAxisPlan.ValueAxis {
        let settings = graph.settings
        let values: [Double]
        if settings.style == .bar && settings.metric.adds && !graph.groups.isEmpty {
            let stacks = Dictionary(grouping: graph.points) { point in
                point.date.map { String($0.timeIntervalSinceReferenceDate) } ?? point.number.map { String($0) } ?? point.name ?? ""
            }
            values = stacks.values.map { graph.shown($0.reduce(0) { $0 + $1.value }) }
        } else {
            values = graph.points.map { graph.shown($0.value) }
        }
        let count = [.sets, .reps, .workouts, .maximumReps].contains(settings.metric)
        return StudyAxisPlan.valueAxis(values: values, kind: count ? .count : .measure(unit: graph.unit.symbol),
                                       includesZero: settings.style == .bar, maximumTicks: maximumTicks)
    }

    private var datePlotDomain: ClosedRange<Date>? {
        guard graph.settings.axis == .date, let domain = graph.dateDomain else { return nil }
        guard graph.settings.style != .bar,
              let last = graph.calendar.dateInterval(of: graph.bucket, for: domain.upperBound.addingTimeInterval(-1))?.start
        else { return domain }
        if domain.lowerBound < last { return domain.lowerBound...last }
        let padding = domain.upperBound.timeIntervalSince(domain.lowerBound) / 2
        return last.addingTimeInterval(-padding)...last.addingTimeInterval(padding)
    }

    /// Axis labels name real bucket starts, including empty months at the ends of a requested range.
    private var dateTicks: [Date] {
        guard graph.settings.axis == .date, let domain = graph.dateDomain else { return [] }
        let first = domain.lowerBound
        let last = graph.calendar.dateInterval(of: graph.bucket, for: domain.upperBound.addingTimeInterval(-1))?.start ?? first
        guard first < last else { return [first] }
        let middle = first.addingTimeInterval(last.timeIntervalSince(first) / 2)
        if !typeSize.isAccessibilitySize, let tick = graph.calendar.dateInterval(of: graph.bucket, for: middle)?.start,
           tick.timeIntervalSince(first) > last.timeIntervalSince(first) / 4,
           last.timeIntervalSince(tick) > last.timeIntervalSince(first) / 4 { return [first, tick, last] }
        return [first, last]
    }

    private func pointLabel(_ point: CustomGraph.Point) -> String {
        [point.group, graph.alongAxisTitle, graph.place(point)].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func pointValue(_ point: CustomGraph.Point) -> String {
        [graph.valueText(point.value), graph.observationText(point)].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Taps inspect the underlying observations. Vertical drags still scroll the results page.
    private func pointOverlay(_ proxy: ChartProxy) -> some View {
        GeometryReader { geometry in
            if let anchor = proxy.plotFrame {
                let frame = geometry[anchor]
                if let selectedID, let point = graph.points.first(where: { $0.id == selectedID }),
                   let position = position(of: point, proxy: proxy) {
                    if point.date != nil {
                        Rectangle().fill(Self.axisInk).frame(width: 1, height: frame.height)
                            .position(x: frame.minX + position.x, y: frame.midY)
                    } else {
                        Circle().strokeBorder(Self.axisInk, lineWidth: 2).frame(width: 18, height: 18)
                            .position(x: frame.minX + position.x, y: frame.minY + position.y)
                    }
                }
                Rectangle().fill(.clear).contentShape(.rect)
                    .highPriorityGesture(SpatialTapGesture().onEnded { event in
                        guard frame.contains(event.location) else { return }
                        let tap = CGPoint(x: event.location.x - frame.minX, y: event.location.y - frame.minY)
                        let point = nearest(to: tap, proxy: proxy)
                        selectedID = point?.id == selectedID ? nil : point?.id
                    })
            }
        }
    }

    private func position(of point: CustomGraph.Point, proxy: ChartProxy) -> CGPoint? {
        let x: CGFloat?
        if let date = point.date {
            if graph.settings.style == .bar, let range = graph.calendar.dateInterval(of: graph.bucket, for: date) {
                x = proxy.position(forX: range.start.addingTimeInterval(range.duration / 2))
            } else {
                x = proxy.position(forX: date)
            }
        } else if let number = point.number {
            x = proxy.position(forX: graph.shownAlong(number))
        } else {
            x = point.name.flatMap { proxy.position(forX: $0) }
        }
        guard let x, let y = proxy.position(forY: graph.shown(point.value)) else { return nil }
        return CGPoint(x: x, y: y)
    }

    private func nearest(to tap: CGPoint, proxy: ChartProxy) -> CustomGraph.Point? {
        if graph.settings.axis == .date, graph.settings.style == .bar,
           let date = proxy.value(atX: tap.x, as: Date.self),
           let bucket = graph.calendar.dateInterval(of: graph.bucket, for: date) {
            return graph.points.first { $0.date == bucket.start }
        }
        var closest: CustomGraph.Point?
        var distance: CGFloat = 24
        for point in graph.points {
            guard let location = position(of: point, proxy: proxy) else { continue }
            let dx = abs(location.x - tap.x)
            let gap = point.date == nil ? hypot(dx, location.y - tap.y) : dx
            if gap < distance { closest = point; distance = gap }
        }
        return closest
    }

    /// Bars of a best stand side by side. Bars of a total stack.
    @ChartContentBuilder private func mark(_ point: CustomGraph.Point) -> some ChartContent {
        let settings = graph.settings
        let y = PlottableValue.value(settings.metric.label, graph.shown(point.value))
        let position = settings.metric.adds ? "" : point.group
        let dot: CGFloat = compact ? 12 : markArea
        switch (settings.axis, settings.style) {
        case (.date, .bar):
            BarMark(x: .value("Date", point.date ?? .now, unit: graph.bucket), y: y)
                .position(by: .value("Series", position)).cornerRadius(2)
        case (.date, .line):
            LineMark(x: .value("Date", point.date ?? .now), y: y,
                     series: .value("Trace", "\(point.group)|\(point.segment)"))
                .interpolationMethod(.linear).symbol(symbol(for: point.group)).symbolSize(compact ? 6 : markArea)
        case (.date, _):
            PointMark(x: .value("Date", point.date ?? .now), y: y).symbol(symbol(for: point.group)).symbolSize(dot)
        case (.eachSetReps, _):
            let share = Double(point.observations) / Double(max(1, graph.peakObservations))
            PointMark(x: .value("Reps per set", point.number ?? 0), y: y)
                .symbolSize(dot * (0.5 + 3 * share))
                .symbol(symbol(for: point.group)).opacity(0.85)
        case (.weekday, .bar):
            BarMark(x: .value("Weekday", point.name ?? ""), y: y)
                .position(by: .value("Series", position)).cornerRadius(3)
        case (.weekday, .line):
            LineMark(x: .value("Weekday", point.name ?? ""), y: y).symbol(symbol(for: point.group)).symbolSize(compact ? 0 : markArea)
        case (.weekday, _):
            PointMark(x: .value("Weekday", point.name ?? ""), y: y).symbol(symbol(for: point.group)).symbolSize(dot)
        case (_, .bar):
            BarMark(x: .value(settings.axis.label, graph.shownAlong(point.number ?? 0)), y: y, width: .fixed(barWidth))
                .position(by: .value("Series", position)).cornerRadius(2)
        case (_, .line):
            LineMark(x: .value(settings.axis.label, graph.shownAlong(point.number ?? 0)), y: y)
                .symbol(symbol(for: point.group)).symbolSize(compact ? 0 : markArea)
        default:
            PointMark(x: .value(settings.axis.label, graph.shownAlong(point.number ?? 0)), y: y).symbol(symbol(for: point.group)).symbolSize(dot)
        }
    }

    @ViewBuilder private var legendItems: some View {
        ForEach(Array(graph.groups.enumerated()), id: \.element) { index, name in
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if graph.settings.style == .scatter || graph.settings.style == .line {
                    symbol(for: name).fill(ChartPalette.color(at: index, scheme: scheme)).frame(width: keySide, height: keySide)
                } else {
                    RoundedRectangle(cornerRadius: 2).fill(ChartPalette.color(at: index, scheme: scheme)).frame(width: keySide, height: keySide)
                }
                Text(name).font(.caption).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Thin bars when many numbers run along the bottom, so neighbors never overlap.
    private var barWidth: CGFloat {
        let count = Set(graph.points.compactMap(\.number)).count
        let width: CGFloat = count > 30 ? 4 : count > 15 ? 8 : 14
        return compact ? width / 2 : width
    }
}

/// Stable colors for the chart and its separate, wrapping legend.
private struct SeriesColors: ViewModifier {
    let graph: CustomGraph
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let domain = graph.groups.isEmpty ? [""] : graph.groups
        content
            .chartForegroundStyleScale(domain: domain, range: domain.indices.map { ChartPalette.color(at: $0, scheme: scheme) })
            .chartLegend(.hidden)
    }
}

/// Weekdays run from the week's first day, not A to Z, with each day's grid line through its marks. Numbers start near the smallest, not at zero.
private struct XScale: ViewModifier {
    let axis: GraphAxis
    let names: [String]
    let numeric: StudyAxisPlan.ValueAxis?
    let dates: ClosedRange<Date>?

    func body(content: Content) -> some View {
        if axis == .weekday {
            content.chartXScale(domain: names)
                .chartXAxis {
                    AxisMarks { _ in
                        AxisGridLine(centered: true)
                        AxisValueLabel(centered: true)
                    }
                }
        } else if let dates, axis == .date {
            content.chartXScale(domain: dates)
        } else if let numeric {
            content.chartXScale(domain: numeric.domain)
        } else {
            content
        }
    }
}
