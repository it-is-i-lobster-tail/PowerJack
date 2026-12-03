import Foundation

/// What the Custom Graph measures up the side. Saved by its raw value.
enum GraphMetric: String, CaseIterable, Identifiable {
    case sets, reps, weightMoved, heaviest, estimatedMax

    var id: Self { self }

    var label: String {
        switch self {
        case .sets: "Sets"
        case .reps: "Reps"
        case .weightMoved: "Weight Moved"
        case .heaviest: "Heaviest Set"
        case .estimatedMax: "Est. Max"
        }
    }

    /// Values that add up, so they can be stacked or split into a pie. The others are a best.
    var adds: Bool { self == .sets || self == .reps || self == .weightMoved }

    /// Values in tenths of a pound, shown in the lifter's unit.
    var isWeight: Bool { self == .weightMoved || self == .heaviest || self == .estimatedMax }
}

/// What the Custom Graph lays out along the bottom. Saved by its raw value.
enum GraphAxis: String, CaseIterable, Identifiable {
    case date, weekday, lift, muscle, reps, weight

    var id: Self { self }

    var label: String {
        switch self {
        case .date: "Date"
        case .weekday: "Weekday"
        case .lift: "Lift"
        case .muscle: "Muscle"
        case .reps: "Reps per Set"
        case .weight: "Set Weight"
        }
    }

    /// Lifts and muscles are names with no order, so they draw as rows sorted by size.
    var isCategory: Bool { self == .lift || self == .muscle }
    /// Plotted as numbers, so scatter and line read along them.
    var isNumber: Bool { self == .reps || self == .weight }
}

/// What splits the Custom Graph into colored series. Saved by its raw value.
enum GraphGrouping: String, CaseIterable, Identifiable {
    case none, lift, muscle

    var id: Self { self }

    var label: String {
        switch self {
        case .none: "None"
        case .lift: "Lift"
        case .muscle: "Muscle"
        }
    }

    /// Coloring by the thing already along the bottom says nothing new.
    static func choices(for axis: GraphAxis) -> [GraphGrouping] {
        allCases.filter { $0.rawValue != axis.rawValue }
    }
}

/// How the Custom Graph draws. Saved by its raw value.
enum GraphStyle: String, CaseIterable, Identifiable {
    case bar, line, scatter, pie

    var id: Self { self }

    var label: String {
        switch self {
        case .bar: "Bar"
        case .line: "Line"
        case .scatter: "Scatter"
        case .pie: "Pie"
        }
    }

    var symbol: String {
        switch self {
        case .bar: "chart.bar.fill"
        case .line: "chart.xyaxis.line"
        case .scatter: "chart.dots.scatter"
        case .pie: "chart.pie.fill"
        }
    }

    /// The styles that read well for an axis and metric: lines need an order along the bottom,
    /// and a pie needs names and a total to split.
    static func choices(for axis: GraphAxis, metric: GraphMetric) -> [GraphStyle] {
        switch axis {
        case .date, .reps, .weight: [.bar, .line, .scatter]
        case .weekday: metric.adds ? [.bar, .line, .pie] : [.bar, .line]
        case .lift, .muscle: metric.adds ? [.bar, .pie] : [.bar]
        }
    }
}

/// Which sets the Custom Graph counts. Saved as a string, such as "muscle:chest".
enum GraphFilter: Hashable {
    case all
    case muscle(Muscle)
    case lift(String)

    init(saved: String) {
        let parts = saved.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first, parts.count) {
        case ("muscle", 2): self = Muscle(rawValue: parts[1]).map(GraphFilter.muscle) ?? .all
        case ("lift", 2): self = .lift(parts[1])
        default: self = .all
        }
    }

    var saved: String {
        switch self {
        case .all: "all"
        case .muscle(let muscle): "muscle:\(muscle.rawValue)"
        case .lift(let key): "lift:\(key)"
        }
    }
}

/// The dates the Custom Graph covers: one of the shared ranges, or two fixed dates. Saved by its raw value.
enum GraphSpan: String, CaseIterable, Identifiable {
    case week, month, threeMonths, yearToDate, all, dates

    var id: Self { self }

    var range: ChartRange? { ChartRange(rawValue: rawValue) }

    var shortLabel: String { range?.shortLabel ?? "Dates" }
    var label: String { range?.label ?? "Fixed dates" }
}

/// One completed working set, flattened once so every change of axis redraws without walking the history again.
struct GraphSet: Equatable {
    let date: Date
    let key: String
    let lift: String
    let muscle: Muscle?
    /// Nil for holds, whose reps are seconds.
    let reps: Int?
    /// Tenths of a pound. Nil for sets without a weight, such as bodyweight, bands and holds.
    let load: Int?
    /// Weight × reps in tenths of a pound, doubled for a pair of dumbbells.
    let moved: Int
    /// Estimated one-rep max in tenths of a pound, when the set allows one.
    let estimate: Int?

    static func sets(from sessions: [StudySession]) -> [GraphSet] {
        sessions.flatMap { session in
            let weighed = EstimatedMax.estimates(session)
            return session.done.map { set in
                GraphSet(
                    date: session.date, key: session.key, lift: session.name, muscle: session.primary,
                    reps: session.timed ? nil : set.reps,
                    load: weighed ? set.load.flatMap { $0 > 0 ? $0 : nil } : nil,
                    moved: weighed ? TotalLifted.tenths(set) * (session.twoDumbbells ? 2 : 1) : 0,
                    estimate: weighed
                        ? ProgramExerciseHistory.estimate(load: set.load, reps: set.reps, rating: set.rating)?.tenthsPounds
                        : nil)
            }
        }
    }
}

/// Everything the lifter picked on the Custom Graph page.
struct GraphSettings: Equatable {
    var metric = GraphMetric.sets
    var axis = GraphAxis.date
    var grouping = GraphGrouping.none
    var style = GraphStyle.bar
    var filter = GraphFilter.all

    /// The style and coloring actually drawn, after dropping picks the axis and metric can't show.
    var resolved: GraphSettings {
        var settings = self
        let styles = GraphStyle.choices(for: axis, metric: metric)
        if !styles.contains(style) { settings.style = styles[0] }
        if settings.style == .pie || !GraphGrouping.choices(for: axis).contains(grouping) { settings.grouping = .none }
        return settings
    }
}

/// The Custom Graph's points, built from flattened sets.
struct CustomGraph: Equatable {
    /// One value at one place along the bottom, in one colored series.
    struct Point: Identifiable, Equatable {
        /// The bucket's first day, for a date axis.
        var date: Date?
        /// The number along the bottom, for reps or set weight.
        var number: Double?
        /// The name along the bottom, for weekdays, lifts and muscles.
        var name: String?
        /// The colored series, or "" without coloring.
        let group: String
        /// Raw: a count, or tenths of a pound for weight metrics.
        let value: Double

        var id: String { "\(date?.timeIntervalSinceReferenceDate ?? number ?? 0)|\(name ?? "")|\(group)" }
    }

    /// The most colored series. The rest are left out and the note says so.
    static let groupLimit = 6
    /// The most rows for lifts or muscles along the bottom.
    static let categoryLimit = 12

    let settings: GraphSettings
    let points: [Point]
    /// Series names, largest first, so colors follow size.
    let groups: [String]
    /// Names along the bottom in the order they draw: weekdays from the week's first day, others largest first.
    let names: [String]
    /// The bucket a date axis counts by.
    let bucket: Calendar.Component
    /// Sets left out, such as "Top 6 lifts shown."
    let note: String?

    var isEmpty: Bool { points.isEmpty }

    init(sets all: [GraphSet], settings requested: GraphSettings, interval: DateInterval?,
         unit: WeightUnit, calendar: Calendar) {
        let settings = requested.resolved
        self.settings = settings
        let metric = settings.metric
        let axis = settings.axis

        let sets = all.filter { set in
            if let interval, !interval.contains(set.date) || set.date == interval.end { return false }
            switch settings.filter {
            case .all: break
            case .muscle(let muscle): if set.muscle != muscle { return false }
            case .lift(let key): if set.key != key { return false }
            }
            switch metric {
            case .sets: break
            case .reps: if set.reps == nil { return false }
            case .weightMoved: if set.moved == 0 { return false }
            case .heaviest: if set.load == nil { return false }
            case .estimatedMax: if set.estimate == nil { return false }
            }
            switch axis {
            case .reps: return set.reps != nil
            case .weight: return set.load != nil
            case .muscle: return set.muscle != nil
            default: return true
            }
        }

        func value(_ sets: [GraphSet]) -> Double {
            switch metric {
            case .sets: Double(sets.count)
            case .reps: Double(sets.reduce(0) { $0 + ($1.reps ?? 0) })
            case .weightMoved: Double(sets.reduce(0) { $0 + $1.moved })
            case .heaviest: Double(sets.compactMap(\.load).max() ?? 0)
            case .estimatedMax: Double(sets.compactMap(\.estimate).max() ?? 0)
            }
        }

        // Dates count by day over a month, by week up to about half a year, then by month.
        let first = interval?.start ?? sets.map(\.date).min() ?? .now
        let last = interval?.end ?? sets.map(\.date).max() ?? .now
        let days = last.timeIntervalSince(first) / 86_400
        let bucket: Calendar.Component = days <= 31 ? .day : days <= 190 ? .weekOfYear : .month
        self.bucket = bucket

        let step = unit == .pounds ? 5.0 : 2.5
        let weekdays = calendar.shortWeekdaySymbols
        func muscleName(_ muscle: Muscle?) -> String { muscle?.rawValue.capitalized ?? "" }
        func groupName(_ set: GraphSet) -> String {
            switch settings.grouping {
            case .none: ""
            case .lift: set.lift
            case .muscle: muscleName(set.muscle)
            }
        }

        var notes: [String] = []
        // Keep the largest series and rows, so colors and rows stay readable.
        func largest(_ key: (GraphSet) -> String, limit: Int) -> [String] {
            Dictionary(grouping: sets, by: key).map { ($0.key, value($0.value)) }
                .sorted { ($0.1, $1.0) > ($1.1, $0.0) }.prefix(limit).map(\.0)
        }
        let groups = settings.grouping == .none ? [""] : largest(groupName, limit: Self.groupLimit)
        if settings.grouping != .none, Set(sets.map(groupName)).count > groups.count {
            notes.append("Top \(groups.count) \(settings.grouping == .lift ? "lifts" : "muscles") colored.")
        }
        self.groups = settings.grouping == .none ? [] : groups

        func nameKey(_ set: GraphSet) -> String {
            switch axis {
            case .lift: set.lift
            case .muscle: muscleName(set.muscle)
            case .weekday: weekdays[calendar.component(.weekday, from: set.date) - 1]
            default: ""
            }
        }
        var names: [String] = []
        if axis == .weekday {
            names = (0..<7).map { weekdays[(calendar.firstWeekday - 1 + $0) % 7] }
        } else if axis.isCategory {
            names = largest(nameKey, limit: Self.categoryLimit)
            if Set(sets.map(nameKey)).count > names.count {
                notes.append("Top \(names.count) \(axis == .lift ? "lifts" : "muscles") shown.")
            }
        }
        self.names = names
        self.note = notes.isEmpty ? nil : notes.joined(separator: " ")

        let keptGroups = Set(groups)
        let keptNames = Set(names)
        struct Spot: Hashable { var date: Date?; var number: Double?; var name: String?; var group: String }
        var buckets: [Spot: [GraphSet]] = [:]
        for set in sets {
            let group = groupName(set)
            guard keptGroups.contains(group) else { continue }
            var spot = Spot(group: group)
            switch axis {
            case .date: spot.date = calendar.dateInterval(of: bucket, for: set.date)?.start ?? set.date
            case .reps: spot.number = Double(set.reps ?? 0)
            case .weight:
                let shown = unit.value(fromTenthsPounds: set.load ?? 0)
                spot.number = (shown / step).rounded() * step
            case .weekday, .lift, .muscle:
                let name = nameKey(set)
                guard keptNames.contains(name) else { continue }
                spot.name = name
            }
            buckets[spot, default: []].append(set)
        }
        points = buckets.map { spot, sets in
            Point(date: spot.date, number: spot.number, name: spot.name, group: spot.group, value: value(sets))
        }
        .filter { $0.value > 0 }
        .sorted { a, b in
            let order = { (point: Point) in names.firstIndex(of: point.name ?? "") ?? 0 }
            return (a.date ?? .distantPast, a.number ?? 0, order(a), groups.firstIndex(of: a.group) ?? 0)
                < (b.date ?? .distantPast, b.number ?? 0, order(b), groups.firstIndex(of: b.group) ?? 0)
        }
    }

    /// A raw value in the units the graph shows: a count, or the lifter's weight unit.
    func shown(_ raw: Double, unit: WeightUnit) -> Double {
        settings.metric.isWeight ? unit.value(fromTenthsPounds: Int(raw)) : raw
    }

    /// The pie for names along the bottom with a total to split, largest first.
    func pie(unit: WeightUnit) -> StudyPie {
        let totals = Dictionary(grouping: points, by: { $0.name ?? "" }).mapValues { $0.reduce(0) { $0 + $1.value } }
        let measure: StudyPie.Measure = settings.metric.isWeight ? .weight(unit) : .count
        let slices = names.enumerated().compactMap { index, name -> StudyPie.Slice? in
            guard let total = totals[name], total > 0 else { return nil }
            return StudyPie.Slice(name: name, value: total, text: measure.exact(total), color: index)
        }
        // Names are already largest first, and weekdays keep the week's order.
        // Named by what it counts, such as "558 sets" in the middle, since the page's heading names the rest.
        return StudyPie(title: settings.metric.label, slices: slices, measure: measure)
    }

    /// "Reps by Week", naming the date bucket when dates run along the bottom.
    var title: String {
        let along: String
        switch settings.axis {
        case .date: along = bucket == .day ? "Day" : bucket == .weekOfYear ? "Week" : "Month"
        default: along = settings.axis.label
        }
        return "\(settings.metric.label) by \(along)"
    }
}
