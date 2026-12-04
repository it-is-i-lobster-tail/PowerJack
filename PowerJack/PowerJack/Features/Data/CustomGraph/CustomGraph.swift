import Foundation

/// Short lines that say what a Custom Graph choice means. A menu subtitle stays within `limit` so it never wraps,
/// and the notes under the graph stay within `noteLimit`.
enum GraphMeaning {
    static let limit = 24
    static let noteLimit = 46
    static let oneSide = "Single-arm and single-leg reps count one side."
}

/// What the Custom Graph measures. Saved by its raw value.
enum GraphMetric: String, Codable, CaseIterable, Identifiable {
    case sets, reps, weightMoved, heaviest, estimatedMax, setTime

    var id: Self { self }

    var label: String {
        switch self {
        case .sets: "Total Sets"
        case .reps: "Total Reps"
        case .weightMoved: "Weight Moved"
        case .heaviest: "Heaviest Set"
        case .estimatedMax: "Est. Max"
        case .setTime: "Set Duration"
        }
    }

    /// What the metric means, as its menu subtitle.
    var meaning: String {
        switch self {
        case .sets: "Every completed set"
        case .reps: "Every rep of every set"
        case .weightMoved: "Weight × reps, added up"
        case .heaviest: "Most weight in one set"
        case .estimatedMax: "Best 1RM from your sets"
        case .setTime: "Minutes from set to set"
        }
    }

    /// The menu icon.
    var symbol: String {
        switch self {
        case .sets: "square.stack.3d.up"
        case .reps: "repeat"
        case .weightMoved: "scalemass"
        case .heaviest: "dumbbell"
        case .estimatedMax: "trophy"
        case .setTime: "timer"
        }
    }

    /// Values that add up, so bars of them stack. The others are a best, so their bars stand side by side.
    var adds: Bool { self == .sets || self == .reps || self == .weightMoved }

    /// Values in tenths of a pound, shown in the lifter's unit.
    var isWeight: Bool { self == .weightMoved || self == .heaviest || self == .estimatedMax }

    /// Values in seconds, shown in minutes.
    var isTime: Bool { self == .setTime }

    /// The unit named beside the axis: the lifter's weight unit, "min", or nothing for counts.
    func axisUnit(_ unit: WeightUnit) -> String { isWeight ? unit.symbol : isTime ? "min" : "" }

    /// Whether a set counts toward this metric: a weight metric needs a weighed set.
    func counts(_ set: GraphSet) -> Bool {
        switch self {
        case .sets: true
        case .reps: set.reps != nil
        case .weightMoved: set.moved > 0
        case .heaviest: set.load != nil
        case .estimatedMax: set.estimate != nil
        case .setTime: set.seconds != nil
        }
    }

    /// The metric over some sets, raw: a count, tenths of a pound, or an average in seconds.
    func value(_ sets: [GraphSet]) -> Double {
        switch self {
        case .sets: return Double(sets.count)
        case .reps: return Double(sets.reduce(0) { $0 + ($1.reps ?? 0) })
        case .weightMoved: return Double(sets.reduce(0) { $0 + $1.moved })
        case .heaviest: return Double(sets.compactMap(\.load).max() ?? 0)
        case .estimatedMax: return Double(sets.compactMap(\.estimate).max() ?? 0)
        case .setTime:
            let seconds = sets.compactMap(\.seconds)
            return seconds.isEmpty ? 0 : seconds.reduce(0, +) / Double(seconds.count)
        }
    }

    /// A raw value in the units the graph shows: a count, or the lifter's weight unit.
    func shown(_ raw: Double, unit: WeightUnit) -> Double {
        isWeight ? unit.value(fromTenthsPounds: Int(raw)) : isTime ? raw / 60 : raw
    }
}

/// What the Custom Graph lays out along the bottom. Saved by its raw value.
enum GraphAxis: String, Codable, CaseIterable, Identifiable {
    case date, weekday, lift, muscle, reps, weight
    /// Any metric along the bottom too, one point per workout, so anything can plot against anything.
    case workoutSets, workoutReps, workoutMoved, workoutHeaviest, workoutMax, workoutSetTime

    var id: Self { self }

    var label: String {
        switch self {
        case .date: "Date"
        case .weekday: "Weekday"
        case .lift: "Exercise"
        case .muscle: "Muscle"
        case .reps: "Reps per Set"
        case .weight: "Set Weight"
        default: "Workout " + (metric?.label ?? "")
        }
    }

    /// What the axis means, as its menu subtitle. A per-workout axis sits under a "Per workout" heading, so it
    /// says what its metric means.
    var meaning: String {
        switch self {
        case .date: "By day, week or month"
        case .weekday: "Totals for each weekday"
        case .lift: "One row per exercise"
        case .muscle: "By main muscle worked"
        case .reps: "Sets grouped by reps"
        case .weight: "Sets grouped by weight"
        default: metric?.meaning ?? ""
        }
    }

    /// The name inside the menu, where a "Per workout" heading already says "Workout".
    var shortLabel: String { metric?.label ?? label }

    /// The menu icon. A per-workout axis uses its metric's icon.
    var symbol: String {
        switch self {
        case .date: "calendar"
        case .weekday: "calendar.day.timeline.left"
        case .lift: "figure.strengthtraining.traditional"
        case .muscle: "figure.arms.open"
        case .reps: "number"
        case .weight: "scalemass"
        default: metric?.symbol ?? "chart.xyaxis.line"
        }
    }

    /// The metric each workout's point sits at along the bottom.
    var metric: GraphMetric? {
        switch self {
        case .workoutSets: .sets
        case .workoutReps: .reps
        case .workoutMoved: .weightMoved
        case .workoutHeaviest: .heaviest
        case .workoutMax: .estimatedMax
        case .workoutSetTime: .setTime
        default: nil
        }
    }

    /// The axes that read each set, then the metrics that read each workout.
    static let perSet: [GraphAxis] = [.date, .weekday, .lift, .muscle, .reps, .weight]
    static let perWorkout: [GraphAxis] = [.workoutSets, .workoutReps, .workoutMoved, .workoutHeaviest, .workoutMax,
                                          .workoutSetTime]

    /// Lifts and muscles are names with no order, so they draw as rows sorted by size.
    var isCategory: Bool { self == .lift || self == .muscle }
    /// Plotted as numbers.
    var isNumber: Bool { self == .reps || self == .weight || metric != nil }
    /// Whether the numbers along the bottom are weights, shown in the lifter's unit.
    var isWeight: Bool { self == .weight || metric?.isWeight == true }
}

/// What splits the Custom Graph into colored series. Saved by its raw value.
enum GraphGrouping: String, Codable, CaseIterable, Identifiable {
    case none, lift, muscle

    var id: Self { self }

    var label: String {
        switch self {
        case .none: "None"
        case .lift: "Exercise"
        case .muscle: "Muscle"
        }
    }

    /// What the coloring means, as its menu subtitle.
    var meaning: String {
        switch self {
        case .none: "One color"
        case .lift: "A color per exercise"
        case .muscle: "A color per muscle"
        }
    }

    /// The menu icon.
    var symbol: String {
        switch self {
        case .none: "circle"
        case .lift: "figure.strengthtraining.traditional"
        case .muscle: "figure.arms.open"
        }
    }

    /// Coloring by the thing already along the bottom says nothing new.
    static func choices(for axis: GraphAxis) -> [GraphGrouping] {
        allCases.filter { $0.rawValue != axis.rawValue }
    }
}

/// How the Custom Graph draws. Every style works with every axis and metric: it's a sandbox.
enum GraphStyle: String, Codable, CaseIterable, Identifiable {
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
}

/// Which sets the Custom Graph counts. Saved as a string, such as "muscle:chest".
enum GraphFilter: Hashable, Codable {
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

    init(from decoder: Decoder) throws {
        self.init(saved: try decoder.singleValueContainer().decode(String.self))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(saved)
    }
}

/// The dates the Custom Graph covers: one of the shared ranges, or two fixed dates. Saved by its raw value.
enum GraphSpan: String, Codable, CaseIterable, Identifiable {
    case week, month, threeMonths, yearToDate, all, dates

    var id: Self { self }

    var range: ChartRange? { ChartRange(rawValue: rawValue) }

    var shortLabel: String { range?.shortLabel ?? "Dates" }
    var label: String { range?.label ?? "Fixed dates" }
}

/// One completed working set, flattened once so every change of axis redraws without walking the history again.
struct GraphSet: Equatable {
    let date: Date
    /// The workout it was logged in, so per-workout axes can total it.
    let workout: String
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
    /// Seconds on the set clock, rest included. Nil for sets logged without one, such as imports.
    var seconds: Double? = nil

    static func sets(from sessions: [StudySession]) -> [GraphSet] {
        sessions.flatMap { session in
            let weighed = EstimatedMax.estimates(session)
            return session.done.map { set in
                GraphSet(
                    date: session.date, workout: session.workout, key: session.key, lift: session.name,
                    muscle: session.primary, reps: session.timed ? nil : set.reps,
                    load: weighed ? set.load.flatMap { $0 > 0 ? $0 : nil } : nil,
                    moved: weighed ? TotalLifted.tenths(set) * (session.twoDumbbells ? 2 : 1) : 0,
                    estimate: weighed
                        ? ProgramExerciseHistory.estimate(load: set.load, reps: set.reps, rating: set.rating)?.tenthsPounds
                        : nil,
                    seconds: set.seconds.flatMap { $0 > 0 && $0 <= Self.longestSet ? $0 : nil })
            }
        }
    }

    /// Longer than this on the set clock was a break, not a set, so it's left out of Set Duration.
    static let longestSet: Double = 30 * 60

    private static var kept: (revision: Int, sets: [GraphSet])?

    /// The history's sets, flattened once per change of history and shared by the page and the gallery tiles.
    static func sets(in history: StudyHistory) -> [GraphSet] {
        if let kept, kept.revision == history.revision { return kept.sets }
        let sets = sets(from: history.sessions)
        kept = (history.revision, sets)
        return sets
    }
}

/// Everything the lifter picked on the Custom Graph page.
struct GraphSettings: Equatable, Codable {
    var metric = GraphMetric.sets
    var axis = GraphAxis.date
    var grouping = GraphGrouping.none
    var style = GraphStyle.bar
    var filter = GraphFilter.all

    /// The workout metrics that can run along the bottom: any but the one up the side, which would only draw a diagonal.
    static func perWorkoutAxes(for metric: GraphMetric) -> [GraphAxis] {
        GraphAxis.perWorkout.filter { $0.metric != metric }
    }

    /// What's actually drawn: dates along the bottom instead of the metric up the side, and no coloring
    /// for a pie or when it repeats the axis.
    var resolved: GraphSettings {
        var settings = self
        if axis.metric == metric { settings.axis = .date }
        if style == .pie || !GraphGrouping.choices(for: settings.axis).contains(grouping) { settings.grouping = .none }
        return settings
    }
}

/// A whole Custom Graph: what it shows and over which dates.
struct GraphConfig: Equatable, Codable {
    var settings = GraphSettings()
    var span = GraphSpan.threeMonths
    /// The fixed dates, when `span` is `.dates`. Nil starts three months back, or ends today.
    var from: Date?
    var to: Date?

    /// Whole days through the end of the last one. Nil for all history.
    func interval(today: Date, calendar: Calendar) -> DateInterval? {
        if let range = span.range { return range.interval(today: today, calendar: calendar) }
        let (first, last) = dates(today: today, calendar: calendar)
        let start = calendar.startOfDay(for: min(first, last))
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: max(first, last))) ?? last
        return DateInterval(start: start, end: end)
    }

    /// The fixed dates, filled in where none were picked.
    func dates(today: Date, calendar: Calendar) -> (from: Date, to: Date) {
        (from ?? calendar.date(byAdding: .month, value: -3, to: today) ?? today, to ?? today)
    }

    /// "Last 3 months", or "Sep 2, 2026 – Dec 2, 2026".
    func spanName(today: Date, calendar: Calendar) -> String {
        if let range = span.range { return range.label }
        let (first, last) = dates(today: today, calendar: calendar)
        return "\(first.formatted(date: .abbreviated, time: .omitted)) – \(last.formatted(date: .abbreviated, time: .omitted))"
    }
}

/// A chart the lifter kept. It shows in the gallery just before the Custom Graph tile.
struct SavedGraph: Equatable, Codable, Identifiable {
    var id = UUID()
    var name: String
    var config: GraphConfig
    /// Starred charts show under Favorites instead of with the other charts. Optional, so charts saved
    /// before favorites decode as not starred.
    var favorite: Bool?

    var isFavorite: Bool { favorite == true }
}

/// Where the Custom Graph keeps its picks and saved charts.
enum CustomGraphStore {
    /// The unsaved graph the tile opens on, as the lifter last left it.
    static let scratchKey = "data.customGraph.scratch"
    static let savedKey = "data.customGraph.saved"

    static func scratch(_ data: Data) -> GraphConfig {
        (try? JSONDecoder().decode(GraphConfig.self, from: data)) ?? GraphConfig()
    }

    static func saved(_ data: Data) -> [SavedGraph] {
        (try? JSONDecoder().decode([SavedGraph].self, from: data)) ?? []
    }

    static func encode(_ value: some Encodable) -> Data {
        (try? JSONEncoder().encode(value)) ?? Data()
    }

    /// Keeps the graph as a new saved chart and clears the unsaved one, so Custom Graph starts blank next
    /// time. The same graph can be saved more than once. Returns the new chart's id.
    static func save(_ config: GraphConfig, named name: String, saved: inout Data, scratch: inout Data) -> UUID {
        let graph = SavedGraph(name: name, config: config)
        saved = encode(Self.saved(saved) + [graph])
        scratch = encode(GraphConfig())
        return graph.id
    }

    /// Stars or unstars a saved chart.
    static func toggleFavorite(_ id: UUID, in saved: inout Data) {
        var all = Self.saved(saved)
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].favorite = all[index].isFavorite ? nil : true
        saved = encode(all)
    }
}

/// The Custom Graph's points, built from flattened sets.
struct CustomGraph: Equatable {
    /// One value at one place along the bottom, in one colored series.
    struct Point: Identifiable, Equatable {
        /// The bucket's first day, for a date axis.
        var date: Date?
        /// The number along the bottom, raw: reps, a set weight, or a workout's metric.
        var number: Double?
        /// The name along the bottom, for weekdays, lifts and muscles.
        var name: String?
        /// The workout a per-workout point stands for.
        var workout: String?
        /// The colored series, or "" without coloring.
        let group: String
        /// Raw: a count, or tenths of a pound for weight metrics.
        let value: Double

        var id: String {
            "\(date?.timeIntervalSinceReferenceDate ?? number ?? 0)|\(name ?? "")|\(workout ?? "")|\(group)"
        }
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
    /// Sets left out, one line each, such as "Top 6 exercises colored."
    let notes: [String]
    let unit: WeightUnit

    var isEmpty: Bool { points.isEmpty }

    init(sets all: [GraphSet], settings requested: GraphSettings, interval: DateInterval?,
         unit: WeightUnit, calendar: Calendar) {
        let settings = requested.resolved
        self.settings = settings
        self.unit = unit
        let metric = settings.metric
        let axis = settings.axis

        let sets = all.filter { set in
            if let interval, !interval.contains(set.date) || set.date == interval.end { return false }
            switch settings.filter {
            case .all: break
            case .muscle(let muscle): if set.muscle != muscle { return false }
            case .lift(let key): if set.key != key { return false }
            }
            guard metric.counts(set), axis.metric?.counts(set) ?? true else { return false }
            switch axis {
            case .reps: return set.reps != nil
            case .weight: return set.load != nil
            case .muscle: return set.muscle != nil
            default: return true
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
            Dictionary(grouping: sets, by: key).map { ($0.key, metric.value($0.value)) }
                .sorted { ($0.1, $1.0) > ($1.1, $0.0) }.prefix(limit).map(\.0)
        }
        let groups = settings.grouping == .none ? [""] : largest(groupName, limit: Self.groupLimit)
        if settings.grouping != .none, Set(sets.map(groupName)).count > groups.count {
            notes.append("Top \(groups.count) \(settings.grouping == .lift ? "exercises" : "muscles") colored.")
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
                notes.append("Top \(names.count) \(axis == .lift ? "exercises" : "muscles") shown.")
            }
        }
        self.names = names
        self.notes = notes

        let keptGroups = Set(groups)
        let keptNames = Set(names)
        struct Spot: Hashable { var date: Date?; var number: Double?; var name: String?; var workout: String?; var group: String }
        var buckets: [Spot: [GraphSet]] = [:]
        for set in sets {
            let group = groupName(set)
            guard keptGroups.contains(group) else { continue }
            var spot = Spot(group: group)
            switch axis {
            case .date: spot.date = calendar.dateInterval(of: bucket, for: set.date)?.start ?? set.date
            case .reps: spot.number = Double(set.reps ?? 0)
            case .weight:
                // Rounded to a plate step in the lifter's unit, then kept raw like every weight.
                let shown = (unit.value(fromTenthsPounds: set.load ?? 0) / step).rounded() * step
                spot.number = Double(unit.tenthsPounds(from: shown))
            case .weekday, .lift, .muscle:
                let name = nameKey(set)
                guard keptNames.contains(name) else { continue }
                spot.name = name
            default:
                // Per-workout axes place the point once the workout's sets are all in.
                spot.workout = set.workout
            }
            buckets[spot, default: []].append(set)
        }
        points = buckets.map { spot, sets in
            var point = Point(date: spot.date, number: spot.number, name: spot.name, workout: spot.workout,
                              group: spot.group, value: metric.value(sets))
            if let along = axis.metric { point.number = along.value(sets) }
            return point
        }
        .filter { $0.value > 0 }
        .sorted { a, b in
            let order = { (point: Point) in names.firstIndex(of: point.name ?? "") ?? 0 }
            return (a.date ?? .distantPast, a.number ?? 0, order(a), groups.firstIndex(of: a.group) ?? 0, a.workout ?? "")
                < (b.date ?? .distantPast, b.number ?? 0, order(b), groups.firstIndex(of: b.group) ?? 0, b.workout ?? "")
        }
    }

    /// A raw value up the side in the units the graph shows.
    func shown(_ raw: Double) -> Double { settings.metric.shown(raw, unit: unit) }

    /// A raw number along the bottom in the units the graph shows.
    func shownAlong(_ raw: Double) -> Double {
        if let metric = settings.axis.metric { return metric.shown(raw, unit: unit) }
        return settings.axis.isWeight ? unit.value(fromTenthsPounds: Int(raw)) : raw
    }

    /// The place along the bottom as words, for pie slices: "Mon", "Squat", "Oct 6" or "225 lb".
    func label(_ point: Point) -> String {
        if let name = point.name { return name }
        if let date = point.date {
            switch bucket {
            case .month: return date.formatted(.dateTime.month(.abbreviated).year(.twoDigits))
            default: return date.formatted(.dateTime.month(.abbreviated).day())
            }
        }
        let number = shownAlong(point.number ?? 0).studyNumber
        return settings.axis.isWeight ? "\(number) \(unit.symbol)" : number
    }

    /// The pie: each place along the bottom is a slice. Names keep their order, the rest go largest first.
    func pie() -> StudyPie {
        var totals: [String: Double] = [:]
        var order: [String] = names
        for point in points {
            let label = label(point)
            if totals[label] == nil, !names.contains(label) { order.append(label) }
            totals[label, default: 0] += settings.metric.isTime ? point.value / 60 : point.value
        }
        if names.isEmpty { order.sort { totals[$0, default: 0] > totals[$1, default: 0] } }
        let measure: StudyPie.Measure = settings.metric.isWeight ? .weight(unit) : .count
        let slices = order.enumerated().compactMap { index, name -> StudyPie.Slice? in
            guard let total = totals[name], total > 0 else { return nil }
            return StudyPie.Slice(name: name, value: total, text: measure.exact(total), color: index)
        }
        // Named by what it counts, such as "558 sets" in the middle, since the page's heading names the rest.
        return StudyPie(title: settings.metric.label, slices: slices, measure: measure)
    }

    /// "Reps by Week", or "Reps vs Weight Moved" when a workout's metric runs along the bottom.
    var title: String {
        if settings.axis.metric != nil { return "\(settings.metric.label) vs \(settings.axis.label)" }
        let along: String
        switch settings.axis {
        case .date: along = bucket == .day ? "Day" : bucket == .weekOfYear ? "Week" : "Month"
        default: along = settings.axis.label
        }
        return "\(settings.metric.label) by \(along)"
    }
}
