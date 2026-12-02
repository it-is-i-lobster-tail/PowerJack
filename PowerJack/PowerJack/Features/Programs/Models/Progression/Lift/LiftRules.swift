//
//  LiftRules.swift
//  PowerJack
//
//  Strength and PowerJack programs: every lift is Strength, Hypertrophy focus or Hypertrophy non focus.
//  Strength lifts run 3 warmups and 3 × 5 at 85% of the lift's one-rep max. Everything else follows
//  Build's rules. See the "Strength and Hypertrophy Progression Redesign" doc.
//

import Foundation

/// The job a lift has in its program week.
enum LiftKind: String {
    /// A strength lift: 3 × 5 from its one-rep max.
    case strength
    /// Hypertrophy that grows its sets after one clean week.
    case focus
    /// Hypertrophy that grows its sets after two clean weeks in a row.
    case other
}

enum LiftRules {
    static let workingSets = 3
    static let workingReps = 5
    /// Share of the one-rep max for working sets, and for a deload week's.
    static let workingShare = 0.85
    static let deloadShare = 0.70
    /// Ramp warmups as shares of the working weight, with their reps.
    static let warmups: [(share: Double, reps: Int)] = [(0.5, 5), (0.7, 3), (0.85, 2)]
    /// Reps the working weight should leave on the last set, and a deload's.
    static let rirTarget = 1
    static let deloadRIRTarget = 3
    /// Hypertrophy deload weeks keep this many sets.
    static let deloadHypertrophySets = 2
    /// Set estimates use reps up to this many; past it the formula overshoots.
    static let maxEstimateReps = 12
    /// History older than this doesn't set a new program's starting max.
    static let historyDays = 84

    /// Epley's one-rep max from a set: weight × (1 + reps / 30).
    static func oneRepMax(pounds: Double, reps: Int) -> Double? {
        guard pounds > 0, reps > 0 else { return nil }
        return pounds * (1 + Double(min(reps, maxEstimateReps)) / 30)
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
