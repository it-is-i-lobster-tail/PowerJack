import Foundation

/// A chart in the gallery. Each has one stable navigation identity, saved by its raw value, so a
/// chart that was removed simply drops out of saved favorites and views.
enum TrainingStudy: Int, CaseIterable, Identifiable {
    // Gallery order. Raw values are saved on device: never reuse a retired one.
    case strength = 7
    case weeklySets = 1
    case records = 8
    case repRanges = 5
    case workouts = 40
    case totalLifted = 41
    case changes = 6
    case muscleVolume = 2
    // Retired: 36 (Bands).

    var id: Self { self }

    /// The chart's plain name.
    var caption: String {
        switch self {
        case .strength: "Strength"
        case .weeklySets: "Weekly Sets"
        case .records: "Records"
        case .repRanges: "Rep Ranges"
        case .workouts: "Workouts"
        case .totalLifted: "Total Lifted"
        case .changes: "Changes"
        case .muscleVolume: "Muscle Volume"
        }
    }

    /// One plain sentence on what the chart shows, over its default range.
    var explanation: String { explanation(each: "week") }

    /// One plain sentence on what the chart shows, counting each `grain`, such as "day".
    func explanation(each grain: String) -> String {
        switch self {
        case .strength: "Your estimated one-rep max for each lift over time, or your best set's reps for lifts without weight."
        case .weeklySets: "Completed working sets each \(grain), counted once for each lift's main muscle."
        case .records: "The heaviest weight you've lifted for each number of reps."
        case .repRanges: "How your working sets split between heavy, moderate and high-rep work."
        case .workouts: "How many workouts you finished each \(grain)."
        case .totalLifted: "All the weight you moved in working sets: weight × reps, added up."
        case .changes: "How many more or fewer reps each lift got than in the period before."
        case .muscleVolume: "How your reps, sets and weight lifted split between muscles."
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
struct StudyPie: Equatable {
    struct Slice: Equatable {
        let name: String
        let value: Double
        /// The amount as the table shows it, such as "1,240" or "38,500 lb".
        let text: String
        /// The palette position, the same for a muscle in every pie. Nil for "Other".
        let color: Int?
    }

    let title: String
    /// Largest first. The table lists every slice.
    let slices: [Slice]
    /// The whole amount, short enough for the middle of the donut, such as "86K lb".
    let totalText: String

    var total: Double { slices.reduce(0) { $0 + $1.value } }

    func share(_ slice: Slice) -> Double { total > 0 ? slice.value / total : 0 }

    /// A share in whole percent, such as "34%".
    static func percent(_ share: Double) -> String { share.formatted(.percent.precision(.fractionLength(0))) }

    /// The pie itself folds slices under 3% into one "Other" slice, when there are at least two of them.
    var drawn: [Slice] {
        let small = slices.filter { share($0) < 0.03 }
        guard small.count > 1 else { return slices }
        let other = small.reduce(0) { $0 + $1.value }
        return slices.filter { share($0) >= 0.03 } + [Slice(name: "Other", value: other, text: "", color: nil)]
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
    var readingFigure: StudyFigure?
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
    /// Rep Ranges' rows, drawn as split bars rather than a generic bar chart.
    var repRangeRows: [RepRangeRow] = []

    /// Rep Ranges draws its own split bars instead of the generic bar chart.
    var usesRepRangeBars: Bool { id == .repRanges && !repRangeRows.isEmpty }
    var displayTitle: String { title?.full ?? id.caption }
    /// What the chart shows, naming the buckets its bars count, such as "each day" over a short range.
    var explanation: String { timeline.map { id.explanation(each: $0.noun.lowercased()) } ?? id.explanation }
    var galleryCaption: String { title?.caption ?? id.genericName }
    var galleryAccessibilityLabel: String { title?.full ?? id.genericName }
    /// The gallery shows each chart under one fixed name, whatever lift or dates it shows.
    func galleryName(fixed: Bool) -> String { fixed ? id.genericName : galleryCaption }
    func galleryAccessibilityName(fixed: Bool) -> String { fixed ? id.genericName : galleryAccessibilityLabel }
}

extension Double {
    var studyNumber: String { formatted(.number.precision(.fractionLength(0...1))) }
}
