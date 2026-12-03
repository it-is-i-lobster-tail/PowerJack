import Foundation

/// Why an import row starts out skipped. Each is a fact about the rows, never a weak match.
nonisolated enum ImportSkipReason: String, CaseIterable, Sendable {
    case cardio, timed, stretchOrPT, alreadyImported
    /// Skipped by the lifter, with no other reason.
    case chosen

    var label: String {
        switch self {
        case .cardio: "Skip (cardio)"
        case .timed: "Skip (timed, no reps)"
        case .stretchOrPT: "Skip (stretch or PT)"
        case .alreadyImported: "Skip (already imported)"
        case .chosen: "Skip"
        }
    }

    /// What VoiceOver reads for a skipped row.
    var spokenLabel: String {
        switch self {
        case .cardio: "Skipped, cardio"
        case .timed: "Skipped, timed with no reps"
        case .stretchOrPT: "Skipped, stretch or PT"
        case .alreadyImported: "Skipped, already imported"
        case .chosen: "Skipped by you"
        }
    }
}

/// The one starting suggestion an import row opens with.
enum ImportSuggestion {
    case skip(ImportSkipReason)
    case match(Exercise)
    case choices([Exercise])
    case none
}

/// Matches FitNotes exercise names to PowerJack lifts through the shared `ExerciseSearch`.
enum FitNotesMatcher {
    /// A top hit whose name holds every word of the FitNotes name, on the equipment it names,
    /// and scores this far ahead of the next is suggested on its own.
    static let confidentMargin = 0.15
    /// Choices a row offers, and candidates the on-device model may pick among.
    static let choiceCount = 3
    static let modelCandidateCount = 5

    /// Several variations can share a catalog alias, such as RDL.
    private static let catalogAliasIDs: [String: Set<String>] = {
        var ids: [String: Set<String>] = [:]
        for entry in ExerciseCatalog.entries {
            for alias in entry.aliases {
                ids[ExerciseQuery.words(alias).joined(), default: []].insert(entry.id)
            }
        }
        return ids
    }()

    /// The FitNotes category as a muscle hint for search and for a new exercise.
    static func primaryMuscle(for name: String, category: String) -> Muscle? {
        let label = category.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let muscle = Muscle(rawValue: label) { return muscle }
        switch label {
        case "core", "abdominals": return .abs
        case "quadriceps": return .quads
        case "legs", "lower body":
            // FitNotes groups several PowerJack muscles under Legs.
            let words = Set(ExerciseQuery.words(name))
            if words.contains("calf") { return .calves }
            if words.contains("adductor") || words.isSuperset(of: ["hip", "adduction"]) { return .adductors }
            if !words.isDisjoint(with: ["romanian", "hamstring", "nordic"]) || words.isSuperset(of: ["leg", "curl"]) { return .hamstrings }
            if words.contains("glute") || words.isSuperset(of: ["hip", "thrust"]) { return .glutes }
            if !words.isDisjoint(with: ["squat", "lunge"]) || words.isSuperset(of: ["leg", "extension"]) { return .quads }
            return nil
        default: return nil
        }
    }

    /// The exercise with exactly this name (plurals and shorthand read as the search reads them),
    /// or the lift an audited alias names.
    static func direct(_ name: String, among exercises: [Exercise]) -> Exercise? {
        let key = ExerciseCatalog.matchingName(name)
        let exact = exercises.filter { ExerciseCatalog.matchingName($0.exerciseName) == key }
        if exact.count == 1 { return exact.first }
        // The same words read the search's way, so "Sit Ups" is Sit-Up and not Decline Sit-Up.
        if exact.isEmpty {
            let words = ExerciseQuery.words(name)
            let same = exercises.filter { ExerciseQuery.words($0.exerciseName) == words }
            if same.count == 1 { return same.first }
        }
        // FitNotes uses this unqualified name for its one-arm row.
        if key == "dumbbellrow" { return exercises.first { $0.catalogID == "one-arm-dumbbell-row" } }
        guard let ids = catalogAliasIDs[ExerciseQuery.words(name).joined()], ids.count == 1, let id = ids.first else { return nil }
        return exercises.first { $0.catalogID == id }
    }

    /// A reason the rows of one FitNotes name are not a lift to import, read from the rows alone.
    /// `builtIn` keeps names that match a built-in lift, such as Burpees filed under Cardio.
    static func skipReason(name: String, category: String, sets: [FitNotesSet], builtIn: Bool) -> ImportSkipReason? {
        let label = category.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let words = Set(ExerciseQuery.words(name))
        if label == "pt" || !words.isDisjoint(with: ["stretch", "stretching", "mobility", "pt"]) { return .stretchOrPT }
        if builtIn { return nil }
        let hasReps = sets.contains { ($0.reps ?? 0) > 0 }
        if label == "cardio" || (!hasReps && sets.contains { $0.distance != nil }) { return .cardio }
        if !hasReps && sets.contains(where: { $0.seconds != nil || ($0.weight ?? 0) > 0 }) { return .timed }
        return nil
    }

    /// Ranked lifts for a FitNotes name, best first, with the suggestion search alone supports.
    @MainActor
    static func search(_ name: String, category: String, among exercises: [Exercise],
                       index: ExerciseSearch.Index, familiarity: ExerciseFamiliarity) -> (suggestion: ImportSuggestion, ranked: [Exercise], askModel: Bool) {
        let byKey = Dictionary(exercises.map { ($0.searchKey, $0) }, uniquingKeysWith: { first, _ in first })
        let length = byKey.mapValues { ExerciseQuery.words($0.exerciseName).count }
        // Among equal scores the shorter name says less beyond the FitNotes name, so it goes first.
        let hits = index.rank(ExerciseQuery(name), context: .importing(category: primaryMuscle(for: name, category: category)),
                              familiarity: familiarity)
            .sorted { $0.score != $1.score ? $0.score > $1.score : length[$0.key, default: 0] < length[$1.key, default: 0] }
        let ranked = hits.compactMap { byKey[$0.key] }
        if let direct = direct(name, among: exercises) {
            return (.match(direct), [direct] + ranked.filter { $0 != direct }, false)
        }
        guard let top = hits.first, let first = ranked.first else { return (.none, [], false) }
        let second = hits.dropFirst().first
        if top.name == 1 && top.score - (second?.score ?? 0) >= confidentMargin { return (.match(first), ranked, false) }
        // Two lifts that both hold every word, such as Barbell and Dumbbell Romanian Deadlift for
        // "Romanian Deadlift", are the lifter's call. The model only breaks looser ties.
        let ambiguous = top.name == 1 && second?.name == 1
        return (.choices(Array(ranked.prefix(choiceCount))), ranked, !ambiguous)
    }
}

extension FitNotesMatcher {
    /// The starting suggestion for every row of one FitNotes name, checked in order: rows already
    /// saved, an earlier match, an earlier skip, a skip reason, then search. `ranked` feeds the
    /// row's choices and the on-device model.
    @MainActor
    static func review(_ name: String, sets: [FitNotesSet], among exercises: [Exercise],
                       index: ExerciseSearch.Index, familiarity: ExerciseFamiliarity, imported: Set<String>,
                       rememberedMatch: Exercise?, rememberedSkip: ImportSkipReason?) -> (suggestion: ImportSuggestion, ranked: [Exercise], askModel: Bool) {
        let category = sets.first?.category ?? ""
        let found = search(name, category: category, among: exercises, index: index, familiarity: familiarity)
        if !sets.isEmpty, sets.allSatisfy({ imported.contains($0.key) }) { return (.skip(.alreadyImported), found.ranked, false) }
        if let rememberedMatch { return (.match(rememberedMatch), found.ranked, false) }
        if let rememberedSkip { return (.skip(rememberedSkip), found.ranked, false) }
        let builtIn = direct(name, among: exercises)?.catalogID != nil
        if let reason = skipReason(name: name, category: category, sets: sets, builtIn: builtIn) {
            return (.skip(reason), found.ranked, false)
        }
        return found
    }
}

/// Names the lifter skipped in an earlier import, with the reason. Kept on this device only:
/// it is a convenience for the next import, not training data.
enum FitNotesSkips {
    private static let key = "fitNotes.skippedExercises"

    static func load(_ defaults: UserDefaults = .standard) -> [String: ImportSkipReason] {
        let stored = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
        return stored.compactMapValues(ImportSkipReason.init)
    }

    /// Adds this import's skips and forgets names it imported. Already imported rows need no memory.
    static func record(skipped: [String: ImportSkipReason], imported: some Sequence<String>,
                       in defaults: UserDefaults = .standard) {
        var stored = load(defaults)
        for name in imported { stored[name] = nil }
        for (name, reason) in skipped where reason != .alreadyImported { stored[name] = reason }
        defaults.set(stored.mapValues(\.rawValue), forKey: key)
    }
}
