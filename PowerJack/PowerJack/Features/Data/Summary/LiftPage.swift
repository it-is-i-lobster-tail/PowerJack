import Charts
import SwiftUI

/// One lift: its estimated max over time, its work and its best sets.
struct LiftPage: View {
    let lift: LiftSummary
    let unit: WeightUnit
    var workoutRecords: [LiftRecord]?
    @AppStorage(ChartRange.pageStorageKey) private var range = ChartRange.pageDefault
    /// How fast the estimated max is changing, fitted off the main thread when the page opens.
    @State private var strengthTrend: StrengthTrend?

    var body: some View {
        ChartPage(range: $range) {
            let records = workoutRecords ?? lift.newRecords
            if !records.isEmpty { newRecords(records) }
            if lift.estimates {
                let times = Dictionary(lift.workWeeks(range).map { ($0.start, $0.work.times) }, uniquingKeysWith: max)
                EstimatedMaxCard(points: lift.trend(range), times: times, change: lift.change(range),
                                 trend: strengthTrend, range: range, unit: unit,
                                 weeks: TrainingWeeks(calendar: lift.calendar))
            }
            WorkCard(lift: lift, range: range)
            let loaded = lift.loadedSets(range)
            if !loaded.isEmpty { RepsWeightCard(sets: loaded, unit: unit) }
            if lift.estimates && !lift.bestSets.isEmpty { bestSets }
        }
        .task(id: lift.key) {
            guard let inputs = lift.trendInputs() else { return }
            strengthTrend = await Task.detached(priority: .userInitiated) {
                StrengthTrend(inputs.observations, timesPerWeek: inputs.timesPerWeek, now: inputs.now, nowWeek: inputs.nowWeek)
            }.value
        }
        .navigationTitle(lift.name)
        .navigationSubtitle(lift.lastTrained.map {
            "Last trained \(DataFormat.relativeDay($0, today: lift.today, calendar: lift.calendar))"
        } ?? "")
        .accessibilityIdentifier("data.lift")
    }

    /// Records from the last 30 days, pinned above the charts whatever the range, so a new one is the first thing seen.
    private func newRecords(_ records: [LiftRecord]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(records.count == 1 ? "New record" : "New records", systemImage: "trophy.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)
            ForEach(records) { record in
                HStack(alignment: .firstTextBaseline) {
                    Text(record.setLabel(unit: unit))
                        .font(.title3.weight(.semibold)).monospacedDigit()
                    Spacer()
                    Text(DataFormat.relativeDay(record.date, today: lift.today, calendar: lift.calendar).capitalizedFirst)
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .powerJackGroupedCard()
        .accessibilityIdentifier("data.lift.records")
    }

    private var bestSets: some View {
        DataCard(caption: "Best sets", chevron: false) {
            VStack(spacing: 0) {
                ForEach(Array(lift.bestSets.enumerated()), id: \.element.id) { index, set in
                    if index > 0 { Divider() }
                    HStack {
                        Text("\(set.reps) \(set.reps == 1 ? "rep" : "reps")").foregroundStyle(.secondary)
                        Spacer()
                        Text("\(DataFormat.load(set.load, unit)) \(unit.symbol)").font(.body.weight(.semibold)).monospacedDigit()
                        // Room for the longest date, so the weights line up whatever date sits beside them.
                        ZStack(alignment: .trailing) {
                            Text("Sep 30, 2026").font(.caption).hidden()
                            if set.isNew {
                                Text("New").font(.caption.weight(.semibold)).foregroundStyle(.green)
                            } else {
                                Text(DataFormat.shortDate(set.date, today: lift.today, calendar: lift.calendar))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(minHeight: 40)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Sets, reps, reps a set and time in the range, each against the span before.
/// Tapping a number shows it week by week in the bars below.
private struct WorkCard: View {
    let lift: LiftSummary
    let range: ChartRange
    @State private var measure = LiftSummary.Measure.sets
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 140

    var body: some View {
        let now = lift.work(range)
        let before = lift.workBefore(range)
        let untimed = lift.missingTime(range) && measure == .time
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: typeSize.isAccessibilitySize ? 2 : 4)
        DataCard(caption: "Work", chevron: false) {
            VStack(alignment: .leading, spacing: 14) {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach([LiftSummary.Measure.sets, .reps, .repsPerSet, .time], id: \.self) {
                        tile($0, now: now, before: before)
                    }
                }
                .sensoryFeedback(.selection, trigger: measure)
                chart(lift.workWeeks(range)).frame(height: height)
                VStack(alignment: .leading, spacing: 2) {
                    Text(measure.weekly)
                    if untimed { Text("Time leaves out sets with no time, like imports") }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func tile(_ tile: LiftSummary.Measure, now: LiftSummary.Work, before: LiftSummary.Work?) -> some View {
        let on = tile == measure
        let ink = ChartPalette.primary(scheme)
        return Button {
            withAnimation(.snappy(duration: 0.3)) { measure = tile }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(tile.title).font(.caption).foregroundStyle(on ? .primary : .secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(tile.text(now.value(tile)))
                    .font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                if let before { change(now.value(tile) - before.value(tile), tile).font(.caption2.weight(.medium)) }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(on ? AnyShapeStyle(ink.opacity(0.14)) : AnyShapeStyle(.clear),
                        in: .rect(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(ink, lineWidth: 1).opacity(on ? 1 : 0) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint("Shows it week by week")
    }

    /// "▲ 4" in green, "▼ 0.5" in gray, or "— flat".
    private func change(_ delta: Double, _ measure: LiftSummary.Measure) -> Text {
        let shown = measure.text(abs(delta))
        if shown == measure.text(0) { return Text("— flat").foregroundStyle(.secondary) }
        return delta > 0 ? Text("▲ \(shown)").foregroundStyle(.green) : Text("▼ \(shown)").foregroundStyle(.secondary)
    }

    private func chart(_ weeks: [LiftSummary.WorkWeek]) -> some View {
        Chart(weeks) { week in
            BarMark(x: .value("Week", week.start, unit: .weekOfYear), y: .value(measure.title, week.work.value(measure)))
                .foregroundStyle(ChartPalette.primary(scheme))
                .cornerRadius(3)
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) {
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) {
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .animation(.snappy(duration: 0.3), value: measure)
        .accessibilityLabel("\(measure.title) by week")
    }
}

private extension LiftSummary.Measure {
    /// Whole counts, reps per set to one decimal, time as "1h 5m".
    func text(_ value: Double) -> String {
        switch self {
        case .sets, .reps: value.formatted(.number.precision(.fractionLength(0)))
        case .repsPerSet: value.formatted(.number.precision(.fractionLength(1)))
        case .time: WorkoutTime.text(minutes: value)
        }
    }
}

/// The shared axes for the page's weekly charts.
private struct WeeklyAxes: ViewModifier {
    var yCount = 3

    func body(content: Content) -> some View {
        content
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) {
                    AxisGridLine()
                    AxisValueLabel()
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: yCount)) {
                    AxisGridLine()
                    AxisValueLabel()
                }
            }
    }
}

/// Each working set's weight against its reps, with a straight trend line through them.
private struct RepsWeightCard: View {
    let sets: [LiftSummary.LoadedSet]
    let unit: WeightUnit
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 200

    var body: some View {
        let ink = ChartPalette.primary(scheme)
        let points = sets.map { (x: Double($0.reps), y: unit.value(fromTenthsPounds: $0.load)) }
        let xs = points.map(\.x)
        let trend = LeastSquares.fit(points)
        DataCard(caption: "Reps per set vs weight", chevron: false) {
            VStack(alignment: .leading, spacing: 12) {
                Chart {
                    ForEach(sets) { set in
                        PointMark(x: .value("Reps", set.reps), y: .value("Weight", unit.value(fromTenthsPounds: set.load)))
                            .foregroundStyle(ink.opacity(0.45))
                            .symbolSize(40)
                    }
                    if let trend, let first = xs.min(), let last = xs.max() {
                        ForEach([first, last], id: \.self) { x in
                            LineMark(x: .value("Reps", x), y: .value("Trend", trend.intercept + trend.slope * x),
                                     series: .value("Line", "Trend"))
                                .foregroundStyle(ChartPalette.color(at: 1, scheme: scheme))
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        }
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .modifier(WeeklyAxes(yCount: 4))
                .chartXAxisLabel("Reps per set", alignment: .center)
                .chartYAxisLabel("Weight (\(unit.symbol))", position: .trailing)
                .frame(height: height)
                .accessibilityLabel("Weight against reps per set")
                Text(trend.map { Self.summary($0.slope, unit: unit) } ?? "Each dot is a set")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// "Each dot is a set · trend: 6 lb less per extra rep".
    private static func summary(_ slope: Double, unit: WeightUnit) -> String {
        let amount = abs(slope).formatted(.number.precision(.fractionLength(abs(slope) < 10 ? 1 : 0)))
        let direction = slope < 0 ? "less" : "more"
        return "Each dot is a set · trend: \(amount) \(unit.symbol) \(direction) per extra rep"
    }
}

/// Feedback follows the visible week, not every raw date reported while dragging.
enum EstimatedMaxSelection {
    static func playsFeedback(from oldWeek: Date?, to newWeek: Date?) -> Bool {
        newWeek != nil && newWeek != oldWeek
    }
}

private struct EstimatedMaxCard: View {
    @Environment(\.colorScheme) private var scheme
    let points: [MaxPoint]
    /// Times the exercise was trained each week, by week start. Colors the line.
    let times: [Date: Int]
    let change: MaxChange?
    /// How fast the estimated max is changing and how often training moves it, from all history.
    let trend: StrengthTrend?
    let range: ChartRange
    let unit: WeightUnit
    let weeks: TrainingWeeks
    @State private var selected: Date?
    @State private var showsTrendInfo = false
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 220

    /// The line's color for a week trained once, twice, or three times or more.
    private func color(times: Int) -> Color {
        ChartPalette.color(at: [8, 0, 1][min(max(times, 1), 3) - 1], scheme: scheme)
    }

    private var domain: ClosedRange<Date> {
        let first = times.keys.min() ?? points.first?.date ?? .now
        let last = times.keys.max() ?? points.last?.date ?? first
        return first...weeks.start(weeksBefore: -1, last)
    }

    private var runs: [[MaxPoint]] {
        var runs: [[MaxPoint]] = []
        for point in points {
            if let last = runs.last?.last,
               last.date == weeks.start(weeksBefore: 1, point.date) {
                runs[runs.count - 1].append(point)
            } else {
                runs.append([point])
            }
        }
        return runs
    }

    /// Align the stops to their dates on the plot so a gap does not shift the colors.
    private func lineGradient(in domain: ClosedRange<Date>) -> LinearGradient {
        let span = domain.upperBound.timeIntervalSince(domain.lowerBound)
        let stops = points.map { point in
            Gradient.Stop(color: color(times: times[point.date] ?? 1),
                          location: point.date.timeIntervalSince(domain.lowerBound) / span)
        }
        return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
    }

    private var legend: some View {
        HStack(spacing: 12) {
            Text("Times trained that week")
            ForEach(1...3, id: \.self) { count in
                HStack(spacing: 4) {
                    Capsule().fill(color(times: count)).frame(width: 14, height: 4)
                    Text(count == 3 ? "3+" : "\(count)")
                }
            }
        }
        .font(.caption).foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Line color shows how many times the exercise was trained that week: blue once, green twice, orange three or more")
    }

    /// What the model found about training more often, with an info button that explains it.
    private func trendText(_ trend: StrengthTrend) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if trend.effectIsClear {
                Text("Each extra time a week: \(TrendInfo.monthly(trend.effect)) a month (95% range \(TrendInfo.range(trend.effectRange)))")
                if trend.rateIsClear { Text("Changing now: \(TrendInfo.monthly(trend.rate)) a month") }
            } else {
                Text("Each extra time a week: no clear effect yet")
            }
            Button("How this is worked out", systemImage: "info.circle") { showsTrendInfo = true }
                .labelStyle(.iconOnly)
                .imageScale(.large)
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .font(.caption).foregroundStyle(.secondary)
        .sheet(isPresented: $showsTrendInfo) { TrendInfo(trend: trend) }
    }

    private var selectedWeek: Date? {
        guard let selected else { return nil }
        let week = weeks.start(of: selected)
        return times[week] == nil ? nil : week
    }

    private func readout(for week: Date) -> some View {
        let count = times[week] ?? 0
        let detail: String
        if let point = points.first(where: { $0.date == week }) {
            detail = "\(DataFormat.estimate(point.tenths, unit)) \(unit.symbol) · trained \(count == 1 ? "once" : "\(count) times")"
        } else if count == 0 {
            detail = "0 sessions logged for this exercise"
        } else {
            detail = "No estimated max · trained \(count == 1 ? "once" : "\(count) times")"
        }
        return VStack(alignment: .leading, spacing: 2) {
            Text("Week of \(week.formatted(.dateTime.month(.abbreviated).day().year()))")
                .font(.subheadline.weight(.medium))
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        DataCard(caption: "Estimated max", chevron: false) {
            VStack(alignment: .leading, spacing: 12) {
                header
                if points.isEmpty {
                    Text("No weighted sets in this range.").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    chart.frame(height: height)
                    legend
                    if runs.count > 1 {
                        Label("Gaps mark weeks without training.", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let selectedWeek { readout(for: selectedWeek) }
                    if let trend { trendText(trend) }
                }
            }
        }
        .onChange(of: range) { selected = nil }
    }

    @ViewBuilder private var header: some View {
        if let change {
            VStack(alignment: .leading, spacing: 2) {
                BigNumber(value: DataFormat.estimate(change.now, unit), unit: unit.symbol)
                DataFormat.change(change, span: range.changeSpan, unit: unit).font(.subheadline.weight(.medium))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Estimated max \(DataFormat.estimate(change.now, unit)) \(unit.name.lowercased()). "
                                + DataFormat.spokenChange(change, span: range.changeSpan, unit: unit))
        }
    }

    private var chart: some View {
        let values = points.map { unit.value(fromTenthsPounds: $0.tenths) }
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let pad = Swift.max((high - low) * 0.1, 5)
        let fill = Color.primary
        let domain = domain
        let gradient = lineGradient(in: domain)
        return Chart {
            ForEach(runs, id: \.first?.id) { run in
                if let first = run.first {
                    if run.count == 1, first.date != selectedWeek, first.id != points.last?.id {
                        PointMark(x: .value("Week", first.date), y: .value("Est. max", unit.value(fromTenthsPounds: first.tenths)))
                            .foregroundStyle(color(times: times[first.date] ?? 1)).symbolSize(70)
                    }
                    if run.count > 1 {
                        ForEach(run) { point in
                            let value = unit.value(fromTenthsPounds: point.tenths)
                            let series = PlottableValue.value("Run", first.date)
                            AreaMark(x: .value("Week", point.date), yStart: .value("Floor", low - pad),
                                     yEnd: .value("Est. max", value), series: series)
                                .foregroundStyle(.linearGradient(colors: [fill.opacity(0.10), fill.opacity(0)],
                                                                 startPoint: .top, endPoint: .bottom))
                                .interpolationMethod(.monotone)
                            LineMark(x: .value("Week", point.date), y: .value("Est. max", value), series: series)
                                .foregroundStyle(gradient)
                                .alignsMarkStylesWithPlotArea()
                                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                                .interpolationMethod(.monotone)
                        }
                    }
                }
            }
            if let last = points.last, last.date != selectedWeek {
                PointMark(x: .value("Week", last.date), y: .value("Est. max", unit.value(fromTenthsPounds: last.tenths)))
                    .foregroundStyle(color(times: times[last.date] ?? 1)).symbolSize(70)
            }
            if let selectedWeek {
                RuleMark(x: .value("Week", selectedWeek))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                if let point = points.first(where: { $0.date == selectedWeek }) {
                    PointMark(x: .value("Week", selectedWeek), y: .value("Est. max", unit.value(fromTenthsPounds: point.tenths)))
                        .foregroundStyle(color(times: times[selectedWeek] ?? 1)).symbolSize(90)
                }
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: (low - pad)...(high + pad))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 6)) {
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) {
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .chartXSelection(value: $selected)
        .chartGesture { proxy in
            SpatialTapGesture().onEnded { proxy.selectXValue(at: $0.location.x) }
                .simultaneously(with: DragGesture().onChanged { proxy.selectXValue(at: $0.location.x) })
        }
        .sensoryFeedback(.selection, trigger: selectedWeek) { oldWeek, newWeek in
            EstimatedMaxSelection.playsFeedback(from: oldWeek, to: newWeek)
        }
        .accessibilityLabel("Estimated max by week")
    }
}

/// One muscle: working sets each week against the usual week, and the lifts that did the work.
struct MusclePage: View {
    @Environment(\.colorScheme) private var scheme
    let muscle: Muscle
    let sessions: [StudySession]
    let today: Date
    let calendar: Calendar
    @AppStorage(ChartRange.pageStorageKey) private var range = ChartRange.pageDefault
    @State private var selected: Date?
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 200

    var body: some View {
        let summary = MuscleSummary(muscle: muscle, sessions: sessions, range: range, today: today, calendar: calendar)
        ChartPage(range: $range) {
            DataCard(caption: "Weekly working sets", chevron: false) {
                VStack(alignment: .leading, spacing: 12) {
                    header(summary)
                    chart(summary).frame(height: height)
                    if summary.usual != nil {
                        Text("Line = your usual week").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if !summary.lifts.isEmpty { lifts(summary) }
        }
        .navigationTitle(DataFormat.muscle(muscle))
        .navigationSubtitle("Includes lifts that assist it")
        .accessibilityIdentifier("data.muscle")
    }

    private func reading(_ summary: MuscleSummary) -> MuscleSummary.Week? {
        guard let selected else { return nil }
        let weeks = TrainingWeeks(calendar: calendar)
        return summary.weeks.first { $0.start == weeks.start(of: selected) }
    }

    @ViewBuilder private func header(_ summary: MuscleSummary) -> some View {
        if let week = reading(summary) {
            VStack(alignment: .leading, spacing: 2) {
                BigNumber(value: week.sets.studyNumber, unit: week.sets == 1 ? "set" : "sets")
                Text("Week of \(week.start.formatted(.dateTime.month(.abbreviated).day().year()))")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        } else if let week = summary.weeks.last {
            VStack(alignment: .leading, spacing: 2) {
                BigNumber(value: week.sets.studyNumber, unit: week.sets == 1 ? "set this week" : "sets this week")
                if let usual = summary.usual {
                    Text("Usual week \(usual.studyNumber)").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func chart(_ summary: MuscleSummary) -> some View {
        let shown = reading(summary)
        return Chart {
            ForEach(summary.weeks) { week in
                BarMark(x: .value("Week", week.start, unit: .weekOfYear), y: .value("Sets", week.sets))
                    .foregroundStyle(shown == nil || shown == week ? ChartPalette.primary(scheme) : ChartPalette.primary(scheme).opacity(0.35))
                    .cornerRadius(3)
            }
            if let usual = summary.usual {
                RuleMark(y: .value("Usual week", usual))
                    .foregroundStyle(Color.primary)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) {
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) {
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .chartXSelection(value: $selected)
        .accessibilityLabel("Working sets by week")
    }

    private func lifts(_ summary: MuscleSummary) -> some View {
        DataCard(caption: "Lifts", chevron: false) {
            VStack(spacing: 0) {
                ForEach(Array(summary.lifts.enumerated()), id: \.element.id) { index, lift in
                    if index > 0 { Divider() }
                    NavigationLink(value: DataRoute.lift(lift.key)) {
                        HStack {
                            Text(lift.name).multilineTextAlignment(.leading)
                            Spacer()
                            Text("\(lift.sets.studyNumber) \(lift.sets == 1 ? "set" : "sets")").foregroundStyle(.secondary).monospacedDigit()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

extension ChartRange {
    /// "in the last month" or "this year so far", after a change in estimated max.
    var changeSpan: String { self == .yearToDate ? phrase : "in " + phrase }
}
