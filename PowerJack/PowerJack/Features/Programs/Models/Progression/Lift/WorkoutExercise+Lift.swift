//
//  WorkoutExercise+Lift.swift
//  PowerJack
//
//  What `LiftPlanner` wrote on a slot: its kind, a strength lift's one-rep max, and the lifter confirming
//  that max the first time a program reaches the lift.
//

import Foundation

extension WorkoutExercise {
    /// Progression codes `LiftPlanner` writes.
    enum LiftCode {
        static let prefix = "lift."
        /// A strength lift planned from a max the lifter already confirmed in this program.
        static let strength = "lift.strength"
        /// A strength lift waiting for the lifter to confirm its max.
        static let ask = "lift.strength.ask"
        /// A strength lift with no max: the lifter works up to the weight.
        static let feel = "lift.strength.feel"
        static let strengthDeload = "lift.strength.deload"
        static let focus = "lift.focus"
        static let other = "lift.other"
        static let deloadSuffix = ".deload"
    }

    /// The job `LiftPlanner` gave this slot, or nil when another planner wrote it.
    var liftKind: LiftKind? {
        guard let code = progressionCode, code.hasPrefix(LiftCode.prefix) else { return nil }
        if code.hasPrefix(LiftCode.strength) { return .strength }
        if code.hasPrefix(LiftCode.focus) { return .focus }
        return .other
    }

    /// The one-rep max (pounds) a strength lift was planned from. Nil when planned by feel.
    var liftMaxPounds: Double? {
        liftKind == .strength ? powerJackLoadTargetValue : nil
    }

    /// A strength lift's sets in short for under its Working Sets heading, in place of the aim and note above
    /// the sets. Nil for every other lift, and for a one-time substitute, which keeps its aim.
    var liftSchemeText: String? {
        guard liftKind == .strength, substitute == nil else { return nil }
        let day = workoutValue?.programWeekValue?.programValue.map { LiftPlanner.position(of: programWeek, in: $0) } ?? LiftDay(block: 1, week: 1, deload: false)
        return LiftRules.schemeText(at: day, byFeel: progressionCode == LiftCode.feel)
    }

    /// The first time a program reaches a strength lift, the lifter confirms its max before logging a set.
    var needsLiftMaxConfirmation: Bool {
        progressionCode == LiftCode.ask && !hasLoggedSets && !isFinished
    }

    /// Whether the lifter settled this lift's max in this slot: confirmed, chose to work up by feel, or
    /// logged sets without the question.
    var settledLiftMax: Bool {
        switch progressionCode {
        case LiftCode.strength, LiftCode.feel: return true
        case LiftCode.ask: return hasLoggedSets
        default: return false
        }
    }

    /// The lifter confirmed `pounds` as this lift's max, or chose "I don't know" (nil). Plans every unlogged set
    /// from it again.
    func confirmLiftMax(pounds: Double?) {
        guard needsLiftMaxConfirmation, let exercise else { return }
        let day = workoutValue?.programWeekValue?.programValue.map { LiftPlanner.position(of: programWeek, in: $0) } ?? LiftDay(block: 1, week: 1, deload: false)
        let plan = LiftPlanner.strengthPlan(maxPounds: pounds, at: day, exercise: exercise)
        setConfirmedLiftPlan(maxPounds: pounds, code: pounds == nil ? LiftCode.feel : LiftCode.strength, note: plan.note)
        let planned = status == .planned
        for (workoutSet, set) in zip(warmupSets, plan.warmups) {
            if planned { workoutSet.weightTenthsPlannedPounds = set.weightTenthsPounds } else { workoutSet.weightTenthsPounds = set.weightTenthsPounds }
        }
        for (workoutSet, set) in zip(workingSets, plan.working) {
            if planned { workoutSet.weightTenthsPlannedPounds = set.weightTenthsPounds } else { workoutSet.weightTenthsPounds = set.weightTenthsPounds }
        }
    }
}
