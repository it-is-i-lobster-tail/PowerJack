//
//  LiftRules.swift
//  PowerJack
//
//  Strength and PowerJack programs: every lift is Strength, Hypertrophy focus or Hypertrophy non focus.
//  Strength lifts run 3 warmups and sets of 5 (and 3) from the lift's one-rep max. Everything else follows
//  Build's rules. See the "Strength and Hypertrophy Progression Redesign" doc.
//

import Foundation

/// The job a lift has in its program week.
enum LiftKind: String {
    /// A strength lift: sets of 5 (and 3) from its one-rep max.
    case strength
    /// Hypertrophy that grows its sets after one clean week.
    case focus
    /// Hypertrophy that grows its sets after two clean weeks in a row.
    case other
}

/// A week's place in its program's blocks.
struct LiftDay: Equatable {
    var block: Int
    var week: Int
    var deload: Bool
}

enum LiftRules {
    static let workingReps = 5
    /// Heavier sets of 3 that even blocks add.
    static let heavyReps = 3
    /// Share of the one-rep max for sets of 5, sets of 3, and a deload week's sets of 5.
    static let workingShare = 0.85
    static let heavyShare = 0.90
    static let deloadShare = 0.70
    /// Even blocks add up to this many sets of 3, so a strength lift never passes 5 working sets.
    static let maxHeavySets = 2
    /// Ramp warmups as shares of the working weight, with their reps.
    static let warmups: [(share: Double, reps: Int)] = [(0.5, 5), (0.7, 3), (0.85, 2)]
    /// Reps the working weight should leave on the last set, and a deload's.
    static let rirTarget = 1
    static let deloadRIRTarget = 3
    /// Hypertrophy deload weeks drop this many sets, keeping at least `deloadMinimumSets`.
    static let deloadSetDrop = 2
    static let deloadMinimumSets = 2

    /// A hypertrophy lift's deload sets after a week of `lastSets`: 2 fewer, at least 2, but one stays one
    /// (the planner never writes one set, so the lifter chose it).
    static func deloadHypertrophySets(after lastSets: Int) -> Int {
        lastSets <= 1 ? lastSets : max(deloadMinimumSets, lastSets - deloadSetDrop)
    }

    /// A strength lift's working sets at `day`. Odd blocks add a set of 5 each week, from 3 to 5. Even blocks keep
    /// 3 × 5 and add a set of 3 each week, up to 2. Deloads go back to 3 × 5.
    static func scheme(at day: LiftDay) -> (fives: Int, threes: Int, fiveShare: Double) {
        if day.deload { return (3, 0, deloadShare) }
        let added = max(0, day.week - 1)
        return day.block % 2 == 1 ? (min(3 + added, 5), 0, workingShare) : (3, min(added, maxHeavySets), workingShare)
    }

    /// A strength lift's working sets in short, under its Working Sets heading: "3×5 @ 85% of 1 rep max",
    /// "3×5 @ 85%, 1×3 @ 90% of 1 rep max" or a deload's "3×5 @ 70% of 1 rep max". With no max (`byFeel`),
    /// the reps to leave stand in for the share: "3×5, work up to 1 rep left".
    static func schemeText(at day: LiftDay, byFeel: Bool) -> String {
        let scheme = scheme(at: day)
        if byFeel {
            if day.deload { return "3×\(workingReps), at least \(deloadRIRTarget) reps left" }
            let threes = scheme.threes > 0 ? ", \(scheme.threes)×\(heavyReps)" : ""
            return "\(scheme.fives)×\(workingReps)\(threes), work up to \(rirTarget) rep left"
        }
        func percent(_ share: Double) -> String { "\(Int((share * 100).rounded()))%" }
        let threes = scheme.threes > 0 ? ", \(scheme.threes)×\(heavyReps) @ \(percent(heavyShare))" : ""
        return "\(scheme.fives)×\(workingReps) @ \(percent(scheme.fiveShare))\(threes) of 1 rep max"
    }

    /// Set estimates use reps up to this many; past it the formula overshoots.
    static let maxEstimateReps = 12
    /// History older than this doesn't set a new program's starting max.
    static let historyDays = 84

    /// Epley's one-rep max from a set: weight × (1 + reps / 30).
    static func oneRepMax(pounds: Double, reps: Int) -> Double? {
        guard pounds > 0, reps > 0 else { return nil }
        return pounds * (1 + Double(min(reps, maxEstimateReps)) / 30)
    }

    /// The weight for `reps` from a one-rep max: Epley's formula turned around. One rep is the max itself.
    static func weight(forReps reps: Int, oneRepMax: Double) -> Double {
        reps <= 1 ? oneRepMax : oneRepMax / (1 + Double(reps) / 30)
    }

    /// The new one-rep max from a strength session's working sets, each as weight and reps done.
    /// The reps left on the last set count as reps on it. Every set's estimate is averaged.
    static func oneRepMax(sets: [(pounds: Double, reps: Int)], repsLeftOnLast: Int?) -> Double? {
        let estimates = sets.enumerated().compactMap { index, set in
            oneRepMax(pounds: set.pounds, reps: set.reps + (index == sets.count - 1 ? repsLeftOnLast ?? 0 : 0))
        }
        guard !estimates.isEmpty else { return nil }
        return estimates.reduce(0, +) / Double(estimates.count)
    }
}
