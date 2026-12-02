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

    /// A strength lift's next working set, under its Working Sets heading in place of the aim and note above the
    /// sets: "Next, 5 reps at 85% of 1 rep max". It follows the set's typed reps and weight, so it updates as the
    /// lifter changes them. With no max, it says how many reps to leave. Nil once every working set is done, for
    /// every other lift, and for a one-time substitute, which keeps its aim.
    var liftNextSetText: String? {
        guard liftKind == .strength, substitute == nil, let next = workingSets.first(where: { !$0.isDone }) else { return nil }
        let reps = next.reps ?? next.repsPlanned ?? LiftRules.workingReps
        let repsText = reps == 1 ? "1 rep" : "\(reps) reps"
        guard let maxPounds = liftMaxPounds, maxPounds > 0,
              let tenths = next.weightTenthsPounds ?? next.weightTenthsPlannedPounds, tenths > 0 else {
            let deload = programWeek?.weekKind == .deload
            return deload ? "Next, \(repsText), at least \(LiftRules.deloadRIRTarget) reps left" : "Next, \(repsText), work up to \(LiftRules.rirTarget) rep left"
        }
        let percent = Int((Double(tenths) / 10 / maxPounds * 100).rounded())
        return "Next, \(repsText) at \(percent)% of 1 rep max"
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
        exercise.enterMax(pounds: pounds)
        let planned = status == .planned
        for (workoutSet, set) in zip(warmupSets, plan.warmups) {
            if planned { workoutSet.weightTenthsPlannedPounds = set.weightTenthsPounds } else { workoutSet.weightTenthsPounds = set.weightTenthsPounds }
        }
        for (workoutSet, set) in zip(workingSets, plan.working) {
            if planned { workoutSet.weightTenthsPlannedPounds = set.weightTenthsPounds } else { workoutSet.weightTenthsPounds = set.weightTenthsPounds }
        }
    }
}

extension Exercise {
    /// Records `pounds` as the lifter's own max, or forgets it (nil) when they say they don't know. It's the
    /// lift's max until a strength session started after it (see `LiftMax`).
    func enterMax(pounds: Double?, at date: Date = .now) {
        enteredMaxPoundsValue = pounds
        enteredMaxAtValue = pounds == nil ? nil : date
        TraceLog.record(.workout, "Entered max for \(exerciseName): \(pounds.map { "\(Int($0)) lb" } ?? "cleared")")
    }
}
