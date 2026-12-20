//
//  LiftReturn.swift
//  PowerJack
//
//  A lift coming back after 14 days or more without direct work. The gap runs from the latest completed
//  working set of the exact exercise, in any program and on any day, hypertrophy work included. Warmups and
//  related exercises don't count. When the lifter chooses to adjust on Start, the lift plans from
//  `LiftMax.current` moved by the return's share: a time-only decline with nothing else to go on, or
//  maintenance up to a partial gain with evidence. The stored max and personal bests stay as they are.
//

import Foundation
import SwiftData

enum LiftReturn {
    /// Days without direct work that make a return. Exactly 14 counts.
    static let triggerDays = 14.0
    /// The time-only decline: 3% at 14 days, growing steadily to 15% at 90 days, and no more after that.
    static let firstDecline = 0.03
    static let fullDecline = 0.15
    static let fullDeclineDays = 90.0
    /// Share of a gain the evidence projects that reaches the first session back.
    static let gainShare = 0.5

    /// How long a lift went without direct work.
    struct Gap: Equatable {
        /// When its latest completed working set was done.
        let lastWork: Date
        let days: Double
        /// Whole weeks, as the prompt says them.
        var weeks: Int { Int(days / 7) }
    }

    /// What other training says about the lift since its last direct work.
    struct Evidence: Equatable {
        /// The change it points to, as a share: 0.04 for 4% stronger, -0.02 for 2% weaker.
        var change: Double
        /// How much it counts, from 0 (none) to 1 (fully).
        var confidence: Double
    }

    /// True while a workout starts after the lifter chose to adjust its weights for the gap.
    @TaskLocal static var adjusting = false

    /// The time-only decline after `days` away. None under 14 days.
    static func declineShare(days: Double) -> Double {
        guard days >= triggerDays else { return 0 }
        let grown = firstDecline + (fullDecline - firstDecline) * (days - triggerDays) / (fullDeclineDays - triggerDays)
        return min(grown, fullDecline)
    }

    /// What the max is multiplied by after `gap`. With no useful evidence, or evidence that the lift fell, it's
    /// the time-only decline. Evidence that held or rose moves it toward maintenance, or a partial gain capped at
    /// the lifting level's rise, in proportion to its confidence.
    static func factor(after gap: Gap, evidence: Evidence? = nil, level: LiftingLevel) -> Double {
        let decline = 1 - declineShare(days: gap.days)
        guard let evidence, evidence.confidence > 0, evidence.change >= 0 else { return decline }
        let confidence = min(evidence.confidence, 1)
        let gain = min(evidence.change * gainShare, level.maxRiseShare)
        return (1 - confidence) * decline + confidence * (1 + gain)
    }

    /// When the lifter last did a working set of `exercise` itself, in any program, or as a one-time substitute.
    static func lastDirectWork(of exercise: Exercise) -> Date? {
        let rows = (exercise.workoutExercisesValue ?? []).filter { $0.substitute == nil }
            + (exercise.substitutedWorkoutExercisesValue ?? [])
        return rows.flatMap(\.workingSets)
            .filter { $0.status == .complete && ($0.reps ?? 0) > 0 }
            .compactMap(\.completedAt)
            .max()
    }

    /// The gap before `slot`, still planned, when it's a return at `date`. Nil the first time the lift is done,
    /// for lifts without adjustable weights, and when the lifter entered a max after their last direct work.
    static func gap(for slot: WorkoutExercise, at date: Date) -> Gap? {
        guard
            slot.status == .planned, slot.substitute == nil,
            let exercise = slot.exercise, StartingWeights.canSuggest(for: exercise), !exercise.usesBands,
            let last = lastDirectWork(of: exercise)
        else { return nil }
        // A max entered since then already says where the lift is now.
        if LiftMax.entered(for: exercise) != nil, let entered = exercise.enteredMaxAtValue, entered >= last { return nil }
        // Whole seconds, so exactly 14 days counts however the dates were stored.
        let days = date.timeIntervalSince(last).rounded() / 86_400
        return days >= triggerDays ? Gap(lastWork: last, days: days) : nil
    }

    /// `max` for a strength lift starting at `date`: moved for its gap while the lifter chose to adjust.
    static func startingMax(_ max: Double?, for slot: WorkoutExercise, at date: Date) -> Double? {
        guard adjusting, let max, let found = Self.gap(for: slot, at: date) else { return max }
        return max * Self.factor(after: found, level: LiftingLevel.current(in: slot.exercise?.modelContext, now: date))
    }

    /// The weeks to ask about when `workout` starts at `date`: the shortest gap among its lifts back after 14
    /// days or more that have weights to move. Nil when none is, so it starts without asking. Lifts changed by
    /// hand keep their weights, so they don't ask.
    static func promptWeeks(for workout: Workout, at date: Date = .now) -> Int? {
        guard workout.status == .planned, workout.locked else { return nil }
        let gaps = WorkoutExercise.$keepingHandChanges.withValue(true) {
            workout.liftExercises.compactMap { row -> Gap? in
                guard let kind = row.liftKind, let exercise = row.exercise, let found = Self.gap(for: row, at: date) else { return nil }
                if kind == .strength {
                    return LiftMax.current(for: exercise, excluding: row, now: date) == nil ? nil : found
                }
                guard !row.keepsHandChanges else { return nil }
                return row.workoutSets.contains { ($0.weightTenthsPlannedPounds ?? 0) > 0 } ? found : nil
            }
        }
        return gaps.map(\.weeks).min()
    }

    static let title = "It’s been a while"

    static func question(weeks: Int) -> String {
        "Should weights be adjusted for your \(weeks) week gap since your last workout?"
    }
}

extension WorkoutExercise {
    /// Moves the weights of sets still planned by `factor`, onto the exercise's load steps. Sets and reps stay.
    func scalePlannedWeights(by factor: Double) {
        guard factor != 1, let exercise else { return }
        let grid = LoadGrid(exercise: exercise)
        for workoutSet in warmupSets + workingSets where workoutSet.status == .planned {
            guard let tenths = workoutSet.weightTenthsPlannedPounds, tenths > 0 else { continue }
            var kilograms = Double(tenths) / 10 * factor * WeightUnit.kilogramsPerPound
            if let grid { kilograms = Swift.max(grid.share(kilograms), grid.minimumKilograms) }
            workoutSet.weightTenthsPlannedPounds = WeightUnit.tenthsPounds(fromKilograms: kilograms)
        }
    }
}
