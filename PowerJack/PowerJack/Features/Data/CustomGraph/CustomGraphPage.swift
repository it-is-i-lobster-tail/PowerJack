import Charts
import SwiftUI

/// A one-screen sandbox: pick what goes up the side and along the bottom, the dates, the colors and the
/// chart type, and the graph redraws as each pick changes. Every pick is remembered for next time.
struct CustomGraphPage: View {
    let history: StudyHistory

    @AppStorage("data.customGraph.metric") private var metric = GraphMetric.sets
    @AppStorage("data.customGraph.axis") private var axis = GraphAxis.date
    @AppStorage("data.customGraph.grouping") private var grouping = GraphGrouping.none
    @AppStorage("data.customGraph.style") private var style = GraphStyle.bar
    @AppStorage("data.customGraph.filter") private var savedFilter = GraphFilter.all.saved
    @AppStorage("data.customGraph.span") private var span = GraphSpan.threeMonths
    @AppStorage("data.customGraph.from") private var savedFrom = 0.0
    @AppStorage("data.customGraph.to") private var savedTo = 0.0

    /// Flattened once, so a new pick only regroups sets already in memory.
    @State private var sets: [GraphSet] = []
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .caption) private var chartHeight: CGFloat = 280

    private var settings: GraphSettings {
        GraphSettings(metric: metric, axis: axis, grouping: grouping, style: style, filter: GraphFilter(saved: savedFilter))
    }

    var body: some View {
        let graph = CustomGraph(sets: sets, settings: settings, interval: interval, unit: history.unit,
                                calendar: history.calendar)
        ChartPage(range: nil) {
            Text(graph.title).font(.title2.bold()).contentTransition(.opacity)
            Text(scope).font(.subheadline).foregroundStyle(.secondary)
        } content: {
            spanPicker
            if span == .dates { fixedDates }
            figure(graph)
                .animation(.snappy(duration: 0.3), value: graph)
            if let note = graph.note {
                Text(note).font(.footnote).foregroundStyle(.secondary)
            }
            controls(graph.settings)
        } actions: {
            EmptyView()
        }
        .navigationTitle("Custom Graph").navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: settings)
        .task(id: history.revision) { sets = GraphSet.sets(from: history.sessions) }
        .accessibilityIdentifier("data.customGraph")
    }

    // MARK: Dates

    private var spanPicker: some View {
        Picker("Range", selection: $span) {
            ForEach(GraphSpan.allCases) { Text($0.shortLabel).tag($0).accessibilityLabel($0.label) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("data.customGraph.span")
    }

    private var fixedDates: some View {
        HStack {
            DatePicker("From", selection: date($savedFrom, fallback: defaultFrom), in: ...to, displayedComponents: .date)
            Spacer(minLength: 16)
            DatePicker("To", selection: date($savedTo, fallback: history.today), in: from...history.today,
                       displayedComponents: .date)
        }
        .font(.subheadline)
        .labelsHidden()
        .overlay(alignment: .center) { Text("–").foregroundStyle(.secondary) }
    }

    private var defaultFrom: Date {
        history.calendar.date(byAdding: .month, value: -3, to: history.today) ?? history.today
    }
    private var from: Date { savedFrom == 0 ? defaultFrom : Date(timeIntervalSinceReferenceDate: savedFrom) }
    private var to: Date { savedTo == 0 ? history.today : Date(timeIntervalSinceReferenceDate: savedTo) }

    private func date(_ stored: Binding<Double>, fallback: Date) -> Binding<Date> {
        Binding(get: { stored.wrappedValue == 0 ? fallback : Date(timeIntervalSinceReferenceDate: stored.wrappedValue) },
                set: { stored.wrappedValue = $0.timeIntervalSinceReferenceDate })
    }

    /// Whole days, through the end of the last one. Nil for all history.
    private var interval: DateInterval? {
        if let range = span.range {
            return range.interval(today: history.today, calendar: history.calendar)
        }
        let calendar = history.calendar
        let start = calendar.startOfDay(for: min(from, to))
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: max(from, to))) ?? to
        return DateInterval(start: start, end: end)
    }

    /// "Last 3 months · All lifts".
    private var scope: String {
        let dates = span.range?.label
            ?? "\(from.formatted(date: .abbreviated, time: .omitted)) – \(to.formatted(date: .abbreviated, time: .omitted))"
        return "\(dates) · \(filterName(GraphFilter(saved: savedFilter)))"
    }

    // MARK: Graph

    @ViewBuilder private func figure(_ graph: CustomGraph) -> some View {
        if graph.isEmpty {
            ContentUnavailableView("No Sets", systemImage: "chart.xyaxis.line",
                                   description: Text("Nothing logged matches. Try a longer range or other lifts."))
                .frame(height: chartHeight)
        } else if graph.settings.style == .pie {
            StudyPiesView(pies: [graph.pie(unit: history.unit)], note: nil, compact: false)
        } else if graph.settings.axis.isCategory {
            Chart(graph.points) { point in
                BarMark(x: .value(graph.settings.metric.label, graph.shown(point.value, unit: history.unit)),
                        y: .value(graph.settings.axis.label, point.name ?? ""))
                    .foregroundStyle(by: .value("Series", point.group))
                    .position(by: .value("Series", graph.settings.metric.adds ? "" : point.group))
                    .cornerRadius(3)
                    .annotation(position: .top, alignment: .leading, spacing: 3) {
                        if point.group == graph.groups.first ?? "" {
                            Text(point.name ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
            }
            .chartYScale(domain: graph.names)
            // Each row's name sits above its bar, so long lift names never squeeze the bars.
            .chartYAxis(.hidden)
            .chartXAxisLabel(unitLabel(graph))
            .chartForegroundStyleScale(domain: seriesDomain(graph), range: seriesColors(graph))
            .chartLegend(graph.groups.isEmpty ? .hidden : .visible)
            .frame(height: max(160, CGFloat(graph.names.count) * 40 + 30))
        } else {
            Chart(graph.points) { point in
                mark(point, graph)
                    .foregroundStyle(by: .value("Series", point.group))
            }
            .modifier(XScale(axis: graph.settings.axis, names: graph.names))
            .chartYAxisLabel(unitLabel(graph))
            .chartXAxisLabel(graph.settings.axis == .weight ? history.unit.symbol : "")
            .chartForegroundStyleScale(domain: seriesDomain(graph), range: seriesColors(graph))
            .chartLegend(graph.groups.isEmpty ? .hidden : .visible)
            .frame(height: chartHeight)
        }
    }

    /// Bars of a best stand side by side. Bars of a total stack.
    @ChartContentBuilder private func mark(_ point: CustomGraph.Point, _ graph: CustomGraph) -> some ChartContent {
        let settings = graph.settings
        let y = PlottableValue.value(settings.metric.label, graph.shown(point.value, unit: history.unit))
        let position = settings.metric.adds ? "" : point.group
        switch (settings.axis, settings.style) {
        case (.date, .bar):
            BarMark(x: .value("Date", point.date ?? .now, unit: graph.bucket), y: y)
                .position(by: .value("Series", position)).cornerRadius(2)
        case (.date, .line):
            LineMark(x: .value("Date", point.date ?? .now, unit: graph.bucket), y: y)
                .interpolationMethod(.monotone).symbol(.circle).symbolSize(20)
        case (.date, _):
            PointMark(x: .value("Date", point.date ?? .now, unit: graph.bucket), y: y).symbolSize(40)
        case (.weekday, .bar):
            BarMark(x: .value("Weekday", point.name ?? ""), y: y)
                .position(by: .value("Series", position)).cornerRadius(3)
        case (.weekday, _):
            LineMark(x: .value("Weekday", point.name ?? ""), y: y).symbol(.circle).symbolSize(30)
        case (_, .bar):
            BarMark(x: .value(settings.axis.label, point.number ?? 0), y: y, width: .fixed(barWidth(graph)))
                .position(by: .value("Series", position)).cornerRadius(2)
        case (_, .line):
            LineMark(x: .value(settings.axis.label, point.number ?? 0), y: y).symbol(.circle).symbolSize(20)
        default:
            PointMark(x: .value(settings.axis.label, point.number ?? 0), y: y).symbolSize(40)
        }
    }

    /// Thin bars when many numbers run along the bottom, so neighbors never overlap.
    private func barWidth(_ graph: CustomGraph) -> CGFloat {
        let count = Set(graph.points.compactMap(\.number)).count
        return count > 30 ? 4 : count > 15 ? 8 : 14
    }

    private func unitLabel(_ graph: CustomGraph) -> String {
        graph.settings.metric.isWeight ? history.unit.symbol : ""
    }

    private func seriesDomain(_ graph: CustomGraph) -> [String] { graph.groups.isEmpty ? [""] : graph.groups }

    private func seriesColors(_ graph: CustomGraph) -> [Color] {
        seriesDomain(graph).indices.map { ChartPalette.color(at: $0, scheme: scheme) }
    }

    // MARK: Controls

    private func controls(_ drawn: GraphSettings) -> some View {
        VStack(spacing: 0) {
            Picker("Chart type", selection: $style) {
                ForEach(GraphStyle.choices(for: axis, metric: metric)) { style in
                    Label(style.label, systemImage: style.symbol).labelStyle(.iconOnly).tag(style)
                        .accessibilityLabel(style.label)
                }
            }
            .pickerStyle(.segmented)
            .padding(12)
            .accessibilityIdentifier("data.customGraph.style")
            Divider().padding(.leading, 16)
            row("Y axis", id: "metric") {
                Picker("Y axis", selection: $metric) {
                    ForEach(GraphMetric.allCases) { Text($0.label).tag($0) }
                }
            }
            Divider().padding(.leading, 16)
            row("X axis", id: "axis") {
                Picker("X axis", selection: $axis) {
                    ForEach(GraphAxis.allCases) { Text($0.label).tag($0) }
                }
            }
            Divider().padding(.leading, 16)
            row("Color by", id: "grouping") {
                Picker("Color by", selection: $grouping) {
                    ForEach(GraphGrouping.choices(for: axis)) { Text($0.label).tag($0) }
                }
                .disabled(drawn.style == .pie)
            }
            Divider().padding(.leading, 16)
            row("Lifts", id: "filter") { filterPicker }
        }
        .powerJackGroupedCard()
        .onChange(of: axis) {
            // Keep the picks valid, so each control shows what the graph draws.
            if !GraphGrouping.choices(for: axis).contains(grouping) { grouping = .none }
            settle()
        }
        .onChange(of: metric) { settle() }
    }

    private func settle() {
        let styles = GraphStyle.choices(for: axis, metric: metric)
        if !styles.contains(style) { style = styles[0] }
    }

    private func row(_ title: String, id: String, @ViewBuilder picker: () -> some View) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            picker().pickerStyle(.menu).labelsHidden()
        }
        .padding(.leading, 16).padding(.trailing, 4)
        .frame(minHeight: 48)
        .accessibilityIdentifier("data.customGraph.\(id)")
    }

    // MARK: Lifts

    private var filterPicker: some View {
        Picker("Lifts", selection: Binding(get: { GraphFilter(saved: savedFilter) }, set: { savedFilter = $0.saved })) {
            Text("All lifts").tag(GraphFilter.all)
            Section("Muscles") {
                ForEach(muscles) { Text($0.rawValue.capitalized).tag(GraphFilter.muscle($0)) }
            }
            Section("Lifts") {
                ForEach(lifts, id: \.key) { Text($0.name).tag(GraphFilter.lift($0.key)) }
            }
        }
    }

    private var muscles: [Muscle] {
        let trained = Set(sets.compactMap(\.muscle))
        return Muscle.displayOrder.filter(trained.contains)
    }

    /// Every lift with a logged set, A to Z.
    private var lifts: [(key: String, name: String)] {
        var names: [String: String] = [:]
        for set in sets { names[set.key] = set.lift }
        return names.map { (key: $0.key, name: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func filterName(_ filter: GraphFilter) -> String {
        switch filter {
        case .all: "All lifts"
        case .muscle(let muscle): muscle.rawValue.capitalized
        case .lift(let key): lifts.first { $0.key == key }?.name ?? "One lift"
        }
    }
}

/// Weekdays run from the week's first day, not A to Z. Numbers start near the lightest set, not at zero.
private struct XScale: ViewModifier {
    let axis: GraphAxis
    let names: [String]

    func body(content: Content) -> some View {
        switch axis {
        case .weekday: content.chartXScale(domain: names)
        case .reps, .weight: content.chartXScale(domain: .automatic(includesZero: false))
        default: content
        }
    }
}
