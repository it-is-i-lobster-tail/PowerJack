//
//  WorkoutExercise+Aim.swift
//  PowerJack
//
//  The reps-left aim shown under an exercise's name, on the iPhone and the watch.
//

import Foundation

extension WorkoutExercise {
    /// The reps to leave on the set that's rated. A slot the planner wrote keeps its own aim. Every other one
    /// (a changed or added exercise, a Build or travel day, an accessory) aims at 2 reps left, what a clean Build
    /// week needs and what Strengthen reads an unwritten slot as, or at least 3 in a lighter week.
    /// Nil outside a program, where effort is rated in words, and for cardio.
    var aimRepsLeft: Int? {
        if let rirTarget { return rirTarget }
        guard let programWeek, !isCardio else { return nil }
        return programWeek.weekKind == .deload ? PowerJackRules.deloadRIR : ProgressionEngine.cleanWeekRepsInReserve
    }

    /// "Aim: 2 reps left on your last set", in the wording that fits the week and the exercise.
    var aimText: String? {
        guard let target = aimRepsLeft else { return nil }
        // A hold's reps left are time left: 2 reps is 0:10.
        let reps = HoldTime.countText(target, timed: isTimed)
        if programWeek?.weekKind == .deload {
            return "Aim: at least \(isTimed ? reps : "\(target) reps") left on every set"
        }
        if target == 0 {
            return "Last set: to failure (optional)"
        }
        // A Strengthen top set carries the aim; its back-offs follow from how it went.
        if strengthRole != nil, topSets > 0 {
            return "Aim: \(reps) left on your top set"
        }
        // Build rates every set the same way, so its aim is for every set, not just the last.
        if templateType == .hypertrophy {
            return "Aim: \(reps) left on every set"
        }
        return "Aim: \(reps) left on your last set"
    }
}
