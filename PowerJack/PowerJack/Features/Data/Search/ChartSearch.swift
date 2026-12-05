import Foundation

/// What the gallery shows for a search: what the search read, an optional direct answer, then the
/// charts that answer it best, those with data first.
struct ChartSearchResults {
    var answer: GalleryCard?
    var generated: SearchGraph?
    var standardScopeNote: String?
    var exerciseFilter: ExerciseListFilter?
    var cards: [GalleryCard] = []
    var note: String?
    var scope: [ScopeChip] = []
    /// Another search to try when no chart has data.
    var suggestion: ChartQuery.Suggestion?

    var isEmpty: Bool { answer == nil && generated == nil && cards.isEmpty }
}

/// Which tiles the Data tab shows. The gallery shows only charts with data. A search shows its best
/// charts first, and lists the ones with no data for it apart. A chart the lifter starred moves to
/// Favorites, so the gallery leaves it out of All charts until it is unstarred. A search still lists it.
struct GalleryLayout {
    let shown: [GalleryCard]
    let filledCount: Int
    let empty: [GalleryCard]

    init(results: ChartSearchResults, searching: Bool, showsAll: Bool, limit: Int,
         favorites: Set<TrainingStudy> = []) {
        let filled = results.cards.filter { card in
            card.result.figure != nil && (searching || !favorites.contains(card.id.study))
        }
        filledCount = filled.count
        shown = searching && !showsAll ? Array(filled.prefix(limit)) : filled
        empty = searching ? results.cards.filter { $0.result.figure == nil } : []
    }
}

/// One thing a search read, such as a lift, a muscle group, a period or a weight. Each offers the
/// searches without it, and a lift also the searches for the other lifts its words could mean.
struct ScopeChip: Identifiable, Equatable {
    struct Choice: Equatable, Hashable {
        let name: String
        let text: String
    }

    let label: String
    let isLift: Bool
    var alternatives: [Choice] = []
    let removed: String
    var id: String { label }
}

extension ChartQuery {
    func scopeChips(unit: WeightUnit) -> [ScopeChip] {
        func capitalized(_ name: String) -> String { name.prefix(1).uppercased() + name.dropFirst() }
        var chips = lifts.map { lift in
            ScopeChip(label: capitalized(lift.name), isLift: true,
                      alternatives: lift.alternatives.filter { $0 != lift.name }.map {
                          .init(name: $0, text: text(replacing: lift.positions, with: $0))
                      },
                      removed: text(replacing: lift.positions, with: nil))
        }
        chips += muscleGroups.map { ScopeChip(label: capitalized($0.name), isLift: false, removed: text(replacing: $0.positions, with: nil)) }
        chips += zip(periods, periodPositions).map { period, positions in
            ScopeChip(label: period.label, isLift: false, removed: text(replacing: positions, with: nil))
        }
        var seen: [[Int]] = []
        for parameter in [StudyParameter.load, .sets, .reps, .sessions, .minutes] {
            guard let value = parameters[parameter], let positions = parameterPositions[parameter],
                  !seen.contains(positions) else { continue }
            seen.append(positions)
            let label: String
            switch parameter {
            case .load: label = ExactSetFilter.loadText(value, unit: unit)
            case .sets: label = parameters[.reps].map { "\(value)×\($0)" } ?? "\(value) sets"
            case .reps: label = ExactSetFilter.repText(value)
            case .sessions: label = "\(value) workouts"
            case .minutes: label = "\(value) min"
            }
            let phrase = exactSetFilter?.isEmpty == false ? exactPhrasePositions(positions) : positions
            chips.append(ScopeChip(label: label, isLift: false, removed: text(replacing: phrase, with: nil)))
        }
        return chips
    }
}

/// Combines local search with the language model's reading of a question.
///
/// Local search answers at once: `ChartQuery` reads the scope, `ChartIndex` ranks charts by
/// meaning, and `ChartAnswer` computes any number asked for. For a question, the model's
/// plan can then move its charts to the front and name a number to compute. It never changes
/// the scope, and when it is unavailable or fails, the local results stay as they are.
enum ChartSearch {
    /// Every chart with its saved controls, for an empty search. A chart the lifter never set up
    /// opens on a lift or muscle that has data.
    static func gallery(history: StudyHistory, saved: SavedStudyViews, interest: ChartInterest = ChartInterest(),
                        cache: ChartResultCache = ChartResultCache()) -> ChartSearchResults {
        ChartSearchResults(cards: TrainingStudy.galleryTiles.map { study in
            card(for: study, history: history, saved: saved, interest: interest, cache: cache)
        })
    }

    /// One chart as the gallery would show it, also for a chart kept off the gallery that a Data home card opens.
    static func card(for study: TrainingStudy, history: StudyHistory, saved: SavedStudyViews, interest: ChartInterest = ChartInterest(),
                     cache: ChartResultCache = ChartResultCache()) -> GalleryCard {
        let options = saved.has(study) ? saved[study]
            : cache.defaultOptions(for: study, in: history, interest: interest)
        return GalleryCard(id: GalleryCardID(study: study, exerciseKeys: []), options: options,
                           result: cache.result(for: study, options: options, in: history))
    }

    static func results(for query: ChartQuery, plan: ChartSearchPlan? = nil, history: StudyHistory,
                        saved: SavedStudyViews, interest: ChartInterest = ChartInterest(),
                        index: ChartIndex = .shared, cache: ChartResultCache = ChartResultCache()) -> ChartSearchResults {
        guard !query.isEmpty else {
            return gallery(history: history, saved: saved, interest: interest, cache: cache)
        }
        let note = note(for: query, history: history)
        // "Did I sleep enough?" has no chart. "Did sleep help my bench?" still shows the bench's charts.
        let unrecorded = UnrecordedMeasure.reason(for: query) != nil
        if unrecorded && !query.hasScope {
            return ChartSearchResults(answer: answer(for: query, plan: plan, history: history),
                                      note: note, scope: query.scopeChips(unit: history.unit))
        }
        // Each chart configured for the search's scope. A chart that can't show the scope has none.
        let reference = query.standardReferenceQuery
        let configurations = Dictionary(uniqueKeysWithValues: TrainingStudy.allCases.map { study in
            (study, reference.options(for: study, saved: saved[study], history: history))
        })
        func rank(_ intent: String) -> [TrainingStudy] {
            // A search made only of scope, such as "arms October", narrows every chart. A single day
            // with nothing else to rank by, as in "what did I do yesterday", leads with its workout log.
            guard let relevant = index.relevant(for: intent, where: { configurations[$0]?.isEmpty == false }) else {
                return TrainingStudy.allCases
            }
            return relevant
        }
        var ranked = unrecorded ? TrainingStudy.allCases : rank(query.intent)
        // Search runs while typing, so a last word that matches nothing may be unfinished: "how lo", "bench prog".
        // Without it, a scoped search shows every chart for its scope. A long word on its own is a real miss.
        if ranked.isEmpty, let last = query.intent.split(separator: " ").last {
            let rest = query.intent.dropLast(last.count).trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty || query.hasScope || last.count < 4 { ranked = rank(rest) }
        }
        let volume: [TrainingStudy] = query.hasSingleMuscleSubject && query.intent == "volume"
            ? [.muscleVolume, .weeklySets, .totalLifted] : []
        let generated = unrecorded ? nil : SearchGraph(query, history: history)
        let studies = (volume + (generated?.standardStudies ?? []) + (plan?.studies ?? []) + ranked).uniqued()
        let cards = studies.flatMap { study in
            (configurations[study] ?? []).map { options in
                GalleryCard(id: GalleryCardID(study: study, exerciseKeys: options.exerciseKeys), options: options,
                            result: cache.result(for: study, options: options, in: history),
                            weightMovedMuscle: study == .totalLifted && query.hasSingleMuscleSubject
                                ? query.muscleGroups.first?.name.capitalized : nil)
            }
        }
        // Charts with matching history come first, in ranked order.
        let filled = cards.filter { $0.result.figure != nil }
        let filter = query.periods.isEmpty ? exerciseFilter(for: query) : nil
        let showAnswer = generated?.accompaniesAnswer ?? true
        return ChartSearchResults(
            answer: showAnswer ? answer(for: query, plan: plan, history: history) : nil, generated: generated,
            standardScopeNote: filled.isEmpty ? nil : standardScopeNote(for: query),
            exerciseFilter: filter, cards: filled + cards.filter { $0.result.figure == nil }, note: note,
            scope: query.scopeChips(unit: history.unit), suggestion: filled.isEmpty && generated?.graph.isEmpty != false ? query.suggestion : nil)
    }

    /// The search's lifts or muscles, for the Exercises page. Nil without either.
    private static func exerciseFilter(for query: ChartQuery) -> ExerciseListFilter? {
        guard query.hasScope else { return nil }
        return ExerciseListFilter(name: (query.lifts.isEmpty ? query.muscleGroups : query.lifts)
            .map(\.name).formatted(.list(type: .and)).chartTitleCased,
                                  muscles: Set(query.muscles), keys: Set(query.exerciseKeys))
    }

    /// Short filters answer instantly. Questions are worth a model request.
    static func asksModel(_ query: ChartQuery) -> Bool {
        query.isQuestion && UnrecordedMeasure.reason(for: query) == nil
    }

    private static func standardScopeNote(for query: ChartQuery) -> String? {
        let exact = query.exactSetFilter?.isEmpty == false
        let fixedDates = query.periods.filter { $0.range == nil && $0.interval != nil }
        if !fixedDates.isEmpty {
            let requested = fixedDates.map(\.label).formatted(.list(type: .and))
            let dates = "Standard charts use preset ranges that can extend beyond \(requested)."
            return exact ? dates + " They can also include sets outside the exact filter." : dates
        }
        return exact ? "Standard charts use their displayed settings and can include sets outside the exact filter." : nil
    }

    private static func answer(for query: ChartQuery, plan: ChartSearchPlan?, history: StudyHistory) -> GalleryCard? {
        let result: StudyResult
        var route: DataRoute?
        if let unrecorded = ChartAnswer.unrecorded(query) {
            result = unrecorded
        } else if AnswerMetric.isAsked(by: query),
                  // The model may choose what to count only when the words ask for a number without naming it.
                  let metric = AnswerMetric.named(by: query) ?? plan?.total ?? AnswerMetric(asking: query) {
            guard let filter = query.exactSetFilter, ChartAnswer.canApply(filter, to: metric),
                  !query.mentions(["which exercise", "which lift", "which muscle", "rank exercises", "rank lifts", "rank muscles"])
            else { return nil }
            result = ChartAnswer.result(metric, for: query, history: history)
            if metric.study == nil {
                // A lift's best or latest set opens that lift's page, or the Exercises page for several lifts.
                let keys = query.exerciseKeys
                route = keys.count == 1 ? .lift(keys[0]) : .exercises(exerciseFilter(for: query))
            }
        } else {
            return nil
        }
        var options = StudyOptions()
        options.exerciseKeys = query.exerciseKeys
        options.muscles = query.muscles
        return GalleryCard(id: GalleryCardID(study: result.id, exerciseKeys: options.exerciseKeys, isAnswer: true),
                           options: options, result: result, route: route)
    }

    private static func note(for query: ChartQuery, history: StudyHistory) -> String? {
        if history.sessions.isEmpty && history.workouts.isEmpty {
            return "Your workout log has no workouts yet."
        }
        let unlogged = query.unloggedLifts.isEmpty ? [] : ["No logged sets for \(query.unloggedLifts.formatted(.list(type: .and)))."]
        var notes = unlogged + query.notes
        if query.exactSetFilter == nil, query.parameters.keys.allSatisfy({ $0 == .load || $0 == .reps }) {
            notes.append("For a set-level result, enter one exact weight or rep count, such as 225 lb or 5 reps.")
        }
        return notes.isEmpty ? nil : notes.joined(separator: " ")
    }
}

/// Chart results for one logged history. Refining a search, clearing it, or applying the model's
/// plan then computes only the charts it hasn't shown yet.
final class ChartResultCache {
    private var revision: Int?
    private var entries: [TrainingStudy: [(options: StudyOptions, result: StudyResult)]] = [:]
    private var count = 0
    /// Each chart's automatic choices, worked out once per history and kept while the lifter's
    /// interest ranks the same lifts and muscles first.
    private var defaults: [TrainingStudy: StudyOptions] = [:]
    private var picker: ChartDefaults?
    private var interest: ChartInterest?

    func result(for study: TrainingStudy, options: StudyOptions, in history: StudyHistory) -> StudyResult {
        // New sets, a new day or another unit change every chart. A long session of searches starts over too.
        if revision != history.revision {
            defaults = [:]
            picker = nil
            interest = nil
            entries = [:]
            count = 0
            revision = history.revision
        } else if count > 300 {
            entries = [:]
            count = 0
        }
        if let saved = entries[study]?.first(where: { $0.options == options }) { return saved.result }
        let result = history.result(for: study, options: options)
        entries[study, default: []].append((options, result))
        count += 1
        return result
    }

    /// The options a chart opens with when the lifter saved none: its own, or a lift or muscle that has data.
    func defaultOptions(for study: TrainingStudy, in history: StudyHistory,
                        interest: ChartInterest) -> StudyOptions {
        let plain = result(for: study, options: StudyOptions(), in: history)
        if picker == nil || interest != self.interest {
            let updated = ChartDefaults(history: history, interest: interest)
            if updated.leaders != picker?.leaders { defaults = [:] }
            picker = updated
            self.interest = interest
        }
        if let known = defaults[study] { return known }
        guard let picker else { return StudyOptions() }
        let options = picker.options(for: study, plain: plain)
        defaults[study] = options
        return options
    }
}
