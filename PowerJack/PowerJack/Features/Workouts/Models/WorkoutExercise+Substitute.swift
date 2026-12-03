//
//  WorkoutExercise+Substitute.swift
//  PowerJack
//
//  One-Time Substitute: when the equipment is busy, the lifter swaps in another exercise
//  for this workout only. `exercise` stays the planned exercise, so next week, Edit Days, Reset
//  Progression and templates never see the swap, and progression counts the work toward the planned exercise.
//

import Foundation
import OSLog

extension WorkoutExercise {
    var substitute: Exercise? { substituteValue }
    /// What the lifter is actually doing: the substitute when there is one, else the planned exercise.
    var shownExercise: Exercise? { substituteValue ?? exercise }

    /// Only before any working set is logged, since the logged sets would mix two exercises.
    var canSubstitute: Bool {
        !locked && status == .active && completedWorkingSets == 0
    }

    /// Swaps `substitute` in for this workout. Sets still to do take its weights from the last time it was done,
    /// or ones suggested from its history (see `StartingWeights`). Reps keep the plan.
    func substitute(with substitute: Exercise) {
        guard canSubstitute, substitute !== exercise else {
            Logger.workoutExercise.warning("Can only substitute an exercise before its working sets are logged.")
            return
        }
        let keepsPlanned = substituteValue == nil
        substituteValue = substitute
        // Never logged in the app (say, only imported): a hypertrophy lift takes weights suggested from its max.
        let neverLogged = Self.lastWeights(of: substitute, type: .working, excluding: self).isEmpty
        let suggested = neverLogged && takesStartingWeights ? StartingWeights.plan(for: substitute, excluding: self) : nil
        for type in [SetType.warmup, .working] {
            let sets = workoutSets.filter { $0.setType == type }
            let weights = suggested.map { type == .warmup ? $0.warmups : [$0.working] }
                ?? Self.lastWeights(of: substitute, type: type, excluding: self)
            // A band substitute shows the bands it last used and no weight; any other shows no band.
            let bands = substitute.usesBands ? Self.lastBands(of: substitute, type: type, excluding: self) : []
            for (index, workoutSet) in sets.enumerated() {
                let weight = weights.isEmpty || substitute.usesBands ? nil : weights[min(index, weights.count - 1)]
                workoutSet.substituteWeight(weight, keepingPlanned: keepsPlanned)
                workoutSet.substituteBand(bands.isEmpty ? nil : bands[min(index, bands.count - 1)], keepingPlanned: keepsPlanned)
            }
        }
        TraceLog.record(.workout, "Substituted \(substitute.traceName) for \(traceDescription)")
    }

    /// Back to the planned exercise, with its planned weights.
    func undoSubstitute() {
        guard canSubstitute, substituteValue != nil else {
            Logger.workoutExercise.warning("Can only undo a substitute before its working sets are logged.")
            return
        }
        substituteValue = nil
        for workoutSet in workoutSets {
            workoutSet.restorePlannedWeight()
            workoutSet.restorePlannedBand()
        }
        TraceLog.record(.workout, "Undid the substitute for \(traceDescription)")
    }

    /// The weights of `exercise`'s most recently logged sets of `type`, done as itself or as a substitute.
    static func lastWeights(of exercise: Exercise, type: SetType, excluding row: WorkoutExercise) -> [Int?] {
        lastLogged(of: exercise, type: type, excluding: row).map(\.weightTenthsPounds)
    }

    /// The bands of a band exercise's most recently logged sets of `type`.
    static func lastBands(of exercise: Exercise, type: SetType, excluding row: WorkoutExercise) -> [UUID?] {
        lastLogged(of: exercise, type: type, excluding: row).map(\.bandID)
    }

    private static func lastLogged(of exercise: Exercise, type: SetType, excluding row: WorkoutExercise) -> [WorkoutSet] {
        let ownRows = (exercise.workoutExercisesValue ?? []).filter { $0.substitute == nil }
        let rows = ownRows + (exercise.substitutedWorkoutExercisesValue ?? [])
        let logged = rows
            .filter { $0 !== row }
            .map { $0.workoutSets.filter { $0.setType == type && $0.status == .complete } }
            .filter { !$0.isEmpty }
        let latest = logged.max { lastLogged($0) < lastLogged($1) }
        return latest ?? []
    }

    private static func lastLogged(_ sets: [WorkoutSet]) -> Date {
        sets.compactMap(\.completedAt).max() ?? .distantPast
    }
}

extension WorkoutSet {
    /// Set of an exercise done as a one-time substitute.
    var isSubstituted: Bool { workoutExerciseValue?.substitute != nil }

    // What progression reads. A substitute's loads aren't comparable to the planned exercise's, so its sets
    // read as the planned exercise done to plan: its planned weight and planned reps. Skipped sets stay skipped.
    var progressionReps: Int? { isSubstituted ? repsPlanned ?? reps : reps }
    // Band sets read their band as a rung (see `BandList.rung`), so plans move a band up like a weight.
    var progressionWeightTenthsPounds: Int? {
        if isSubstituted { return isBandSet ? bandRung(originalPlannedBandID) : originalPlannedWeightTenthsPounds }
        return isBandSet ? bandRung(bandID) : weightTenthsPounds
    }
    var progressionPlannedWeightTenthsPounds: Int? {
        if isSubstituted { return isBandSet ? bandRung(originalPlannedBandID) : originalPlannedWeightTenthsPounds }
        return isBandSet ? bandRung(bandPlannedID) : weightTenthsPlannedPounds
    }
    private var isBandSet: Bool { workoutExerciseValue?.exercise?.usesBands == true }
}
