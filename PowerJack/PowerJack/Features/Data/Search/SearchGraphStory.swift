import Foundation

/// A primary answer and up to two follow-up questions supported by the same search.
struct SearchGraphStory {
    struct Panel {
        let heading: String
        let config: GraphConfig
        let graph: CustomGraph
    }

    private(set) var primary: Panel
    private(set) var secondary: Panel?
    private(set) var muscles: [Muscle] = []
    var defaultMuscle: Muscle? { muscles.first }
    private var scopeByMuscle: [Muscle: Scope] = [:]
    private var progressDetail: Panel?

    init(_ query: ChartQuery, primary result: SearchGraph, history: StudyHistory, preservePrimary: Bool = false) {
        primary = Panel(heading: "Your search", config: result.config, graph: result.graph)
        // An explicit comparison, dimension or mark is already a complete visual answer.
        guard !result.graph.isEmpty, !Self.specifiesLayout(query) else { return }
        let scope = Scope(config: result.config, history: history)
        let metric = result.config.settings.metric
        let measured = scope.rows.filter(metric.counts)
        guard measured.count >= 2 else { return }

        switch metric {
        case .sets, .reps, .weightMoved:
            buildVolume(scope, measured: measured, preservePrimary: preservePrimary)
        case .estimatedMax, .heaviest, .maximumReps:
            buildProgress(scope, measured: measured)
        case .workouts:
            let weekdays = Set(measured.map { scope.calendar.component(.weekday, from: $0.date) })
            if Set(measured.map(\.workout)).count >= 3, weekdays.count >= 2,
               result.config.settings.axis == .date {
                secondary = scope.panel("Which weekdays did you train?", metric: .workouts, axis: .weekday)
            }
        case .averageReps, .setTime: break
        }
    }

    func detail(for muscle: Muscle?) -> Panel? {
        guard let selected = muscle ?? defaultMuscle else { return progressDetail }
        guard let scope = scopeByMuscle[selected] else { return nil }
        let metric = scope.config.settings.metric
        let eligible = scope.rows.lazy.filter(metric.counts)
        guard let first = eligible.first else { return nil }
        if eligible.contains(where: { $0.key != first.key }) {
            return scope.panel("Which exercises trained your \(selected.rawValue)?", metric: metric, axis: .lift)
        }
        guard eligible.contains(where: { $0.workout != first.workout }),
              eligible.allSatisfy({ $0.load != nil }), eligible.contains(where: { $0.load != first.load }) else { return nil }
        return scope.panel("Which loads contributed to your \(selected.rawValue) work?", metric: metric, axis: .weight)
    }

    func singleExercise(for muscle: Muscle) -> String? {
        guard let scope = scopeByMuscle[muscle] else { return nil }
        let eligible = scope.rows.lazy.filter(scope.config.settings.metric.counts)
        guard let first = eligible.first, eligible.allSatisfy({ $0.key == first.key }) else { return nil }
        return first.lift
    }

    private mutating func buildVolume(_ scope: Scope, measured: [GraphSet], preservePrimary: Bool) {
        let settings = primary.config.settings
        if preservePrimary, settings.axis.isCategory, settings.grouping == .none {
            let time = scope.panel("When did you train?", metric: settings.metric, axis: .date)
            if time.graph.points.filter({ $0.observations > 0 }).count >= 2 { secondary = time }
            return
        }
        guard settings.grouping == .none, settings.axis == .date || settings.axis == .lift else { return }
        let dates = Set(measured.map { scope.calendar.startOfDay(for: $0.date) })
        let lifts = Set(measured.map(\.key))
        let muscleCount = Set(measured.compactMap(\.muscle)).count
        // Unknown primary muscles would leave a gap between the total and the purported breakdown.
        let canSplitMuscles = settings.filter.exercises.isEmpty && muscleCount >= 2
            && measured.allSatisfy { $0.muscle != nil }
        let category: GraphAxis = canSplitMuscles ? .muscle : .lift
        let metric = settings.metric
        let ranking = category == .muscle
            ? (metric == .sets ? "How were the sets split by muscle?" : "How was the work split by primary muscle?")
            : "Which exercises contributed?"
        if dates.count < 2 {
            if lifts.count >= 2 {
                let split = scope.panel(ranking, metric: metric, axis: category)
                if preservePrimary { secondary = split } else { primary = split }
            }
            return
        }
        // A wide requested interval with clustered data is better explained by the contributors.
        let timeline = settings.axis == .date ? primary : scope.panel("When did you train?", metric: metric, axis: .date)
        let activePeriods = timeline.graph.points.filter { $0.observations > 0 }
        if activePeriods.count < 2, lifts.count >= 2 {
            let split = scope.panel(ranking, metric: metric, axis: category)
            if preservePrimary { secondary = split } else { primary = split }
            return
        }
        primary = Panel(heading: "When did you train?", config: timeline.config, graph: timeline.graph)
        if canSplitMuscles {
            let split = scope.panel(ranking, metric: metric, axis: .muscle)
            secondary = split
            muscles = split.graph.names.compactMap { Muscle(rawValue: $0.lowercased()) }
            let muscleRows = Dictionary(grouping: scope.rows, by: \.muscle)
            for muscle in muscles {
                guard let rows = muscleRows[muscle] else { continue }
                var subset = scope
                subset.rows = rows
                subset.config.settings.filter = .muscle(muscle)
                scopeByMuscle[muscle] = subset
            }
        } else if lifts.count >= 2 {
            secondary = scope.panel(ranking, metric: metric, axis: .lift)
        } else if measured.allSatisfy({ $0.load != nil }), Set(measured.compactMap(\.load)).count >= 2 {
            secondary = scope.panel("Which loads contributed?", metric: metric, axis: .weight)
        } else if measured.allSatisfy({ $0.reps != nil }), Set(measured.compactMap(\.reps)).count >= 2 {
            secondary = scope.panel("Which rep counts contributed?", metric: metric, axis: .reps)
        }
    }

    private mutating func buildProgress(_ scope: Scope, measured: [GraphSet]) {
        // Combining different exercises can make a changing exercise mix appear to be progress.
        guard primary.config.settings.axis == .date, Set(scope.rows.map(\.key)).count == 1 else { return }
        let days = Dictionary(grouping: measured) { scope.calendar.startOfDay(for: $0.date) }
        guard days.count >= 2 else { return }
        let metric = primary.config.settings.metric
        primary = Panel(heading: "How did your performance change?", config: primary.config, graph: primary.graph)
        // Count exposure even on days with no usable estimate or recorded load.
        let work = scope.panel("How many working sets did you log?", metric: .sets, axis: .date)
        guard work.graph.points.filter({ $0.observations > 0 }).count >= 2 else { return }
        secondary = work
        guard metric.isWeight else { return }
        let loaded = scope.rows.filter { $0.liftedLoad != nil }
        guard Set(loaded.map(\.workout)).count >= 2, Set(loaded.compactMap(\.load)).count >= 2,
              Set(loaded.compactMap(\.reps)).count >= 2 else { return }
        let scatter = scope.panel("How did your loads vary with reps?", metric: .heaviest, axis: .eachSetReps)
        // Repeated identical sets share one mark; two distinct pairs do not reveal a pattern.
        if scatter.graph.points.count >= 3 { progressDetail = scatter }
    }

    private static func specifiesLayout(_ query: ChartQuery) -> Bool {
        let subjects = query.lifts + query.muscleGroups.filter { $0.name != "all muscles" }
        let omitted = Set(subjects.flatMap(\.positions) + query.periodPositions.flatMap { $0 })
        let words = query.words.indices.filter { !omitted.contains($0) }.map { SearchWords.singular(query.words[$0]) }
        if TrainingStudy.named(in: words) != nil { return true }
        let choices: Set<String> = [
            "bar", "line", "scatter", "pie", "by", "per", "each", "every", "rank", "ranked", "which",
            "daily", "weekly", "monthly", "weekday", "distribution", "versus", "vs", "against", "compare",
            "correlation", "relationship", "grouped", "split", "color", "colored", "trend"
        ]
        return words.contains(where: choices.contains) || query.comparesLifts
            || ["what exercise", "what lift", "what muscle", "over time"].contains {
                words.range(of: $0.split(separator: " ").map(String.init)) != nil
            }
    }

    /// Retaining the requested span and every set predicate makes the panels reproducible in the graph editor.
    private struct Scope {
        var config: GraphConfig
        let interval: DateInterval?
        let today: Date
        let calendar: Calendar
        let unit: WeightUnit
        var rows: [GraphSet]

        init(config: GraphConfig, history: StudyHistory) {
            self.config = config
            today = history.today
            calendar = history.calendar
            unit = history.unit
            let interval = config.interval(today: history.today, calendar: history.calendar)
            self.interval = interval
            let settings = config.settings
            rows = GraphSet.sets(in: history).filter { set in
                settings.filter.contains(set)
                    && (interval.map { set.date >= $0.start && set.date < $0.end } ?? true)
                    && (settings.setFilter?.matches(load: set.load, reps: set.reps) ?? true)
            }
        }

        func panel(_ heading: String, metric: GraphMetric, axis: GraphAxis) -> Panel {
            var config = self.config
            config.settings.metric = metric
            config.settings.axis = axis
            config.settings.grouping = .none
            config.settings.style = axis == .eachSetReps ? .scatter : .bar
            let graph = CustomGraph(sets: rows, settings: config.settings, interval: interval,
                                    unit: unit, calendar: calendar, today: today)
            return Panel(heading: heading, config: config, graph: graph)
        }
    }
}
