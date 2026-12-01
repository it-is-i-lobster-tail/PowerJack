import Foundation

/// A number a chart search reads, such as "185 lb", "5 reps" or "50 minutes".
enum StudyParameter: String, Hashable {
    case load, reps, sets, sessions, minutes
}

struct StudyOptions: Equatable, Codable {
    /// Nil shows the chart's own default range.
    var range: ChartRange?
    var muscles: [Muscle] = []
    var exerciseKeys: [String] = []
    var secondExercise: String?
    var transpose = false
    var presentation: StudyPresentation = .original

    /// Keep a search phrase only while its original selection still describes the chart.
    var searchFocus: StudySearchFocus?
    var showsFullSearchTitle: Bool?

    /// Saved under the dates picker's old name.
    enum CodingKeys: String, CodingKey {
        case range = "period"
        case muscles, exerciseKeys, secondExercise, transpose, presentation, searchFocus, showsFullSearchTitle
    }

    var horizontalLift: String { exerciseKeys.first ?? StudyHistory.squat }

    /// The chosen range, or the chart's default when none is chosen or the chart can't show it.
    func range(for study: TrainingStudy) -> ChartRange {
        range.flatMap { study.ranges.contains($0) ? $0 : nil } ?? study.defaultRange
    }

    /// Choosing the chart's default range clears the choice, so the chart keeps following its default.
    mutating func setRange(_ range: ChartRange, for study: TrainingStudy) {
        self.range = range == study.defaultRange ? nil : range
    }

    mutating func selectHorizontalLift(_ keys: [String]) {
        let previous = horizontalLift
        exerciseKeys = keys
        if secondExercise == horizontalLift && previous != horizontalLift {
            secondExercise = previous
        }
    }
}

extension StudyOptions {
    /// Reads every saved version. A range that can't be read falls back to the chart's default
    /// rather than losing the rest of the saved choices.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        range = Self.savedRange(in: container)
        muscles = try container.decodeIfPresent([Muscle].self, forKey: .muscles) ?? []
        exerciseKeys = try container.decodeIfPresent([String].self, forKey: .exerciseKeys) ?? []
        secondExercise = try container.decodeIfPresent(String.self, forKey: .secondExercise)
        transpose = try container.decodeIfPresent(Bool.self, forKey: .transpose) ?? false
        presentation = try container.decodeIfPresent(StudyPresentation.self, forKey: .presentation) ?? .original
        searchFocus = try container.decodeIfPresent(StudySearchFocus.self, forKey: .searchFocus)
        showsFullSearchTitle = try container.decodeIfPresent(Bool.self, forKey: .showsFullSearchTitle)
    }

    private static func savedRange(in container: KeyedDecodingContainer<CodingKeys>) -> ChartRange? {
        if let name = try? container.decode(String.self, forKey: .range) { return ChartRange(rawValue: name) }
        return (try? container.decode(OldPeriod.self, forKey: .range))?.range
    }

    /// The dates older versions saved, such as {"recent":{"_0":"fourWeeks"}}. Spans that still end today
    /// keep their range and this year becomes YTD. Fixed dates in the past fall back to the chart's default.
    private struct OldPeriod: Decodable {
        enum Key: String, CodingKey { case all, recent, year, value = "_0" }
        var range: ChartRange?

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: Key.self)
            if container.contains(.all) {
                range = .all
            } else if let span = try? container.nestedContainer(keyedBy: Key.self, forKey: .recent)
                .decode(String.self, forKey: .value) {
                range = ["fourWeeks": .month, "threeMonths": .threeMonths][span]
            } else if let year = try? container.nestedContainer(keyedBy: Key.self, forKey: .year)
                .decode(Int.self, forKey: .value), year == Calendar.current.component(.year, from: .now) {
                range = .yearToDate
            }
        }
    }

    /// Points the chart at `newKey` wherever it showed one of `oldKeys`, such as after a merge.
    mutating func replaceExercise(_ oldKeys: [String], with newKey: String) {
        exerciseKeys = exerciseKeys.map { oldKeys.contains($0) ? newKey : $0 }.uniqued()
        if let secondExercise, oldKeys.contains(secondExercise) { self.secondExercise = newKey }
    }

    /// Saved chart views and starred charts that showed a merged exercise show its target.
    static func replaceExercise(_ oldKeys: [String], with newKey: String, in defaults: UserDefaults) {
        if let data = defaults.data(forKey: SavedStudyViews.storageKey),
           let updated = try? SavedStudyViews(data: data).replacingExercise(oldKeys, with: newKey) {
            defaults.set(updated, forKey: SavedStudyViews.storageKey)
        }
        if let data = defaults.data(forKey: FavoriteCharts.storageKey),
           let updated = try? FavoriteCharts(data: data).replacingExercise(oldKeys, with: newKey) {
            defaults.set(updated, forKey: FavoriteCharts.storageKey)
        }
    }
}

/// Keep each chart's last applied controls under its stable study ID. An unreadable entry only affects its own card.
struct SavedStudyViews {
    static let storageKey = "data.chartOptions.v1"
    private let entries: [String: Any]

    init(data: Data) {
        entries = data.isEmpty ? [:] : (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    /// True when the lifter saved choices for this chart.
    func has(_ id: TrainingStudy) -> Bool { entries[String(id.rawValue)] != nil }

    subscript(id: TrainingStudy) -> StudyOptions {
        guard let entry = entries[String(id.rawValue)] as? [String: Any],
            let data = try? JSONSerialization.data(withJSONObject: entry),
            let options = try? JSONDecoder().decode(StudyOptions.self, from: data)
        else { return StudyOptions() }
        return options
    }

    /// Nil when no saved view showed one of `oldKeys`.
    func replacingExercise(_ oldKeys: [String], with newKey: String) throws -> Data? {
        var data: Data?
        var views = self
        for id in TrainingStudy.allCases where entries[String(id.rawValue)] != nil {
            var options = views[id]
            let before = options
            options.replaceExercise(oldKeys, with: newKey)
            guard options != before else { continue }
            let saved = try views.saving(options, for: id)
            views = SavedStudyViews(data: saved)
            data = saved
        }
        return data
    }

    func saving(_ options: StudyOptions, for id: TrainingStudy) throws -> Data {
        var updated = entries
        let key = String(id.rawValue)
        if options == StudyOptions() {
            updated.removeValue(forKey: key)
        } else {
            updated[key] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(options))
        }
        return try JSONSerialization.data(withJSONObject: updated)
    }
}

extension TrainingStudy {
    /// Charts that can show one muscle or a group of muscles.
    var hasMuscleFocus: Bool {
        switch self {
        case .strength, .weeklySets, .repRanges, .totalLifted, .changes, .repsOverTime: true
        case .records, .workouts, .bands: false
        }
    }

    /// Charts that show several lifts at once.
    var multipleExercises: Bool {
        switch self {
        case .strength, .repRanges, .totalLifted, .changes, .repsOverTime: true
        case .weeklySets, .records, .workouts, .bands: false
        }
    }

    var exerciseRole: String { multipleExercises ? "Exercises" : "Exercise" }

    /// The range a chart shows until the lifter picks another.
    var defaultRange: ChartRange {
        switch self {
        case .strength, .records, .bands: .all
        case .weeklySets, .repRanges, .workouts: .threeMonths
        case .totalLifted, .repsOverTime: .yearToDate
        case .changes: .month
        }
    }

    /// Changes compares with the span before, and all history has nothing before it.
    var ranges: [ChartRange] { self == .changes ? ChartRange.allCases.filter { $0 != .all } : ChartRange.allCases }

    var defaultExerciseLabel: String {
        switch self {
        case .strength: "Your most-trained lifts"
        case .records: "Your most-trained lift"
        default: "All matching exercises"
        }
    }
}
