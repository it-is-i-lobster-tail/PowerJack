import Charts
import SwiftUI

/// One lift: its estimated max over time, its best sets and its last few workouts.
struct LiftPage: View {
    let lift: LiftSummary
    let unit: WeightUnit
    @AppStorage(ChartRange.pageStorageKey) private var range = ChartRange.pageDefault
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if lift.estimates {
                    ChartRangePicker(range: $range, segmented: true)
                    EstimatedMaxCard(points: lift.trend(range), change: lift.change(range), range: range, unit: unit)
                    if !lift.bestSets.isEmpty { bestSets }
                }
                if !lift.recent.isEmpty { recentWorkouts }
            }
            .padding(16)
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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ChartRangePicker(range: $range, segmented: true)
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
            .padding(16)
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
