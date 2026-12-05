import Foundation

/// A chart in the gallery. Each has one stable navigation identity, saved by its raw value, so a
/// chart that was removed simply drops out of saved favorites and views.
enum TrainingStudy: Int, CaseIterable, Identifiable {
    // Gallery order. Raw values are saved on device: never reuse a retired one.
    case strength = 7
    /// Set Volume. Kept under its first name so saved favorites and views still open it.
    case weeklySets = 1
    case records = 8
    case repRanges = 5
    case workouts = 40
    case totalLifted = 41
    case changes = 6
    case muscleVolume = 2
    // Retired: 36 (Bands).

    var id: Self { self }

    /// The charts listed under All charts. Records and Estimated 1RM stay out: the Strength card and the
    /// Exercises tile lead to each lift's page instead, and searches and favorites can still bring them up.
    /// Reps by Muscle (`repRanges`) now shows what Changes and Muscle Volume did, so those two stay out too.
    /// Weight Moved stays out because the Data home's Weight Moved card already opens it.
    static var galleryTiles: [TrainingStudy] {
        allCases.filter { ![.records, .strength, .totalLifted, .changes, .muscleVolume].contains($0) }
    }

    /// The chart's plain name.
    var caption: String {
        switch self {
        case .strength: "Estimated 1RM"
        case .weeklySets: "Set Volume"
        case .records: "Records"
        case .repRanges: "Reps by Muscle"
        case .workouts: "Workout Time"
        case .totalLifted: "Weight Moved"
        case .changes: "Changes"
        case .muscleVolume: "Muscle Volume"
        }
    }

    /// One plain sentence on what the chart shows, over its default range.
    var explanation: String { explanation(each: "week") }

    /// One plain sentence on what the chart shows, counting each `grain`, such as "day".
    func explanation(each grain: String) -> String {
        switch self {
        case .strength: "Whether each lift is getting stronger: the line is your best estimated one-rep max over the last 4 weeks."
        case .weeklySets: "Each muscle's working sets per week on average, counted once for each lift's main muscle."
        case .records: "The heaviest weight you've lifted for each number of reps."
        case .repRanges: "Each muscle's share of your reps, the change from the period before, and how its sets split between rep ranges."
        case .workouts: "How many workouts you finished each \(grain)."
        case .totalLifted: "All the weight you moved in working sets: weight × reps, added up."
        case .changes: "How many more or fewer reps each lift got than in the period before."
        case .muscleVolume: "How your reps split between muscles."
        }
    }
}

struct StudyPoint: Equatable {
    let x: Double
    let y: Double
    init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }
}

struct StudySeries: Equatable {
    enum Style { case line, step, dots, fit, bars }
    let name: String
    var points: [StudyPoint]
    var style: Style = .line
    /// The one lift this series shows, when it is a lift's own graph.
    var exerciseKey: String?
    /// Values are seconds, shown as time such as 0:45: a hold's longest set.
    var seconds = false
    /// A lift panel's all-time best and its change over the range, shown above its graph.
    var best: StudyBest?
}

/// A lift's all-time best, read at a glance, and how its trend moved in the chart's range.
struct StudyBest: Equatable {
    struct Change: Equatable {
        /// Such as "+12 lb · Last 3 months".
        let text: String
        /// Above zero is a gain.
        let delta: Double
    }

    let lift: String
    /// Such as "245 lb".
    let value: String
    /// Such as "Best est. 1RM · 225 × 5 · Mar 3, 26".
    let label: String
    let change: Change?
}

struct StudyBar: Equatable {
    let label: String
    let value: Double
    var group = ""
}

struct StudyTable: Equatable {
    var columns: [String]
    var rows: [[String]]
}

struct StudyCategoryPoint: Equatable {
    let category: String
    let series: String
    let value: Double
}

struct StudyCount: Equatable {
    let label: String
    let made: Int
    let attempts: Int
}

enum StudyFigure: Equatable {
    case traces([StudySeries], dates: Bool)
    case liftPanels([StudySeries])
    case comparison([StudyCategoryPoint], connected: Bool)
    case attempts([StudyCount])
    case bars([StudyBar])
    case matrix(columns: [String], rows: [String], values: [[Double?]])
    case table(StudyTable)
    /// Donut charts, each one total split between muscles, with a table under each. `note` explains a missing pie.
    case pies([StudyPie], note: String?)
}

/// One total, such as reps, split between muscles or muscle groups.
struct StudyPie: Hashable {
    struct Slice: Hashable {
        let name: String
        let value: Double
        /// The amount as the table shows it, such as "1,240" or "38,500 lb".
        let text: String
        /// The palette position, the same for a muscle in every pie. Nil for "Other".
        var color: Int?
        /// This slice split one level down, such as Arms into its muscles or a muscle into its lifts. Empty at the bottom.
        var parts: [Slice] = []
    }

    /// What the values count. Weight values are tenths of a pound.
    enum Measure: Hashable {
        case count
        case weight(WeightUnit)
        /// Seconds, shown as "1h 5m".
        case time

        /// "1,240" or "38,500 lb".
        func exact(_ value: Double) -> String {
            switch self {
            case .count: Int(value).formatted()
            case .weight(let unit): TotalLifted.exact(Int(value), unit)
            case .time: WorkoutTime.text(minutes: value / 60)
            }
        }

        /// Short enough for the middle of the donut: "1,240" or "86K lb".
        func short(_ value: Double) -> String {
            switch self {
            case .count: Int(value).formatted()
            case .weight(let unit): TotalLifted.compact(Int(value), unit)
            case .time: WorkoutTime.text(minutes: value / 60)
            }
        }
    }

    /// Which colors the slices take.
    enum Palette: Hashable {
        /// The shared chart palette: the same muscle, the same color, in every pie.
        case chart
        /// The rep ranges' own colors, matching their bars and legend. Slices keep `RepRangeSplit.ranges` order.
        case repRanges
    }

    let title: String
    /// Largest first. The table lists every slice.
    let slices: [Slice]
    var measure = Measure.count
    var palette = Palette.chart

    /// The whole amount, short enough for the middle of the donut, such as "86K lb".
    var totalText: String { measure.short(total) }

    var total: Double { slices.reduce(0) { $0 + $1.value } }

    func share(_ slice: Slice) -> Double { total > 0 ? slice.value / total : 0 }

    /// A share in whole percent, such as "34%".
    static func percent(_ share: Double) -> String { share.formatted(.percent.precision(.fractionLength(0))) }

    /// The pie itself folds slices under 3% into one "Other" slice, when there are at least two of them.
    /// "Other" splits into the slices it holds.
    var drawn: [Slice] {
        let small = slices.filter { share($0) < 0.03 }
        // Rep ranges are only four, and each keeps its own slice however small.
        guard palette == .chart, small.count > 1 else { return slices }
        let other = small.reduce(0) { $0 + $1.value }
        return slices.filter { share($0) >= 0.03 }
            + [Slice(name: Self.other, value: other, text: measure.exact(other), color: nil, parts: small)]
    }

    static let other = "Other"

    /// The slice of this name, including "Other".
    func slice(named name: String) -> Slice? {
        slices.first { $0.name == name } ?? drawn.first { $0.name == name }
    }

    /// The drawn slice at a turn round the pie, from 0 to 1 clockwise from twelve o'clock.
    func slice(atTurn turn: Double) -> Slice? {
        var end = 0.0
        let drawn = drawn
        return drawn.first { end += share($0); return turn < end } ?? drawn.last
    }

    /// Whether the slice or row shows the pick: the picked slice itself, "Other" holding it, or a row inside a picked "Other".
    func isPicked(_ slice: Slice, by name: String?) -> Bool {
        guard let name else { return false }
        if slice.name == name { return true }
        if slice.name == Self.other { return slice.parts.contains { $0.name == name } }
        return name == Self.other && self.slice(named: name)?.parts.contains(slice) == true
    }

    /// The pie one level into a slice, such as Arms split into biceps, triceps and forearms.
    func drilled(into slice: Slice) -> StudyPie {
        StudyPie(title: title, slices: slice.parts, measure: measure, palette: palette)
    }
}

extension StudyPie {
    /// Sets by rep range, one slice per range that has sets, heaviest first.
    init(title: String, repRanges split: RepRangeSplit) {
        self.init(title: title, slices: RepRangeSplit.ranges.indices.compactMap { index in
            let count = split.counts[index]
            guard count > 0 else { return nil }
            return Slice(name: Self.repRangeName(index), value: Double(count), text: count.formatted(), color: index)
        }, palette: .repRanges)
    }

    /// A rep-range slice's name, such as "6–10 reps".
    static func repRangeName(_ index: Int) -> String { RepRangeSplit.ranges[index].name + " reps" }

    /// The rep range a rep-range slice stands for, by its place in `RepRangeSplit.ranges`.
    static func repRange(named name: String) -> Int? {
        RepRangeSplit.ranges.indices.first { repRangeName($0) == name }
    }
}


struct StudyResult: Identifiable, Equatable {
    let id: TrainingStudy
    var scope: String
    var figure: StudyFigure?
    var xLabel = ""
    var yLabel = ""
    var summary = ""
    var detail: StudyTable?
    var emptyReason = "Log matching working sets to see this chart."
    var alternateBars: [StudyBar] = []
    var question: String?
    var title: StudyTitle?
    var presentation: StudyPresentation = .original
    var horizontalCategories = false
    /// The chosen dates trimmed to the history. Date axes span exactly this. Nil uses the data's own span.
    var xRange: DateInterval?
    /// Set when the categories are calendar buckets, so they plot on a date axis rather than as names.
    var timeline: StudyTimeline?
    /// The gallery tile's big number, such as "315 lb" or "3.2 a week".
    var headline: String?
    /// What the big number is about, such as "Squat · est. max" or "Legs · this week".
    var subject: String?
    /// Reps by Muscle's rows, drawn as split bars rather than a generic bar chart.
    var repRangeRows: [RepRangeRow] = []
    /// Reps by Muscle's donut of reps by muscle group, above its rows.
    var repsPie: StudyPie?
    /// Set Volume's muscles, drawn as bars above its pie.
    var setVolumeRows: [SetVolumeRow] = []
    /// The weeks Set Volume averages over, for its group pages.
    var setVolumeWeeks = 1.0
    var groupsVolumeByExercise = false
    var exerciseVolume: StudyPie? {
        guard groupsVolumeByExercise, case .pies(let pies, _) = figure else { return nil }
        return pies.first
    }
    /// Each muscle group's lifts, for Set Volume's group pages.
    var setVolumeLifts: [String: StudyPie] = [:]

    /// Rep Ranges draws its own split bars instead of the generic bar chart.
    var usesRepRangeBars: Bool { id == .repRanges && !repRangeRows.isEmpty }
    /// Set Volume draws its muscle bars, pie and table together, sharing one focus.
    var usesSetVolume: Bool { id == .weeklySets && !setVolumeRows.isEmpty }
    var displayTitle: String { title?.full ?? id.caption }
    /// What the chart shows, naming the buckets its bars count, such as "each day" over a short range.
    var explanation: String {
        if groupsVolumeByExercise {
            return id == .weeklySets ? "Average working sets per week for each exercise." : "Completed reps for each exercise."
        }
        return timeline.map { id.explanation(each: $0.noun.lowercased()) } ?? id.explanation
    }
    var galleryCaption: String { title?.caption ?? id.genericName }
    var galleryAccessibilityLabel: String { title?.full ?? id.genericName }
    /// The gallery shows each chart under one fixed name, whatever lift or dates it shows.
    func galleryName(fixed: Bool) -> String { fixed ? id.genericName : galleryCaption }
    func galleryAccessibilityName(fixed: Bool) -> String { fixed ? id.genericName : galleryAccessibilityLabel }
}

extension Double {
    var studyNumber: String { formatted(.number.precision(.fractionLength(0...1))) }
}
