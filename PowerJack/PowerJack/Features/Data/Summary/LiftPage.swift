import Charts
import SwiftUI

/// One lift: its estimated max over time, its best sets and its last few workouts.
struct LiftPage: View {
    let lift: LiftSummary
    let unit: WeightUnit
    @AppStorage(ChartRange.pageStorageKey) private var range = ChartRange.pageDefault
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ChartPage(range: $range) {
            if lift.estimates {
                EstimatedMaxCard(points: lift.trend(range), change: lift.change(range), range: range, unit: unit)
            }
            WorkCard(lift: lift, range: range)
            FrequencyCard(weeks: lift.workWeeks(range))
            if lift.estimates {
                MaxCompareCard(maxes: lift.trend(range), weeks: lift.workWeeks(range), unit: unit)
            }
            let loaded = lift.loadedSets(range)
            if !loaded.isEmpty { RepsWeightCard(sets: loaded, unit: unit) }
            let split = lift.repSplit(range)
            if split.total > 0 { RepRangeCard(split: split) }
            if lift.estimates && !lift.bestSets.isEmpty { bestSets }
            if !lift.recent.isEmpty { recentWorkouts }
        }
        .navigationTitle(lift.name)
        .navigationSubtitle(lift.lastTrained.map {
            "Last trained \(DataFormat.relativeDay($0, today: lift.today, calendar: lift.calendar))"
        } ?? "")
        .accessibilityIdentifier("data.lift")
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
                        Group {
                            if set.isNew {
                                Text("New").font(.caption.weight(.semibold)).foregroundStyle(.green)
                            } else {
                                Text(DataFormat.shortDate(set.date, today: lift.today, calendar: lift.calendar))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(minWidth: 64, alignment: .trailing)
                    }
                    .frame(minHeight: 40)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var recentWorkouts: some View {
        DataCard(caption: "Recent workouts", chevron: false) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lift.recent.enumerated()), id: \.element.id) { index, workout in
                    if index > 0 { Divider() }
                    // At large text sizes the day sits above the sets, so the sets keep a full line.
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                    layout {
                        Text(DataFormat.day(workout.date, today: lift.today, calendar: lift.calendar))
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 56, alignment: .leading)
                        Text(DataFormat.sets(workout.groups, unit: unit, timed: lift.timed)).monospacedDigit()
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 10)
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
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: typeSize.isAccessibilitySize ? 2 : 4)
        DataCard(caption: "Work", chevron: false) {
            VStack(alignment: .leading, spacing: 14) {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach([LiftSummary.Measure.sets, .reps, .repsPerSet, .time], id: \.self) { tile($0, now: now, before: before) }
                }
                .sensoryFeedback(.selection, trigger: measure)
                chart(lift.workWeeks(range)).frame(height: height)
                Text(footnote).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var footnote: String {
        range == .all ? measure.weekly : "\(measure.weekly) · change vs \(range.before)"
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
        case .sets, .reps, .times: value.formatted(.number.precision(.fractionLength(0)))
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

/// How many workouts had this exercise each week.
private struct FrequencyCard: View {
    let weeks: [LiftSummary.WorkWeek]
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 120

    var body: some View {
        let average = weeks.isEmpty ? 0 : Double(weeks.reduce(0) { $0 + $1.work.times }) / Double(weeks.count)
        DataCard(caption: "Weekly frequency", chevron: false) {
            VStack(alignment: .leading, spacing: 12) {
                BigNumber(value: average.formatted(.number.precision(.fractionLength(1))), unit: "times a week")
                Chart(weeks) { week in
                    BarMark(x: .value("Week", week.start, unit: .weekOfYear), y: .value("Workouts", week.work.times))
                        .foregroundStyle(ChartPalette.primary(scheme))
                        .cornerRadius(3)
                }
                .modifier(WeeklyAxes())
                .frame(height: height)
                .accessibilityLabel("Workouts with this exercise by week")
            }
        }
    }
}

/// One weekly number in bars with the estimated max as a line over them, on its own scale at the left.
private struct MaxCompareCard: View {
    let maxes: [MaxPoint]
    let weeks: [LiftSummary.WorkWeek]
    let unit: WeightUnit
    @State private var measure = LiftSummary.Measure.times
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 200

    private static let choices: [(LiftSummary.Measure, String)] = [(.times, "Frequency"), (.repsPerSet, "Reps per Set"), (.sets, "Sets")]

    var body: some View {
        DataCard(caption: "Against estimated max", chevron: false) {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Compare", selection: $measure) {
                    ForEach(Self.choices, id: \.0) { Text($0.1).tag($0.0) }
                }
                .pickerStyle(.segmented)
                chart.frame(height: height)
                HStack(spacing: 14) {
                    key(1, "Est. max (\(unit.symbol)), left")
                    key(0, "\(measure.weekly), right")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func key(_ color: Int, _ text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(ChartPalette.color(at: color, scheme: scheme)).frame(width: 8, height: 8)
            Text(text).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private var chart: some View {
        let values = weeks.map { $0.work.value(measure) }
        let top = Swift.max((values.max() ?? 1) * 1.15, 1)
        let pounds = maxes.map { unit.value(fromTenthsPounds: $0.tenths) }
        let low = (pounds.min() ?? 0) - 5
        let high = (pounds.max() ?? 1) + 5
        // The estimated max drawn on the bars' scale: `low` at the bottom, `high` at the top.
        func place(_ value: Double) -> Double { (value - low) / Swift.max(high - low, 1) * top }
        let ticks = stride(from: (low / 10).rounded(.up) * 10, through: high, by: Swift.max(((high - low) / 3 / 10).rounded() * 10, 5)).map { $0 }
        let bars = ChartPalette.color(at: 0, scheme: scheme)
        let line = ChartPalette.color(at: 1, scheme: scheme)
        return Chart {
            ForEach(weeks) { week in
                BarMark(x: .value("Week", week.start, unit: .weekOfYear), y: .value(measure.title, week.work.value(measure)))
                    .foregroundStyle(bars.opacity(0.55))
                    .cornerRadius(3)
            }
            ForEach(maxes) { point in
                LineMark(x: .value("Week", point.date, unit: .weekOfYear),
                         y: .value("Est. max", place(unit.value(fromTenthsPounds: point.tenths))))
                    .foregroundStyle(line)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .interpolationMethod(.monotone)
                PointMark(x: .value("Week", point.date, unit: .weekOfYear),
                          y: .value("Est. max", place(unit.value(fromTenthsPounds: point.tenths))))
                    .foregroundStyle(line).symbolSize(16)
            }
        }
        .chartYScale(domain: 0...top)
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
            AxisMarks(position: .leading, values: ticks.map(place)) { value in
                AxisValueLabel {
                    if let placed = value.as(Double.self) {
                        Text((low + placed / top * (high - low)).formatted(.number.precision(.fractionLength(0))))
                            .foregroundStyle(line)
                    }
                }
            }
        }
        .animation(.snappy(duration: 0.3), value: measure)
        .accessibilityLabel("\(measure.weekly) with the estimated max by week")
    }
}

/// Each working set's reps against its weight, with a straight trend line through them.
private struct RepsWeightCard: View {
    let sets: [LiftSummary.LoadedSet]
    let unit: WeightUnit
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 200

    var body: some View {
        let ink = ChartPalette.primary(scheme)
        let points = sets.map { (x: unit.value(fromTenthsPounds: $0.load), y: Double($0.reps)) }
        let xs = points.map(\.x)
        let trend = Self.trend(points)
        DataCard(caption: "Reps per set vs weight", chevron: false) {
            VStack(alignment: .leading, spacing: 12) {
                Chart {
                    ForEach(sets) { set in
                        PointMark(x: .value("Weight", unit.value(fromTenthsPounds: set.load)), y: .value("Reps", set.reps))
                            .foregroundStyle(ink.opacity(0.45))
                            .symbolSize(40)
                    }
                    if let trend, let first = xs.min(), let last = xs.max() {
                        ForEach([first, last], id: \.self) { x in
                            LineMark(x: .value("Weight", x), y: .value("Trend", trend.intercept + trend.slope * x),
                                     series: .value("Line", "Trend"))
                                .foregroundStyle(ChartPalette.color(at: 1, scheme: scheme))
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        }
                    }
                }
                .chartXScale(domain: .automatic(includesZero: false))
                .modifier(WeeklyAxes(yCount: 4))
                .frame(height: height)
                .accessibilityLabel("Reps per set against weight")
                Text(trend.map { Self.summary($0.slope, unit: unit) } ?? "Each dot is a set: reps up, \(unit.symbol) across")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// "Each dot is a working set · about 1 rep fewer per 10 lb".
    private static func summary(_ slope: Double, unit: WeightUnit) -> String {
        let step = unit == .pounds ? 10.0 : 5.0
        let reps = abs(slope * step)
        let amount = reps.formatted(.number.precision(.fractionLength(reps < 10 ? 1 : 0)))
        let direction = slope < 0 ? "fewer" : "more"
        return "Each dot is a set: reps up, \(unit.symbol) across · trend: \(amount) \(direction) reps per \(step.formatted()) \(unit.symbol)"
    }

    /// The least-squares line, or nil when every set is at one weight.
    private static func trend(_ points: [(x: Double, y: Double)]) -> (slope: Double, intercept: Double)? {
        guard points.count >= 3 else { return nil }
        let n = Double(points.count)
        let meanX = points.reduce(0) { $0 + $1.x } / n
        let meanY = points.reduce(0) { $0 + $1.y } / n
        let spread = points.reduce(0) { $0 + ($1.x - meanX) * ($1.x - meanX) }
        guard spread > 0 else { return nil }
        let slope = points.reduce(0) { $0 + ($1.x - meanX) * ($1.y - meanY) } / spread
        return (slope, meanY - slope * meanX)
    }
}

/// This exercise's working sets split by rep range, in one bar.
private struct RepRangeCard: View {
    let split: RepRangeSplit
    @State private var focus: Int?

    var body: some View {
        DataCard(caption: "Rep ranges", chevron: false) {
            VStack(alignment: .leading, spacing: 12) {
                RepRangeLegend(focus: $focus)
                RepRangeBar(split: split, height: 22, showsLabels: true, progress: 1)
                    .environment(\.repRangeFocus, focus)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(zip(RepRangeSplit.ranges, split.percents).filter { $1 > 0 }
                        .map { "\($1)% \($0.name) reps" }.joined(separator: ", "))
            }
        }
    }
}

private struct EstimatedMaxCard: View {
    @Environment(\.colorScheme) private var scheme
    let points: [MaxPoint]
    let change: MaxChange?
    let range: ChartRange
    let unit: WeightUnit
    @State private var selected: Date?
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 220

    /// The week under the finger, while dragging.
    private var reading: MaxPoint? {
        guard let selected else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selected)) < abs($1.date.timeIntervalSince(selected)) }
    }

    var body: some View {
        DataCard(caption: "Estimated max", chevron: false) {
            VStack(alignment: .leading, spacing: 12) {
                header
                if points.isEmpty {
                    Text("No weighted sets in this range.").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    chart.frame(height: height)
                }
            }
        }
    }

    @ViewBuilder private var header: some View {
        if let reading {
            VStack(alignment: .leading, spacing: 2) {
                BigNumber(value: DataFormat.estimate(reading.tenths, unit), unit: unit.symbol)
                Text("Week of \(reading.date.formatted(.dateTime.month(.abbreviated).day().year()))")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        } else if let change {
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
        let ink = ChartPalette.primary(scheme)
        return Chart {
            ForEach(points) { point in
                let value = unit.value(fromTenthsPounds: point.tenths)
                AreaMark(x: .value("Week", point.date), yStart: .value("Floor", low - pad), yEnd: .value("Est. max", value))
                    .foregroundStyle(.linearGradient(colors: [ink.opacity(0.22), ink.opacity(0)],
                                                     startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Week", point.date), y: .value("Est. max", value))
                    .foregroundStyle(ink)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            if let last = points.last, reading == nil {
                PointMark(x: .value("Week", last.date), y: .value("Est. max", unit.value(fromTenthsPounds: last.tenths)))
                    .foregroundStyle(ink).symbolSize(70)
            }
            if let reading {
                RuleMark(x: .value("Week", reading.date)).foregroundStyle(Color.secondary.opacity(0.5))
                PointMark(x: .value("Week", reading.date), y: .value("Est. max", unit.value(fromTenthsPounds: reading.tenths)))
                    .foregroundStyle(ink).symbolSize(90)
            }
        }
        .chartYScale(domain: (low - pad)...(high + pad))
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
        .navigationSubtitle("Sets where it's the main muscle")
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
                BigNumber(value: "\(week.sets)", unit: week.sets == 1 ? "set" : "sets")
                Text("Week of \(week.start.formatted(.dateTime.month(.abbreviated).day().year()))")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        } else if let week = summary.weeks.last {
            VStack(alignment: .leading, spacing: 2) {
                BigNumber(value: "\(week.sets)", unit: week.sets == 1 ? "set this week" : "sets this week")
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
                            Text("\(lift.sets) \(lift.sets == 1 ? "set" : "sets")").foregroundStyle(.secondary).monospacedDigit()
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

private extension ChartRange {
    /// "in the last month" or "this year so far", after a change in estimated max.
    var changeSpan: String { self == .yearToDate ? phrase : "in " + phrase }
}
