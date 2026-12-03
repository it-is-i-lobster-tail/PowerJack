//
//  PlannedMax.swift
//  PowerJack
//
//  The max the running program plans a strength lift from, as the workout's aim line shows it
//  ("3 × 5 at 85% of your 160 lb max"). The Data home shows it while it's above the estimate from
//  logged sets, so the two screens don't show two different maxes.
//

import SwiftData

enum PlannedMax {
    /// Tenths of a pound from the latest strength slot of the lift with this Data key (sync key, or the
    /// name for lifts without one) in an active program, or nil when no running program plans it.
    static func tenthsPounds(forKey key: String, in context: ModelContext) -> Int? {
        let exercises = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        let rows = exercises
            .filter { ($0.syncKey ?? $0.exerciseName) == key }
            .flatMap { $0.workoutExercisesValue ?? [] }
            .filter { $0.liftMaxPounds != nil && $0.programWeek?.programValue?.status == .active }
        let latest = rows.max { position(of: $0).lexicographicallyPrecedes(position(of: $1)) }
        return latest?.liftMaxPounds.map { Int(($0 * 10).rounded()) }
    }

    private static func position(of row: WorkoutExercise) -> [Int] {
        [row.programWeek?.order ?? 0, row.workoutValue?.order ?? 0, row.order]
    }
}
