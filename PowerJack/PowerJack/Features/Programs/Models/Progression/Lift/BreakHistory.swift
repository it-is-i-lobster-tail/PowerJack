//
//  BreakHistory.swift
//  PowerJack
//
//  When each lift was last trained, and what is known about it from before a break. The iPhone looks this up
//  in its own store and sends a summary to the Watch, which holds only the running program.
//

import Foundation
import SwiftData

struct BreakHistory: Codable, Equatable {
    struct Lift: Codable, Equatable {
        var lastTrained: Date?
        /// `LiftMax.current` now, and as it stood when the lift was last trained.
        var currentMax: Double?
        var maxBeforeBreak: Double?
        /// Set while a max the lifter entered is in force.
        var enteredMaxAt: Date?
    }

    var lastWorkout: Date?
    /// By the exercise's sync key.
    var lifts: [String: Lift] = [:]
}

// MARK: Making the Watch's summary

extension BreakHistory {
    /// Everything `program`'s lifts need on a Watch that may be away from the iPhone when a workout starts.
    init(for program: Program, at date: Date = .now) {
        lastWorkout = program.lastWorkout(at: date)
        for exercise in program.programWeeks.flatMap(\.workouts).flatMap(\.liftExercises).compactMap(\.exercise)
        where StartingWeights.canSuggest(for: exercise) {
            guard let key = exercise.syncKey, lifts[key] == nil else { continue }
            let lastTrained = program.lastTrained(exercise, at: date)
            lifts[key] = Lift(
                lastTrained: lastTrained,
                currentMax: LiftMax.current(for: exercise, now: date),
                maxBeforeBreak: lastTrained.flatMap { LiftMax.current(for: exercise, now: $0) },
                enteredMaxAt: LiftMax.entered(for: exercise) == nil ? nil : exercise.enteredMaxAtValue
            )
        }
    }
}

// MARK: Keeping it for an offline start

extension BreakHistory {
    static let cacheKey = "sync.breakHistory"

    private struct Cache: Codable {
        let programID: UUID
        let history: BreakHistory
    }

    func save(for programID: UUID, defaults: UserDefaults) {
        defaults.set(try? SyncPayload.encode(Cache(programID: programID, history: self)), forKey: Self.cacheKey)
    }

    static func saved(for programID: UUID?, defaults: UserDefaults) -> BreakHistory? {
        guard let data = defaults.data(forKey: cacheKey), let cache = try? SyncPayload.decode(Cache.self, from: data),
              cache.programID == programID else { return nil }
        return cache.history
    }
}

extension Program {
    /// `watchHistory` isn't stored, so it's gone after a relaunch. Nothing is ever saved on the iPhone.
    func restoreWatchHistory(defaults: UserDefaults) {
        if case nil = watchHistory { watchHistory = BreakHistory.saved(for: syncID, defaults: defaults) }
    }
}

// MARK: Lookups

extension Program {
    /// When any set, run or imported workout was last logged, in any program.
    func lastWorkout(at date: Date) -> Date? {
        guard let context = modelContext else { return nil }
        let lastSet = WorkoutSet.latestLogged(limit: 1, in: context).first?.completedAt
        // Runs have no sets.
        let lastRun = Workout.latestEnded(limit: 20, in: context)
            .first { $0.workoutExercises.contains { $0.cardioResult != nil } }?.endedAt
        return [lastSet, lastRun, ImportedSet.lastDay(in: context), watchHistory?.lastWorkout]
            .compactMap { $0 }.filter { $0 <= date }.max()
    }

    /// When a working set of `exercise` was last completed, in any program or import.
    func lastTrained(_ exercise: Exercise, at date: Date) -> Date? {
        let logged = exercise.performedRows.flatMap(\.workingSets).filter { $0.status == .complete }.compactMap(\.completedAt)
        let imported = exercise.modelContext.flatMap { context in
            exercise.syncKey.flatMap { ImportedSet.lastDay(of: $0, in: context) }
        }
        let onPhone = exercise.syncKey.flatMap { watchHistory?.lifts[$0]?.lastTrained }
        return (logged + [imported, onPhone].compactMap { $0 }).filter { $0 <= date }.max()
    }
}

private extension Exercise {
    /// The rows where this lift is what the lifter did, rather than the lift another one stood in for.
    var performedRows: [WorkoutExercise] {
        (workoutExercisesValue ?? []).filter { $0.substitute == nil } + (substitutedWorkoutExercisesValue ?? [])
    }
}

extension WorkoutExercise {
    /// The one-rep max its logged working sets point to. A deload is light on purpose, so it has none.
    var sessionMax: (date: Date, pounds: Double)? {
        let done = workingSets.filter { $0.status == .complete }
        let sets = done.compactMap { set -> (pounds: Double, reps: Int)? in
            guard let weight = set.weightTenthsPounds, let reps = set.reps else { return nil }
            return (Double(weight) / 10, reps)
        }
        guard programWeek?.weekKind != .deload, let date = done.compactMap(\.completedAt).max(),
              let pounds = LiftRules.oneRepMax(sets: sets, repsLeft: feedback?.repsInReserve?.rawValue) else { return nil }
        return (date, pounds)
    }
}
