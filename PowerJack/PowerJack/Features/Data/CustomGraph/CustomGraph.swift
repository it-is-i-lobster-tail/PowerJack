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
    case sets, reps, maximumReps, averageReps, weightMoved, heaviest, estimatedMax, setTime, workouts

    var id: Self { self }

    var label: String {
        switch self {
        case .workouts: "Workouts Logged"
        case .sets: "Total Sets"
        case .reps: "Total Reps"
        case .maximumReps: "Most Reps in a Set"
        case .averageReps: "Average Reps per Set"
        case .weightMoved: "Weight Moved"
        case .heaviest: "Heaviest Set"
        case .estimatedMax: "Est. Max"
        case .setTime: "Set Duration"
        }
    }

    /// What the metric means, as its menu subtitle.
    var meaning: String {
        switch self {
        case .workouts: "With a matching set"
        case .sets: "Every completed set"
        case .reps: "Every rep of every set"
        case .maximumReps: "Highest reps in one set"
        case .averageReps: "Mean reps per logged set"
        case .weightMoved: "Weight × reps, added up"
        case .heaviest: "Most weight in one set"
        case .estimatedMax: "Best 1RM from your sets"
        case .setTime: "Minutes from set to set"
        }
    }

    /// The menu icon.
    var symbol: String {
        switch self {
        case .workouts: "calendar"
        case .sets: "square.stack.3d.up"
        case .reps, .maximumReps, .averageReps: "repeat"
        case .weightMoved: "scalemass"
        case .heaviest: "dumbbell"
        case .estimatedMax: "trophy"
        case .setTime: "timer"
        }
    }

    /// Values that add up, so bars of them stack. The others are a best, so their bars stand side by side.
    var adds: Bool { self == .sets || self == .reps || self == .weightMoved }

    /// A period without eligible sets has zero logged activity for totals and no strength or average measurement.
    var countsActivity: Bool { adds || self == .workouts }

    /// Values in tenths of a pound, shown in the lifter's unit.
    var isWeight: Bool { self == .weightMoved || self == .heaviest || self == .estimatedMax }

    /// Values in seconds, shown in minutes.
    var isTime: Bool { self == .setTime }

    /// The unit named beside the axis: the lifter's weight unit, "min", or nothing for counts.
    func axisUnit(_ unit: WeightUnit) -> String { isWeight ? unit.symbol : isTime ? "min" : "" }

    /// Whether a set counts toward this metric: a weight metric needs a weighed set.
    func counts(_ set: GraphSet) -> Bool {
        // A set counts under a muscle it assists only toward sets.
        if set.assists && self != .sets { return false }
        return switch self {
        case .sets, .workouts: true
        case .reps, .maximumReps, .averageReps: set.reps != nil
        case .weightMoved: set.moved > 0
        case .heaviest: set.liftedLoad != nil
        case .estimatedMax: set.estimate != nil
        case .setTime: set.seconds != nil
        }
    }

    /// The metric over some sets, raw: a count, tenths of a pound, or an average in seconds.
    func value(_ sets: [GraphSet]) -> Double {
        switch self {
        case .workouts: return Double(Set(sets.map(\.workout)).count)
        case .sets: return sets.reduce(0) { $0 + $1.setCredit }
        case .reps: return Double(sets.reduce(0) { $0 + ($1.reps ?? 0) })
        case .maximumReps: return Double(sets.compactMap(\.reps).max() ?? 0)
        case .averageReps:
            let reps = sets.compactMap(\.reps)
            return reps.isEmpty ? 0 : Double(reps.reduce(0, +)) / Double(reps.count)
        case .weightMoved: return Double(sets.reduce(0) { $0 + $1.moved })
        case .heaviest: return Double(sets.compactMap(\.liftedLoad).max() ?? 0)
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
    case date, weekday, lift, muscle, reps, weight, eachSetReps
    /// Any metric along the bottom too, one point per workout, so anything can plot against anything.
    case workoutSets, workoutReps, workoutMaximumReps, workoutAverageReps, workoutMoved, workoutHeaviest, workoutMax, workoutSetTime

    var id: Self { self }

    var label: String {
        switch self {
        case .date: "Date"
        case .weekday: "Weekday"
        case .lift: "Exercise"
        case .muscle: "Muscle"
        case .reps: "Reps per Set"
        case .eachSetReps: "Logged Reps"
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
        case .muscle: "By muscle worked"
        case .reps: "Sets grouped by reps"
        case .eachSetReps: "One value per set"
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
        case .reps, .eachSetReps: "number"
        case .weight: "scalemass"
        default: metric?.symbol ?? "chart.xyaxis.line"
        }
    }

    /// The metric each workout's point sits at along the bottom.
    var metric: GraphMetric? {
        switch self {
        case .workoutSets: .sets
        case .workoutReps: .reps
        case .workoutMaximumReps: .maximumReps
        case .workoutAverageReps: .averageReps
        case .workoutMoved: .weightMoved
        case .workoutHeaviest: .heaviest
        case .workoutMax: .estimatedMax
        case .workoutSetTime: .setTime
        default: nil
        }
    }

    /// The axes that read each set, then the metrics that read each workout.
    static let perSet: [GraphAxis] = [.date, .weekday, .lift, .muscle, .reps, .weight, .eachSetReps]
    static let perWorkout: [GraphAxis] = [.workoutSets, .workoutReps, .workoutMaximumReps, .workoutAverageReps,
                                          .workoutMoved, .workoutHeaviest, .workoutMax, .workoutSetTime]

    /// Lifts and muscles are names with no order, so they draw as rows sorted by size.
    var isCategory: Bool { self == .lift || self == .muscle }
    /// Plotted as numbers.
    var isNumber: Bool { self == .reps || self == .eachSetReps || self == .weight || metric != nil }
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

/// How the Custom Graph draws.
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

/// Exercises or primary muscles included in the graph. A single choice retains its original storage format.
struct GraphFilter: Hashable, Codable {
    var exercises: Set<String> = []
    var muscles: Set<Muscle> = []

    init(exercises: Set<String> = [], muscles: Set<Muscle> = []) {
        self.exercises = exercises
        self.muscles = muscles
    }

    static let all = GraphFilter()
    static func lift(_ key: String) -> Self { Self(exercises: [key]) }
    static func muscle(_ muscle: Muscle) -> Self { Self(muscles: [muscle]) }

    init(saved: String) {
        let parts = saved.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2 {
            if parts[0] == "lift" { exercises.insert(parts[1]) }
            if parts[0] == "muscle", let muscle = Muscle(rawValue: parts[1]) { muscles.insert(muscle) }
        }
    }

    func contains(_ set: GraphSet) -> Bool {
        self == .all || (!set.assists && exercises.contains(set.key)) || set.muscle.map(muscles.contains) == true
    }

    private var choices: [String] {
        exercises.sorted().map { "lift:" + $0 } + muscles.map { "muscle:" + $0.rawValue }.sorted()
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let choice = try? container.decode(String.self) {
            self.init(saved: choice)
        } else {
            self.init()
            for choice in try container.decode([String].self) {
                let filter = Self(saved: choice)
                exercises.formUnion(filter.exercises)
                muscles.formUnion(filter.muscles)
            }
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        let choices = choices
        if choices.count < 2 { try container.encode(choices.first ?? "all") }
        else { try container.encode(choices) }
    }
}

enum GraphInterval: String, CaseIterable, Codable {
    case day, week, month

    var component: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        }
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
    /// The exercise's main muscle, or for an assisting copy the muscle it assists.
    var muscle: Muscle?
    /// Nil for holds, whose reps are seconds.
    let reps: Int?
    /// Tenths of a pound. Nil for sets without a weight, such as bodyweight, bands and holds.
    let load: Int?
    /// A recorded load counts as lifted once at least one rep was completed.
    var liftedLoad: Int? { (reps ?? 0) > 0 ? load : nil }
    /// Weight × reps in tenths of a pound, doubled for a pair of dumbbells.
    let moved: Int
    /// Estimated one-rep max in tenths of a pound, when the set allows one.
    let estimate: Int?
    /// Seconds on the set clock, rest included. Nil for sets logged without one, such as imports.
    var seconds: Double? = nil
    /// The muscles the exercise assists, besides its main muscle.
    var assisting: [Muscle] = []
    /// For a copy of the set under a muscle its exercise assists, the exercise's main muscle.
    var assistedFrom: Muscle?
    /// A copy that stands for the set under a muscle it assists. It counts only toward sets.
    var assists: Bool { assistedFrom != nil }
    /// What the set adds to a set count.
    var setCredit: Double { assists ? StudySession.assistingSetCredit : 1 }

    /// The set again under each muscle it assists, so set counts by muscle credit them too.
    var assistingCopies: [GraphSet] {
        assisting.filter { $0 != muscle }.map { assisted in
            var copy = self
            copy.muscle = assisted
            copy.assistedFrom = muscle
            return copy
        }
    }

    /// The logged set a copy stands for.
    var original: GraphSet {
        guard let assistedFrom else { return self }
        var set = self
        set.muscle = assistedFrom
        set.assistedFrom = nil
        return set
    }

    static func sets(from sessions: [StudySession]) -> [GraphSet] {
        // Archived sessions keep their original exercise name. Use the latest name per stable key
        // across all dates so a rename doesn't split one exercise, and same-name exercises stay distinct.
        let latest = Dictionary(sessions.map { ($0.key, $0) }, uniquingKeysWith: { first, second in
            (first.date, first.workout, first.slot) > (second.date, second.workout, second.slot) ? first : second
        })
        let byName = Dictionary(grouping: latest.values, by: \.name)
        var names = latest.mapValues(\.name)
        var taken = Set(names.values)
        for name in byName.keys.sorted() {
            guard let exercises = byName[name], exercises.count > 1 else { continue }
            let byMuscle = Dictionary(grouping: exercises, by: \.primary)
            var index = 1
            for exercise in exercises.sorted(by: { $0.key < $1.key }) {
                let muscle = byMuscle[exercise.primary]?.count == 1 ? exercise.primary?.rawValue.capitalized : nil
                var label = muscle.map { "\(name) (\($0))" } ?? name
                while taken.contains(label) {
                    label = "\(name) (\(index))"
                    index += 1
                }
                taken.insert(label)
                names[exercise.key] = label
            }
        }
        return sessions.flatMap { session in
            let weighed = EstimatedMax.estimates(session)
            return session.done.map { set in
                GraphSet(
                    date: session.date, workout: session.workout, key: session.key, lift: names[session.key] ?? session.name,
                    muscle: session.primary, reps: session.timed ? nil : set.reps,
                    load: weighed ? set.load.flatMap { $0 > 0 ? $0 : nil } : nil,
                    moved: weighed ? TotalLifted.tenths(set) * (session.twoDumbbells ? 2 : 1) : 0,
                    estimate: weighed
                        ? ProgramExerciseHistory.estimate(load: set.load, reps: set.reps, rating: set.rating)?.tenthsPounds
                        : nil,
                    seconds: set.seconds.flatMap { $0 > 0 && $0 <= Self.longestSet ? $0 : nil },
                    assisting: session.assisting ?? [])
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
struct GraphSettings: Hashable, Codable {
    var metric = GraphMetric.sets
    var axis = GraphAxis.date
    var grouping = GraphGrouping.none
    var style = GraphStyle.bar
    var filter = GraphFilter.all
    /// Nil follows the date range automatically, including for previously saved charts.
    var dateInterval: GraphInterval?
    /// Optional so previously saved graph settings continue to decode.
    var setFilter: ExactSetFilter?

    var measureLabel: String { axis == .eachSetReps && metric == .heaviest ? "Set weight" : metric.label }

    /// The graph sorts sets by muscle: split, grouped or filtered by one.
    var byMuscle: Bool { axis == .muscle || grouping == .muscle || !filter.muscles.isEmpty }

    /// Set counts by muscle also credit each muscle a set's exercise assists. Other measures don't.
    var creditsAssistingSets: Bool { byMuscle && (metric == .sets || axis.metric == .sets) }

    static func perSetAxes(for metric: GraphMetric) -> [GraphAxis] {
        GraphAxis.perSet.filter { axis in
            axis != .eachSetReps || metric.isWeight || metric.isTime
        }
    }

    /// The workout metrics that can run along the bottom: any but the one up the side, which would only draw a diagonal.
    static func perWorkoutAxes(for metric: GraphMetric) -> [GraphAxis] {
        metric == .workouts ? [] : GraphAxis.perWorkout.filter { $0.metric != metric }
    }

    /// Pies need mutually exclusive contributions to a total. Each workout can include several lifts or muscles.
    var availableStyles: [GraphStyle] {
        if axis == .eachSetReps || axis.metric != nil { return [.scatter] }
        let allowsPie = metric.adds || (metric == .workouts && (axis == .date || axis == .weekday))
        return GraphStyle.allCases.filter { ($0 != .pie || allowsPie) && ($0 != .line || !axis.isCategory) }
    }

    /// Resolve older saved combinations as well as choices made in the editor.
    var resolved: GraphSettings {
        var settings = self
        if axis.metric != nil && !Self.perWorkoutAxes(for: metric).contains(axis) { settings.axis = .date }
        if axis == .eachSetReps && !Self.perSetAxes(for: metric).contains(axis) { settings.axis = .reps }
        if !settings.availableStyles.contains(style) { settings.style = settings.availableStyles.first ?? .bar }
        if settings.style == .pie || !GraphGrouping.choices(for: settings.axis).contains(grouping) { settings.grouping = .none }
        return settings
    }
}

/// A whole Custom Graph: what it shows and over which dates.
struct GraphConfig: Hashable, Codable {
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
        var format = Date.FormatStyle(date: .abbreviated, time: .omitted)
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        return "\(min(first, last).formatted(format)) – \(max(first, last).formatted(format))"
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
        let id = save(config, named: name, saved: &saved)
        scratch = encode(GraphConfig())
        return id
    }

    /// A search draft belongs to its result, so saving it only updates the gallery.
    static func save(_ config: GraphConfig, named name: String, saved: inout Data) -> UUID {
        let graph = SavedGraph(name: name, config: config)
        saved = encode(Self.saved(saved) + [graph])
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
        var observations = 0
        /// A new line segment begins after a calendar bucket with no measurement.
        var segment = 0
        var partialPeriod = false
        /// A workout point’s date, kept separately from its numeric position.
        var workoutDate: Date?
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
            "\(date?.timeIntervalSinceReferenceDate ?? number ?? 0)|\(name ?? "")|\(workout ?? "")|\(group)|\(value)"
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
    /// Edges of the calendar buckets displayed, including requested periods before or after the recorded sets.
    let dateDomain: ClosedRange<Date>?
    /// Sets left out, one line each, such as "Top 6 exercises colored."
    let notes: [String]
    let categoryTotals: [String: Double]
    var categoryCount: Int { categoryTotals.count }
    let categoryLimitNote: String?
    let measuredValue: Double
    let peakObservations: Int
    let matchingSets: Int
    let scopedSetCount: Int
    let matchingWorkouts: Int
    let unit: WeightUnit
    let calendar: Calendar

    var isEmpty: Bool { points.isEmpty }

    init(sets all: [GraphSet], settings requested: GraphSettings, interval: DateInterval?,
         unit: WeightUnit, calendar: Calendar, today: Date = .now) {
        let settings = requested.resolved
        self.settings = settings
        self.unit = unit
        self.calendar = calendar
        let metric = settings.metric
        let axis = settings.axis

        let candidates = settings.creditsAssistingSets ? all + all.flatMap(\.assistingCopies) : all
        let filter = settings.filter
        // A logged set counts once in the set totals: as itself, or else as its first copy the filter keeps.
        func isLogged(_ set: GraphSet) -> Bool {
            !set.assists || (!filter.contains(set.original)
                && set.assisting.first { $0 != set.assistedFrom && filter.muscles.contains($0) } == set.muscle)
        }
        var scopedCount = 0
        let scoped = candidates.filter { set in
            if let interval, !interval.contains(set.date) || set.date == interval.end { return false }
            guard settings.filter.contains(set) else { return false }
            guard settings.setFilter?.matches(load: set.load, reps: set.reps) != false else { return false }
            if isLogged(set) { scopedCount += 1 }

            switch axis {
            case .reps, .eachSetReps: return set.reps != nil
            case .weight: return set.load != nil
            case .muscle: return set.muscle != nil
            default: return true
            }
        }
        scopedSetCount = scopedCount

        func groupName(_ set: GraphSet) -> String {
            switch settings.grouping {
            case .none: ""
            case .lift: set.lift
            case .muscle: set.muscle?.rawValue.capitalized ?? "Unspecified"
            }
        }
        let sets: [GraphSet]
        if let along = axis.metric {
            // Both measurements belong to the same workout and series. Each gets its own eligible sets.
            struct PairKey: Hashable {
                let workout: String
                let group: String
            }
            let workouts = Dictionary(grouping: scoped) { PairKey(workout: $0.workout, group: groupName($0)) }
            sets = workouts.values.flatMap { rows -> [GraphSet] in
                guard rows.contains(where: along.counts), rows.contains(where: metric.counts) else { return [] }
                return rows.filter { along.counts($0) || metric.counts($0) }
            }
        } else {
            sets = scoped.filter(metric.counts)
        }
        measuredValue = metric.value(sets)
        matchingSets = sets.filter(isLogged).count
        matchingWorkouts = Set(sets.map(\.workout)).count

        // Dates count by day over a month, by week up to about half a year, then by month.
        let todayStart = calendar.startOfDay(for: today)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? today
        let first = interval?.start ?? sets.map(\.date).min() ?? today
        // The input interval has an exclusive end. Retain genuine future-dated records without inventing future zeros.
        let lastObservation = sets.map(\.date).max() ?? first
        let last = interval.map { max(min($0.end, tomorrow).addingTimeInterval(-0.001), lastObservation) } ?? lastObservation
        let days = last.timeIntervalSince(first) / 86_400
        let bucket = settings.dateInterval?.component ?? (days <= 31 ? .day : days <= 190 ? .weekOfYear : Calendar.Component.month)
        self.bucket = bucket
        if axis == .date, !sets.isEmpty, first <= last,
           let start = calendar.dateInterval(of: bucket, for: first)?.start,
           let end = calendar.dateInterval(of: bucket, for: last)?.end {
            dateDomain = start...end
        } else {
            dateDomain = nil
        }
        let weekdays = calendar.shortWeekdaySymbols
        func muscleName(_ muscle: Muscle?) -> String { muscle?.rawValue.capitalized ?? "" }
        var notes: [String] = []
        if settings.byMuscle {
            notes.append(settings.creditsAssistingSets
                ? "Sets count for each exercise’s primary muscle, and half for each muscle it assists."
                : "Sets are assigned to each exercise’s primary muscle.")
        }
        if metric == .workouts { notes.append("A workout counts once if it has a matching completed working set, even while in progress.") }
        if lastObservation >= tomorrow, !sets.isEmpty { notes.append("Includes future-dated working sets.") }
        let groupTotals = settings.grouping == .none ? [:] : Dictionary(grouping: sets, by: groupName).mapValues(metric.value)
        let rankedGroups = groupTotals.keys.sorted { lhs, rhs in
            (groupTotals[lhs, default: 0], rhs) > (groupTotals[rhs, default: 0], lhs)
        }
        let groupNoun = settings.grouping == .lift ? "exercises" : "muscles"
        var groups = settings.grouping == .none ? [""] : Array(rankedGroups.prefix(Self.groupLimit))
        var remainder: String?
        if rankedGroups.count > Self.groupLimit {
            if axis.isCategory && metric.adds {
                // Every eligible set contributes to its category even when its series has no dedicated color.
                groups.removeLast()
                let base = "Other \(groupNoun)"
                var label = base
                var suffix = 1
                while groupTotals[label] != nil {
                    label = suffix == 1 ? "\(base) (combined)" : "\(base) (combined \(suffix))"
                    suffix += 1
                }
                remainder = label
                notes.append("The remaining \(rankedGroups.count - groups.count) \(groupNoun) are grouped as “\(label)”.")
                groups.append(label)
            } else {
                notes.append("Top \(groups.count) \(groupNoun) colored.")
            }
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
        let totals = axis.isCategory ? Dictionary(grouping: sets, by: nameKey).mapValues(metric.value) : [:]
        categoryTotals = totals
        let limitNote: String?
        if axis == .weekday {
            names = (0..<7).map { weekdays[(calendar.firstWeekday - 1 + $0) % 7] }
            limitNote = nil
        } else if axis.isCategory {
            // The pie computes its own smaller slices and needs every category for the denominator.
            let ordered = totals.keys.sorted { lhs, rhs in
                (totals[lhs, default: 0], rhs) > (totals[rhs, default: 0], lhs)
            }
            names = settings.style == .pie ? ordered : Array(ordered.prefix(Self.categoryLimit))
            limitNote = names.count < totals.count
                ? "Top \(names.count) of \(totals.count) \(axis == .lift ? "exercises" : "muscles") shown." : nil
        } else {
            limitNote = nil
        }
        categoryLimitNote = limitNote
        if let limitNote { notes.append(limitNote) }
        self.names = names

        let keptGroups = Set(groups)
        let keptNames = Set(names)
        struct Spot: Hashable {
            var date: Date?
            var number: Double?
            var name: String?
            var workout: String?
            let group: String
            var observedValue: Double?
        }
        var buckets: [Spot: [GraphSet]] = [:]
        for set in sets {
            let name = groupName(set)
            guard let group = keptGroups.contains(name) ? name : remainder else { continue }
            var spot = Spot(group: group)
            switch axis {
            case .date: spot.date = calendar.dateInterval(of: bucket, for: set.date)?.start ?? set.date
            case .reps, .eachSetReps:
                spot.number = Double(set.reps ?? 0)
                if axis == .eachSetReps { spot.observedValue = metric.value([set]) }
            case .weight:
                spot.number = set.load.map(Double.init)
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
        // A zero is meaningful only for a logged count or total. Keep measurements like max strength absent.
        // Long explicit daily ranges retain their exact observations and spacing without materializing years of blanks.
        if metric.countsActivity, let domain = dateDomain {
            let limit = StudyAxisPlan.maximumMarks / max(groups.count, 1)
            var dates: [Date] = []
            var date = domain.lowerBound
            let fillEnd = min(domain.upperBound, tomorrow)
            while date < fillEnd, dates.count <= limit {
                dates.append(date)
                guard let next = calendar.date(byAdding: bucket, value: 1, to: date), next > date else { break }
                date = next
            }
            if date >= fillEnd, dates.count <= limit {
                for date in dates {
                    for group in groups {
                        let spot = Spot(date: date, group: group)
                        if buckets[spot] == nil { buckets[spot] = [] }
                    }
                }
            } else {
                notes.append("Only periods with logged sets are plotted across this range.")
            }
        }
        self.notes = notes
        peakObservations = buckets.values.map(\.count).max() ?? 0
        var points = buckets.map { spot, sets in
            var point = Point(observations: sets.count, workoutDate: spot.workout == nil ? nil : sets.first?.date,
                              date: spot.date, number: spot.number, name: spot.name, workout: spot.workout,
                              group: spot.group, value: spot.observedValue ?? metric.value(sets))
            if let along = axis.metric { point.number = along.value(sets) }
            return point
        }
        .sorted { a, b in
            let order = { (point: Point) in names.firstIndex(of: point.name ?? "") ?? 0 }
            return (a.date ?? .distantPast, a.number ?? 0, order(a), groups.firstIndex(of: a.group) ?? 0, a.workout ?? "", a.value)
                < (b.date ?? .distantPast, b.number ?? 0, order(b), groups.firstIndex(of: b.group) ?? 0, b.workout ?? "", b.value)
        }
        if axis == .date {
            var previous: [String: (end: Date, segment: Int)] = [:]
            for index in points.indices {
                let point = points[index]
                guard let date = point.date, let period = calendar.dateInterval(of: bucket, for: date) else { continue }
                let prior = previous[point.group]
                let segment = prior.map { $0.end == date ? $0.segment : $0.segment + 1 } ?? 0
                points[index].segment = segment
                points[index].partialPeriod = (period.start <= todayStart && period.end > todayStart) || (interval.map {
                    period.start < $0.start || period.end > $0.end
                } ?? false)
                previous[point.group] = (period.end, segment)
            }
        }
        self.points = points
    }

    /// A raw value up the side in the units the graph shows.
    func shown(_ raw: Double) -> Double { settings.metric.shown(raw, unit: unit) }

    /// A raw number along the bottom in the units the graph shows.
    func shownAlong(_ raw: Double) -> Double {
        if let metric = settings.axis.metric { return metric.shown(raw, unit: unit) }
        return settings.axis.isWeight ? unit.value(fromTenthsPounds: Int(raw)) : raw
    }

    /// Use the calendar that assigned the bucket, including its time zone and year.
    func periodLabel(_ date: Date) -> String {
        var format = bucket == .month ? Date.FormatStyle().month(.abbreviated).year()
            : Date.FormatStyle(date: .abbreviated, time: .omitted)
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        return (bucket == .weekOfYear ? "Week of " : "") + date.formatted(format)
    }

    /// The place along the bottom as words, for pie slices and exact values.
    func label(_ point: Point) -> String {
        if let name = point.name { return name }
        if let date = point.date { return periodLabel(date) }
        let value = shownAlong(point.number ?? 0)
        // The store keeps tenths of a pound. Two kg decimals distinguish neighboring logged loads.
        let number = settings.axis.isWeight && unit == .kilograms
            ? value.formatted(.number.precision(.fractionLength(0...2))) : value.studyNumber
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
        if settings.axis == .eachSetReps && settings.metric == .heaviest { return "Set Weight vs Reps" }
        if settings.axis.metric != nil { return "\(settings.metric.label) vs \(settings.axis.label)" }
        let along: String
        switch settings.axis {
        case .date: along = bucket == .day ? "Day" : bucket == .weekOfYear ? "Week" : "Month"
        default: along = settings.axis.label
        }
        return "\(settings.metric.label) by \(along)"
    }
}
