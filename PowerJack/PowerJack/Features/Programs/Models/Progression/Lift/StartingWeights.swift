//
//  StartingWeights.swift
//  PowerJack
//
//  Suggested weights for a hypertrophy lift the program hasn't run yet: week 1, or an exercise changed, added
//  or substituted mid-program. From the lift's one-rep max (`LiftMax`), the weight for the bottom of its rep
//  range, then 85% of that. Warmups are 50% and 75% of it. With no history, the lifter picks.
//

import Foundation

enum StartingWeights {
    /// Share of the weight for the bottom of the rep range.
    static let workingShare = 0.85
    static let warmupShares = [0.5, 0.75]

    static let estimatedNote = "Estimated from your history. Pick weights that feel good and leave 2–3 reps in the tank."
    static let feelNote = "Pick weights that feel good and leave 2–3 reps in the tank."

    /// Weighted lifts only: bodyweight, bands, holds and cardio have no weight to suggest.
    static func canSuggest(for exercise: Exercise) -> Bool {
        !exercise.repsOnly && !exercise.addsToBodyweight && !exercise.isTimed && !exercise.isCardio
    }

    /// The weight for `reps` from a one-rep max, then 85% of it.
    static func workingPounds(maxPounds: Double, reps: Int) -> Double {
        LiftRules.weight(forReps: reps, oneRepMax: maxPounds) * workingShare
    }

    /// The working weight and warmups (tenths of a pound) on the exercise's load steps. A warmup that
    /// rounds up to the working weight is left empty.
    static func plan(maxPounds: Double, exercise: Exercise) -> (warmups: [Int?], working: Int) {
        let grid = LoadGrid(exercise: exercise)
        var workingKg = workingPounds(maxPounds: maxPounds, reps: exercise.repRange.lowerBound) * WeightUnit.kilogramsPerPound
        if let grid { workingKg = max(grid.nearest(workingKg), grid.minimumKilograms) }
        let working = WeightUnit.tenthsPounds(fromKilograms: workingKg)
        let warmups = warmupShares.map { share -> Int? in
            var kilograms = workingKg * share
            if let grid { kilograms = max(grid.share(kilograms), grid.minimumKilograms) }
            let tenths = WeightUnit.tenthsPounds(fromKilograms: kilograms)
            return tenths < working ? tenths : nil
        }
        return (warmups, working)
    }

    /// The suggestion for `exercise` from its history, or nil when there's none to go on.
    static func plan(for exercise: Exercise, excluding slot: WorkoutExercise?, now: Date = .now) -> (warmups: [Int?], working: Int)? {
        guard canSuggest(for: exercise), let max = LiftMax.current(for: exercise, excluding: slot, now: now) else { return nil }
        return plan(maxPounds: max, exercise: exercise)
    }
}

extension WorkoutExercise {
    /// Strength lifts plan their own weights from their max.
    var takesStartingWeights: Bool {
        liftKind != .strength && strengthRole == nil
    }

    /// Fills this hypertrophy lift's sets still to do with suggested weights, and says where they came from.
    /// With no history it leaves the weights empty and only says how to pick them.
    func suggestStartingWeights(now: Date = .now) {
        guard takesStartingWeights, !isFinished, let exercise, StartingWeights.canSuggest(for: exercise) else { return }
        useStartingWeights(StartingWeights.plan(for: exercise, excluding: self, now: now))
    }

    func useStartingWeights(_ plan: (warmups: [Int?], working: Int)?) {
        if let plan {
            for (workoutSet, weight) in zip(warmupSets, plan.warmups) { workoutSet.suggestWeight(weight) }
            for workoutSet in workingSets { workoutSet.suggestWeight(plan.working) }
        }
        setStartingNote(plan == nil ? StartingWeights.feelNote : StartingWeights.estimatedNote)
    }
}

extension WorkoutSet {
    /// A suggested weight on a set still to do: its plan, or its weight once the workout is going.
    func suggestWeight(_ weightTenthsPounds: Int?) {
        switch status {
        case .planned: weightTenthsPlannedPounds = weightTenthsPounds
        case .active: self.weightTenthsPounds = weightTenthsPounds
        default: break
        }
    }
}
