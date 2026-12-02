import Charts
import SwiftData
import SwiftUI

/// The Data tab's first screen: a few cards that answer "am I getting stronger, and am I training enough?",
/// with every other chart one row away.
struct DataHome: View {
    let summary: DataSummary
    let unit: WeightUnit
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let top = summary.lifts.first {
                StrengthCard(top: top, others: Array(summary.lifts.dropFirst()), unit: unit)
            }
            if !summary.muscles.isEmpty {
                MuscleWeekCard(muscles: summary.muscles)
            }
            halfCards
            if let lifted = summary.lifted {
                NavigationLink(value: GalleryCardID(study: .totalLifted, exerciseKeys: [])) {
                    TotalLiftedCard(lifted: lifted, unit: unit)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("data.home.totalLifted")
            }
            NavigationLink(value: DataRoute.charts) {
                HStack {
                    Label("More charts", systemImage: "chart.xyaxis.line")
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 50)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .powerJackGroupedCard()
            .accessibilityIdentifier("data.home.moreCharts")
        }
    }

    /// This week and records sit side by side, or one above the other at large text sizes.
    @ViewBuilder private var halfCards: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        if summary.workouts != nil || !summary.records.isEmpty {
            layout {
                if let workouts = summary.workouts { WorkoutWeekCard(workouts: workouts) }
                if !summary.records.isEmpty { RecordsCard(records: summary.records, unit: unit) }
            }
        }
    }
}

/// A Health-style card: a small caption with a chevron, then the content.
struct DataCard<Content: View>: View {
    let caption: String
    var chevron = true
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                Text(caption.uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if chevron {
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            .accessibilityHidden(true)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .powerJackGroupedCard()
    }
}

/// The big number: a value in large rounded digits with its unit after it.
struct BigNumber: View {
    let value: String
    var unit: String = ""

    var body: some View {
        let number = Text(value).font(.system(.largeTitle, design: .rounded).weight(.semibold))
        let suffix = Text(unit.isEmpty ? "" : " \(unit)").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
        Text("\(number)\(suffix)")
            .monospacedDigit()
            .lineLimit(2)
            .minimumScaleFactor(0.8)
    }
}

private struct StrengthCard: View {
    let top: DataSummary.Lift
    let others: [DataSummary.Lift]
    let unit: WeightUnit
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.modelContext) private var modelContext
    @State private var plannedMaxes: [String: Int] = [:]

    /// The estimate from logged sets, or the running program's max for the lift while that's higher,
    /// so the card matches the max the workout plans from.
    private func shownMax(_ lift: DataSummary.Lift) -> Int { max(lift.now, plannedMaxes[lift.key] ?? 0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink(value: DataRoute.lift(top.key)) {
                DataCard(caption: "Strength") {
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                        : AnyLayout(HStackLayout(alignment: .bottom, spacing: 12))
                    layout {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(top.name).font(.headline).lineLimit(2)
                            BigNumber(value: DataFormat.estimate(shownMax(top), unit), unit: "\(unit.symbol) est. max")
                            if let change = top.change {
                                DataFormat.change(change, span: "in 8 weeks", unit: unit).font(.subheadline.weight(.medium))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if top.trend.count > 1 {
                            Sparkline(points: top.trend)
                                .frame(width: typeSize.isAccessibilitySize ? nil : 110, height: 52)
                                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil)
                        }
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Strength. \(top.name), \(DataFormat.estimate(shownMax(top), unit)) \(unit.name.lowercased()) estimated max"
                                + (top.change.map { ". " + DataFormat.spokenChange($0, span: "in 8 weeks", unit: unit) } ?? ""))
            .accessibilityHint("Opens the lift.")
            .accessibilityIdentifier("data.home.strength")
            if !others.isEmpty {
                Divider().padding(.leading, 16)
                HStack(alignment: .top, spacing: 0) {
                    ForEach(others) { lift in
                        NavigationLink(value: DataRoute.lift(lift.key)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lift.name).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                Text("\(DataFormat.estimate(shownMax(lift), unit)) \(unit.symbol)")
                                    .font(.headline).monospacedDigit()
                                if let change = lift.change {
                                    DataFormat.change(change, span: "", unit: unit).font(.caption.weight(.medium))
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(lift.name), \(DataFormat.estimate(shownMax(lift), unit)) \(unit.name.lowercased()) estimated max"
                                            + (lift.change.map { ". " + DataFormat.spokenChange($0, span: "in 8 weeks", unit: unit) } ?? ""))
                    }
                }
            }
        }
        .powerJackGroupedCard()
        .task(id: ([top] + others).map(\.key)) {
            var found: [String: Int] = [:]
            for lift in [top] + others {
                found[lift.key] = PlannedMax.tenthsPounds(forKey: lift.key, in: modelContext)
            }
            plannedMaxes = found
        }
    }
}

/// A small est. max line with a light fill and a dot on the latest week.
struct Sparkline: View {
    let points: [MaxPoint]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let values = points.map(\.tenths)
        let low = Double(values.min() ?? 0)
        let high = Double(values.max() ?? 1)
        let pad = Swift.max((high - low) * 0.15, 10)
        let ink = ChartPalette.primary(scheme)
        Chart {
            ForEach(points) { point in
                AreaMark(x: .value("Week", point.date), yStart: .value("Floor", low - pad), yEnd: .value("Max", Double(point.tenths)))
                    .foregroundStyle(.linearGradient(colors: [ink.opacity(0.25), ink.opacity(0)],
                                                     startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Week", point.date), y: .value("Max", Double(point.tenths)))
                    .foregroundStyle(ink)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            if let last = points.last {
                PointMark(x: .value("Week", last.date), y: .value("Max", Double(last.tenths)))
                    .foregroundStyle(ink)
                    .symbolSize(50)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: (low - pad)...(high + pad))
        .accessibilityHidden(true)
    }
}

/// This week's sets per muscle, drawn like the workout summary: thick bars colored by volume tier, sized against
/// this week's longest, with the count at each bar's end and the usual week beside it.
private struct MuscleWeekCard: View {
    /// Rust, for a muscle well behind on the week's last day.
    private static let behind = Color(red: 0.74, green: 0.36, blue: 0.2)

    let muscles: [DataSummary.MuscleWeek]

    var body: some View {
        DataCard(caption: "Sets per muscle · this week", chevron: false) {
            VStack(alignment: .leading, spacing: 14) {
                MuscleBarChart(
                    bars: muscles.map(bar),
                    spokenUnit: { $0 == 1 ? "set this week" : "sets this week" },
                    link: { DataRoute.muscle($0) },
                    stacksAtLargeText: true
                )
                TierLegend()
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("data.home.muscles")
    }

    private func bar(_ row: DataSummary.MuscleWeek) -> MuscleBar {
        let usual = row.usual > 0 ? row.usual.studyNumber : nil
        let spoken = [usual.map { "usual week \($0)" }, row.isBehind ? "behind" : nil].compactMap { $0 }
        return MuscleBar(
            muscle: row.muscle,
            value: Double(row.sets),
            color: VolumeTier(weeklySets: Double(row.sets)).color,
            valueColor: row.isBehind ? Self.behind : nil,
            note: usual.map { "usual \($0)" },
            accessibilityNote: spoken.isEmpty ? nil : spoken.joined(separator: ", ")
        )
    }
}

/// One line of tier dots with their weekly set ranges. It wraps at large text sizes.
private struct TierLegend: View {
    var body: some View {
        VolumeTier.allCases.reduce(Text(verbatim: "")) { line, tier in
            let dot = Text(Image(systemName: "circle.fill")).font(.caption2).foregroundStyle(tier.color)
            let gap = tier == VolumeTier.allCases.first ? "" : "   "
            // A no-break space keeps each dot with its range when the line wraps.
            return Text("\(line)\(gap)\(dot)\u{00A0}\(tier.setRange)")
        }
        .accessibilityHidden(true)
    }
}

private struct WorkoutWeekCard: View {
    let workouts: DataSummary.Workouts
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        DataCard(caption: "This week", chevron: false) {
            VStack(alignment: .leading, spacing: 8) {
                BigNumber(value: "\(workouts.done)", unit: workouts.goal.map { "of \($0)" } ?? "")
                Text(workouts.done == 1 && workouts.goal == nil ? "workout" : "workouts")
                    .font(.subheadline).foregroundStyle(.secondary)
                let top = Double(Swift.max(workouts.weeks.max() ?? 1, 1))
                HStack(spacing: 3) {
                    ForEach(Array(workouts.weeks.enumerated()), id: \.offset) { _, count in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(count == 0 ? AnyShapeStyle(.quaternary)
                                  : AnyShapeStyle(ChartPalette.primary(scheme).opacity(0.3 + 0.7 * Double(count) / top)))
                            .aspectRatio(1, contentMode: .fit)
                    }
                }
                Text("Last 12 weeks").font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("This week, \(workouts.done)" + (workouts.goal.map { " of \($0)" } ?? "") + " workouts")
        .accessibilityValue("Last 12 weeks: " + workouts.weeks.map(String.init).joined(separator: ", "))
        .accessibilityIdentifier("data.home.week")
    }
}

private struct RecordsCard: View {
    let records: [LiftRecord]
    let unit: WeightUnit

    var body: some View {
        NavigationLink(value: DataRoute.records) {
            DataCard(caption: "Records") {
                VStack(alignment: .leading, spacing: 8) {
                    BigNumber(value: "\(records.count)", unit: "new")
                    Text("Last 30 days").font(.subheadline).foregroundStyle(.secondary)
                    ForEach(records.prefix(2)) { record in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(record.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            Text("\(record.reps) × \(DataFormat.load(record.load, unit)) \(unit.symbol)")
                                .font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                    }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Records, \(records.count) new in the last 30 days. "
                            + records.prefix(2).map { "\($0.name) \($0.reps) reps at \(DataFormat.load($0.load, unit)) \(unit.symbol)" }
            .joined(separator: ", "))
        .accessibilityHint("Opens recent records.")
        .accessibilityIdentifier("data.home.records")
    }
}

/// Every record from the last 30 days, newest first.
struct RecordsPage: View {
    let records: [LiftRecord]
    let unit: WeightUnit
    let today: Date
    let calendar: Calendar

    var body: some View {
        List {
            Section {
                ForEach(records) { record in
                    NavigationLink(value: DataRoute.lift(record.key)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.name)
                            Text("\(record.reps) × \(DataFormat.load(record.load, unit)) \(unit.symbol) · "
                                 + DataFormat.relativeDay(record.date, today: today, calendar: calendar).capitalizedFirst)
                                .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
            } footer: {
                Text("A record is a heavier weight than ever before for that many reps.")
            }
        }
        .navigationTitle("Records")
        .navigationSubtitle("Last 30 days")
    }
}

extension String {
    /// "Yesterday" from "yesterday".
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// This month's total weight moved, against the same days of last month.
private struct TotalLiftedCard: View {
    let lifted: DataSummary.Lifted
    let unit: WeightUnit
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    private var changeText: Text? {
        guard let change = lifted.change else { return nil }
        if change == 0 { return Text("— flat vs last month").foregroundStyle(.secondary) }
        return change > 0
            ? Text("▲ \(change)% vs last month").foregroundStyle(.green)
            : Text("▼ \(-change)% vs last month").foregroundStyle(.secondary)
    }

    var body: some View {
        DataCard(caption: "Weight moved") {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(alignment: .bottom, spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    BigNumber(value: unit.value(fromTenthsPounds: lifted.month).formatted(.number.precision(.fractionLength(0))),
                              unit: "\(unit.symbol) this month")
                    changeText?.font(.subheadline.weight(.medium))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Chart(Array(lifted.months.enumerated()), id: \.offset) { index, tenths in
                    BarMark(x: .value("Month", index), y: .value("Lifted", tenths))
                        .foregroundStyle(index == lifted.months.count - 1 ? ChartPalette.primary(scheme) : ChartPalette.primary(scheme).opacity(0.4))
                        .cornerRadius(2)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(width: typeSize.isAccessibilitySize ? nil : 110, height: 52)
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil)
                .accessibilityHidden(true)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Weight moved, \(TotalLifted.exact(lifted.month, unit)) this month"
                            + (lifted.change.map { ", \($0 >= 0 ? "up" : "down") \(abs($0)) percent on last month" } ?? ""))
        .accessibilityHint("Opens the Weight Moved chart.")
    }
}
