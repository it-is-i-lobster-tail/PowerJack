import Foundation
import SwiftData

enum ExercisePickerMode {
    case add
    case change(Exercise?)
    case substitute(WorkoutExercise)
    /// Picks the exercise an own exercise's history moves into.
    case merge(Exercise)

    var source: Exercise? {
        switch self {
        case .add: nil
        case .change(let exercise): exercise
        case .substitute(let row): row.exercise
        case .merge(let exercise): exercise
        }
    }

    var isSubstitution: Bool {
        if case .substitute = self { return true }
        return false
    }

    /// Only picks from what's there: no adding or editing exercises on the way.
    var picksExisting: Bool {
        switch self {
        case .substitute, .merge: true
        case .add, .change: false
        }
    }

    /// A substitute is usually needed because the equipment is taken, so other equipment ranks first.
    var searchContext: ExerciseSearch.Context {
        guard let source else { return .browse }
        return .replacing(source: source.searchKey, sameEquipment: !isSubstitution)
    }
}

struct ExercisePickerResults {
    /// Best first. With no query: the lifts the lifter trains, then everything else by name,
    /// or when replacing, the source's closest neighbours.
    let matches: [Exercise]
    /// With no query when replacing: everything else by name.
    let others: [Exercise]
    var isEmpty: Bool { matches.isEmpty && others.isEmpty }
    /// A typed search found little, so the on-device model may read it (`ExerciseQueryModel.shouldAsk`).
    let isThin: Bool

    /// `filters` is the model's reading of `query`, when the lifter kept it. Lifts on equipment
    /// that's off in `gym`, unless in `allowedLifts`, are never suggested and rank last otherwise.
    init(exercises: [Exercise], index: ExerciseSearch.Index?, familiarity: ExerciseFamiliarity = .none,
         query: String, filters: ExerciseFilters? = nil, muscles: Set<Muscle>, mode: ExercisePickerMode,
         gym: EquipmentChoice = EquipmentChoice(), allowedLifts: Set<String> = []) {
        let source = mode.source
        // Archived exercises keep their history but are never offered again.
        let eligible = exercises.filter { exercise in
            exercise !== source && !exercise.isArchived && !exercise.isCardio && (muscles.isEmpty || muscles.contains(exercise.primaryMuscle)
                || !muscles.isDisjoint(with: exercise.secondaryMuscles))
        }
        let off = Set(eligible.filter { exercise in
            !gym.allows(exercise) && !allowedLifts.contains(StrengthLifts.key(for: exercise))
        }.map(\.persistentModelID))
        func isOff(_ exercise: Exercise) -> Bool { off.contains(exercise.persistentModelID) }
        func offLast(_ list: [Exercise]) -> [Exercise] { list.filter { !isOff($0) } + list.filter(isOff) }
        // The muscle filter lists lifts that work a chosen muscle most before those that assist.
        func assists(_ exercise: Exercise) -> Bool {
            !muscles.isEmpty && !muscles.contains(exercise.primaryMuscle)
        }
        let byName = eligible.sorted { left, right in
            if assists(left) != assists(right) { return !assists(left) }
            return left.exerciseName.localizedStandardCompare(right.exerciseName) == .orderedAscending
        }

        let typed = ExerciseQuery(query)
        let searchQuery = filters.map(typed.adding) ?? typed
        guard let index else {
            matches = searchQuery.isEmpty ? offLast(byName) : []
            others = []
            isThin = false
            return
        }
        let byKey = Dictionary(eligible.map { ($0.searchKey, $0) }, uniquingKeysWith: { first, _ in first })
        let found = index.rank(searchQuery, context: mode.searchContext, familiarity: familiarity)
            .filter { byKey[$0.key] != nil }
        isThin = !searchQuery.isEmpty && ExerciseQueryModel.shouldAsk(query, matches: found)
        let ranked = found.compactMap { byKey[$0.key] }
        let filtered = ranked.filter { !assists($0) } + ranked.filter(assists)
        guard searchQuery.isEmpty else {
            matches = offLast(filtered)
            others = []
            return
        }
        if source == nil {
            let shown = Set(filtered.map(\.persistentModelID))
            matches = offLast(filtered + byName.filter { !shown.contains($0.persistentModelID) })
            others = []
        } else {
            // A replacement's neighbours are suggestions, so lifts on equipment that's off wait in the full list.
            let suggested = filtered.filter { !isOff($0) }
            let shown = Set(suggested.map(\.persistentModelID))
            matches = suggested
            others = offLast(byName.filter { !shown.contains($0.persistentModelID) })
        }
    }
}
