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
    case repsOverTime = 2
    case bands = 36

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
        case .repsOverTime: "Reps Over Time"
        case .bands: "Bands"
        }
    }

    /// One plain sentence on what the chart shows, over its default range.
    var explanation: String { explanation(each: self == .repsOverTime ? "month" : "week") }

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
        case .repsOverTime: "Total reps each \(grain), by main muscle."
        case .bands: "Which band you used for each set over time, lightest at the bottom."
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
    /// Each logged band set by date, one row per band of the lift's list, lightest at the bottom.
    case bandSets(StudyBandChart)
}

struct StudyBandChart: Equatable {
    struct Point: Equatable {
        var date: Date
        var rank: Int
        var reps: Int?
    }

    /// The lift's bands, lightest first, by rank.
    var bands: [StudyBand]
    var points: [Point]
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
