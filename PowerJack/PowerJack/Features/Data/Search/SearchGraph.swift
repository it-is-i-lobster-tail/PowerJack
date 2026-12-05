import Foundation

/// A search produces the same editable configuration as Custom Graph. Only the observations
/// matching that configuration are used for the plot, its readout and its values.
struct SearchGraph {
    let config: GraphConfig
    let graph: CustomGraph
    /// The graph explains the single number the question asked for.
    let accompaniesAnswer: Bool
    private let namedStudy: TrainingStudy?

    /// Built-in views of the same observations, before the broader text matches.
    var standardStudies: [TrainingStudy] {
        let related: [TrainingStudy] = switch config.settings.metric {
        case .sets: [.weeklySets, .repRanges]
        case .reps, .averageReps: [.repRanges, .muscleVolume]
        case .estimatedMax, .maximumReps: [.strength]
        case .weightMoved: [.totalLifted, .weeklySets]
        case .heaviest: [.strength]
        case .workouts, .setTime: [.workouts]
        }
        return [namedStudy].compactMap { $0 } + related
    }

    init(config: GraphConfig, graph: CustomGraph) {
        self.config = config
        self.graph = graph
        self.accompaniesAnswer = false
        self.namedStudy = nil
    }

    init?(_ query: ChartQuery, history: StudyHistory) {
        guard !query.isEmpty, query.periods.count <= 1, let exact = query.exactSetFilter,
              query.unloggedLifts.isEmpty, UnrecordedMeasure.reason(for: query) == nil else { return nil }

        // A lift named "Machine Row" or a date containing "week" must not choose a metric or axis.
        let subjects = query.lifts + query.muscleGroups.filter { $0.name != "all muscles" }
        let removed = Set(subjects.flatMap(\.positions) + query.periodPositions.flatMap { $0 }).union(query.exactSetFilterPositions)
        let words = query.words.indices.filter { !removed.contains($0) }.map { SearchWords.singular(query.words[$0]) }
        let intent = GraphIntent(words: words)

        var config = GraphConfig(span: .all)
        if let period = query.periods.first {
            if let range = period.range, let span = GraphSpan(rawValue: range.rawValue) {
                config.span = span
            } else if let interval = period.interval {
                guard interval.duration > 0 else { return nil }
                config.span = .dates
                config.from = interval.start
                config.to = history.calendar.startOfDay(for: interval.end.addingTimeInterval(-1))
            }
        }
        let muscles = query.muscleGroups.filter { $0.name != "all muscles" }.flatMap(\.muscles)
        guard query.exerciseKeys.isEmpty || muscles.isEmpty else { return nil }
        let filter = GraphFilter(exercises: Set(query.exerciseKeys), muscles: Set(muscles))
        let sets = GraphSet.sets(in: history)
        let interval = config.interval(today: history.today, calendar: history.calendar)
        namedStudy = TrainingStudy.named(in: words)
        let parsed: (GraphSettings, Bool)?
        if let namedStudy {
            parsed = (namedStudy.companion(filter: filter), false)
        } else if words.filter({ !["show", "my", "the", "for", "in", "chart"].contains($0) }) == ["record"] {
            parsed = (GraphSettings(metric: .heaviest, axis: .reps, grouping: filter.exercises.count > 1 ? .lift : .none, filter: filter), true)
        } else if Self.isTrainingOverview(words) {
            parsed = (GraphSettings(metric: .sets, axis: .date, filter: filter), false)
        } else {
            parsed = intent.settings(filter: filter, scoped: query.hasScope || !query.periods.isEmpty || !exact.isEmpty,
                                     sets: exact.isEmpty ? sets : sets.filter { exact.matches(load: $0.load, reps: $0.reps) },
                                     sessions: history.sessions, interval: interval,
                                     scalarMetric: AnswerMetric.named(by: query)?.graphMetric)
        }
        guard let (recipe, accompaniesAnswer) = parsed else { return nil }
        var settings = recipe
        settings.setFilter = exact.isEmpty ? nil : exact
        if accompaniesAnswer, !filter.muscles.isEmpty, query.muscleGroups.contains(where: { $0.muscles.count > 1 }) {
            // A scalar for "arms" combines biceps and triceps. Keep that same subject in the trend.
            guard query.muscleGroups.count == 1 else { return nil }
            settings.grouping = .none
            if settings.axis == .date { settings.style = settings.metric.adds ? .bar : .line }
        }
        self.accompaniesAnswer = accompaniesAnswer
        config.settings = settings
        self.config = config
        graph = CustomGraph(sets: sets, settings: settings, interval: interval, unit: history.unit,
                            calendar: history.calendar, today: history.today)
    }

    private static func isTrainingOverview(_ words: [String]) -> Bool {
        let terms = words.filter { !["my", "the", "in", "for", "this", "last", "please", "show", "me", "of", "an"].contains($0) }
        return ["where did training go", "where did workout go", "training overview", "overview training",
                "training summary", "summarize training", "workout overview", "training breakdown",
                "how did training go"].contains(terms.joined(separator: " "))
    }
}

extension TrainingStudy {
    static func named(in words: [String]) -> Self? {
        let name = words.filter { !["show", "my", "the", "for", "in", "chart"].contains($0) }
        return allCases.first { study in
            SearchWords.tokens(study.genericName).map { SearchWords.singular($0) } == name
        }
    }
}

private extension TrainingStudy {
    /// Searching a chart's name keeps its original tile and adds an editable view of the same training.
    func companion(filter: GraphFilter) -> GraphSettings {
        let perLift: GraphGrouping = filter.exercises.count == 1 ? .none : .lift
        var settings: GraphSettings
        switch self {
        case .strength: settings = GraphSettings(metric: .estimatedMax, grouping: perLift, style: .line)
        case .weeklySets: settings = GraphSettings(metric: .sets, grouping: .muscle, dateInterval: .week)
        case .repRanges, .muscleVolume: settings = GraphSettings(metric: .reps, axis: .muscle)
        case .totalLifted: settings = GraphSettings(metric: .weightMoved, axis: .lift)
        case .changes: settings = GraphSettings(metric: .reps, grouping: perLift, dateInterval: .week)
        case .workouts: settings = GraphSettings(metric: .workouts, dateInterval: .week)
        }
        settings.filter = filter
        return settings
    }
}

private extension AnswerMetric {
    /// Only pair a numeric answer with a graph when both count the same kind of working set.
    var graphMetric: GraphMetric? {
        switch self {
        case .workingSets: .sets
        case .totalReps: .reps
        case .maximumReps: .maximumReps
        case .averageReps: .averageReps
        case .volumeLoad: .weightMoved
        case .maximumLoad: .heaviest
        case .peakEstimate: .estimatedMax
        case .latestEstimate, .workoutCount, .workoutMinutes, .averageMinutes, .averageRIR, .lastTrained, .sessionsPerWeek: nil
        }
    }
}

/// Read the dimensions separately from the measurement. "For each exercise show reps" and
/// "reps by exercise" therefore measure exactly the same thing. Unconsumed qualifiers defer to search.
private struct GraphTerms {
    var words: [String]

    func contains(_ phrase: String) -> Bool {
        words.range(of: phrase.split(separator: " ").map(String.init)) != nil
    }

    mutating func take(_ phrases: [String]) -> Bool {
        var found = false
        for phrase in phrases {
            let tokens = phrase.split(separator: " ").map(String.init)
            while let range = words.range(of: tokens) {
                words.removeSubrange(range)
                found = true
            }
        }
        return found
    }
}

private struct GraphLayout {
    var axis: GraphAxis?
    var interval: GraphInterval?
    var grouping: GraphGrouping?
    var style: GraphStyle?
    var trend: Bool

    init?(reading terms: inout GraphTerms) {
        // Strip "day of the week" before looking for a day interval.
        let weekdays = ["day of the week", "day of week", "weekday"]
        if terms.take(["by ", "per ", "each ", "which ", ""].flatMap { prefix in weekdays.map { prefix + $0 } }) {
            axis = .weekday
        }
        for (unit, adjective) in [(GraphInterval.day, "daily"), (.week, "weekly"), (.month, "monthly")] {
            let phrases = ["by ", "per ", "each ", "every "].map { $0 + unit.rawValue }
                + [adjective, unit.rawValue + " to " + unit.rawValue]
            if terms.take(phrases) {
                guard interval == nil else { return nil }
                interval = unit
            }
        }
        trend = terms.take(["over time", "by date", "per date", "trend", "progress", "progression", "change", "changed", "progressed", "improving", "improved"])
            || interval != nil
        // A trend of strength is an estimated-max series, so keep "stronger" as a measure too.
        if terms.contains("stronger") { trend = true }

        for (name, group) in [("exercise", GraphGrouping.lift), ("lift", .lift), ("muscle", .muscle)] {
            let phrases = ["color by ", "colored by ", "split by "].map { $0 + name }
            if terms.take(phrases) {
                guard grouping == nil || grouping == group else { return nil }
                grouping = group
            }
        }
        let categories: [(GraphAxis, [String])] = [
            (.lift, ["exercise", "lift"]), (.muscle, ["muscle"]), (.reps, ["rep count", "rep"]),
            (.weight, ["weight", "load"])
        ]
        for (category, names) in categories {
            if category.isCategory && terms.take(names.map { "rank " + $0 + " by" }) {
                guard axis == nil || axis == category else { return nil }
                axis = category
            }
            let prefixes = category.isCategory
                ? ["for each ", "broken down by ", "grouped by ", "by ", "per ", "each ", "which ", "what ", "rank "]
                : ["broken down by ", "grouped by ", "by ", "per "]
            if terms.take(names.flatMap { name in prefixes.map { $0 + name } }) {
                guard axis == nil || axis == category else { return nil }
                axis = category
            }
        }
        if terms.take(["distribution of rep per set", "rep distribution", "distribution of rep"]) {
            guard axis == nil || axis == .reps else { return nil }
            axis = .reps
        }
        // Time plus a named grouping is meaningful. Two competing horizontal axes are not.
        if trend, let axis, !axis.isCategory { return nil }

        for candidate in GraphStyle.allCases {
            let word = candidate.rawValue
            if terms.take([word + " chart", word + " graph", word + " plot", word]) {
                guard style == nil else { return nil }
                style = candidate
            }
        }
    }
}

private struct GraphIntent {
    let words: [String]

    /// Function words remaining after reading dimensions and measurements. Words such as "without",
    /// "before", "target", "median" and "since" change the data and must never disappear here.
    private static let filler = Set("""
        a all am an and are as at be can chart compare comparison comparing did display do does done during
        for from getting give graph had has have how i in is it its logged many me metric much my of on or
        out please plot rank ranked really show tell the their them they this to training was were what which with you
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    private func measure(_ words: [String], inWorkoutPair: Bool = false) -> (valid: Bool, metric: GraphMetric?) {
        var terms = GraphTerms(words: words)
        if inWorkoutPair {
            _ = terms.take(["in each workout", "in each session", "per workout", "per session", "by workout", "by session"])
        }
        var metrics = Set<GraphMetric>()
        // Longer phrases first so the "rep" of "one rep max", for example, can never select Total Reps.
        let measures: [(GraphMetric, [String])] = [
            (.estimatedMax, ["estimated one rep max", "estimated 1 rep max", "estimated 1rm", "estimated max", "one rep max", "1 rep max", "1rm", "e1rm",
                             "strength estimate", "strength", "stronger"]),
            (.weightMoved, ["total weight moved", "total weight lifted", "weight moved", "weight lifted",
                            "volume load", "total weight", "how much weight did i lift", "tonnage"]),
            (.maximumReps, ["most rep in one set", "most rep in a set", "maximum rep per set", "max rep per set",
                            "maximum rep", "max rep", "most rep", "peak rep", "highest rep", "best rep count"]),
            (.averageReps, ["average repetition per set", "average rep per set", "mean rep per set",
                            "average repetition", "average rep", "mean rep", "repetition per set", "rep per set"]),
            (.setTime, ["average set duration", "mean set duration", "average set time", "set duration", "set time", "set clock"]),
            (.heaviest, ["heaviest set", "maximum load", "max load", "max weight", "maximum weight", "set weight",
                         "heaviest", "heavy", "weight", "load"]),
            (.reps, ["most total rep", "total repetition", "total rep", "repetition", "rep"]),
            (.sets, ["most working set", "most set", "number of working set", "working set", "total set", "set count", "set", "volume"]),
            (.workouts, ["how often", "workout frequency", "training frequency", "frequency", "workout count", "session count"])
        ]
        for (metric, phrases) in measures where terms.take(phrases) { metrics.insert(metric) }
        // "Workout sets" qualifies sets; on its own "workouts" counts distinct workouts.
        if terms.take(["workout", "session"]), metrics.isEmpty || terms.contains("and") || terms.contains("or") {
            metrics.insert(.workouts)
        }
        if metrics.count == 1 { _ = terms.take(["total", "count", "number"]) }
        return (metrics.count <= 1 && terms.words.allSatisfy(Self.filler.contains), metrics.first)
    }

    private func defaultMetric(_ filter: GraphFilter, layout: GraphLayout, sets: [GraphSet],
                               interval: DateInterval?) -> GraphMetric {
        guard !filter.exercises.isEmpty, layout.axis == nil else { return .sets }
        let rows = sets.lazy.filter { set in
            filter.contains(set) && (interval.map { set.date >= $0.start && set.date < $0.end } ?? true)
        }
        if !rows.isEmpty, rows.allSatisfy({ $0.load != nil }), rows.contains(where: { $0.estimate != nil }) {
            return .estimatedMax
        }
        return rows.contains(where: { $0.reps != nil }) ? .reps : .sets
    }

    /// Progress on an unweighted rep-based lift is its best set. Weighted lifts use their estimated max.
    /// Use the exercise's recorded mode so a missing load cannot turn a weighted lift into a bodyweight one.
    private func performanceMetric(for exercises: Set<String>, in sessions: [StudySession]) -> GraphMetric? {
        let matching = sessions.lazy.filter { exercises.contains($0.key) && !$0.done.isEmpty }
        guard !matching.isEmpty else { return nil }
        if matching.allSatisfy({ $0.repsOnly && !$0.usesBands && !$0.timed }) { return .maximumReps }
        return matching.allSatisfy(EstimatedMax.estimates) ? .estimatedMax : nil
    }

    func settings(filter: GraphFilter, scoped: Bool, sets: [GraphSet], sessions: [StudySession],
                  interval: DateInterval?, scalarMetric: GraphMetric?) -> (GraphSettings, Bool)? {
        var terms = GraphTerms(words: words)
        let progress = ["progress", "progression", "progressed", "improved", "improving", "stronger", "strength"]
            .contains(where: terms.contains)
        let explicitEstimate = ["estimate", "estimated", "1rm", "e1rm", "rep max"].contains(where: terms.contains)
        let scalar = ["how many", "how much", "heaviest", "highest", "most", "best", "total", "maximum",
                      "max", "average", "mean", "count", "how often", "rep per set", "repetition per set"].contains(where: terms.contains)
        let asksToPlot = ["plot", "chart", "graph"].contains(where: terms.contains)
        guard let layout = GraphLayout(reading: &terms) else { return nil }
        let inferredGroup: GraphGrouping? = filter.exercises.count > 1 ? .lift : filter.muscles.count > 1 ? .muscle : nil
        var settings = GraphSettings(filter: filter, dateInterval: layout.interval)

        let pairWords = ["vs", "versus", "against", "relate", "related", "correlated", "correlate"]
        let relationship = terms.take(["relationship between", "correlation between", "compare"])
        let divider = terms.words.firstIndex(where: pairWords.contains) ?? (relationship ? terms.words.firstIndex(of: "and") : nil)
        if let divider {
            let left = measure(Array(terms.words[..<divider]), inWorkoutPair: true)
            let right = measure(Array(terms.words.dropFirst(divider + 1)), inWorkoutPair: true)
            guard left.valid, right.valid else { return nil }
            if let lhs = left.metric, let rhs = right.metric {
                guard lhs != rhs, lhs != .workouts, rhs != .workouts, !layout.trend, layout.axis == nil,
                      layout.style == nil || layout.style == .scatter else { return nil }
                if Set([lhs, rhs]) == [.heaviest, .reps],
                   !words.contains(where: { ["workout", "session", "total"].contains($0) }) {
                    settings.metric = .heaviest
                    settings.axis = .eachSetReps
                } else {
                    guard let along = GraphAxis.perWorkout.first(where: { $0.metric == rhs }) else { return nil }
                    settings.metric = lhs
                    settings.axis = along
                }
                settings.style = .scatter
                settings.grouping = layout.grouping ?? inferredGroup ?? .none
                return (settings, false)
            }
            // In "bench vs squat by month" the exercise parser already consumed both compared subjects.
            guard inferredGroup != nil else { return nil }
            terms.words.remove(at: divider)
        }

        let measure = measure(terms.words)
        guard measure.valid else { return nil }
        let asksForLayout = layout.axis != nil || layout.trend || layout.grouping != nil || layout.style != nil || asksToPlot
        let accompaniesAnswer = scalar && !asksForLayout
        guard !accompaniesAnswer || (scalarMetric != nil && scalarMetric == measure.metric),
              measure.metric != nil || asksForLayout || scoped else { return nil }
        // Phrases containing only grammatical filler are not named subjects or measurements.
        if !asksForLayout, measure.metric == nil, !terms.words.allSatisfy({ ["and", "or", "in", "for"].contains($0) }) {
            return nil
        }
        if progress, !explicitEstimate, !filter.exercises.isEmpty, measure.metric == nil || measure.metric == .estimatedMax {
            guard let metric = performanceMetric(for: filter.exercises, in: sessions) else { return nil }
            settings.metric = metric
        } else {
            settings.metric = measure.metric ?? defaultMetric(filter, layout: layout, sets: sets, interval: interval)
        }
        var group = layout.grouping ?? inferredGroup
        if layout.trend, let category = layout.axis {
            let requested: GraphGrouping = category == .muscle ? .muscle : .lift
            guard group == nil || group == requested else { return nil }
            settings.axis = .date
            group = requested
        } else if let axis = layout.axis {
            settings.axis = axis
        } else if layout.style == .pie, inferredGroup != nil {
            settings.axis = inferredGroup == .lift ? .lift : .muscle
            group = nil
        } else {
            let time = accompaniesAnswer || layout.trend || layout.grouping != nil || inferredGroup != nil || !filter.exercises.isEmpty
                || settings.metric == .workouts || layout.style == .line
            settings.axis = time ? .date : .lift
        }
        // A strength trend needs like-for-like lifts. A changing exercise mix can otherwise look like progress.
        if settings.axis == .date, settings.metric == .estimatedMax, filter.exercises.count != 1, group == nil {
            group = .lift
        }
        if let group, GraphGrouping.choices(for: settings.axis).contains(group) {
            settings.grouping = group
        }
        if let style = layout.style {
            guard settings.availableStyles.contains(style), style != .pie || settings.grouping == .none else { return nil }
            settings.style = style
        } else if settings.axis == .date {
            let comparison = inferredGroup != nil && settings.grouping != .none
            settings.style = !comparison && (settings.metric.adds || settings.metric == .workouts) ? .bar : .line
        }
        return (settings, accompaniesAnswer)
    }
}
