//
//  SetPace.swift
//  PowerJack
//
//  How long a set takes to lift, rest not included, learned from the lifter's logged sets.
//  Each set uses the most specific group with enough logged sets:
//  the exercise, then its fatigue level, then warmup or working, then a default.
//

import Foundation
import SwiftData

struct SetPace {
    /// One logged set's lifting time (see `Workout.setPaceSamples`).
    struct Sample {
        let exerciseKey: String?
        let fatigueLevel: FatigueLevel
        let isWarmup: Bool
        let seconds: TimeInterval
    }

    /// A group needs this many logged sets before its own time is used.
    static let minSamples = 25
    /// Only the latest sets of each group count, so the time follows the lifter's pace as it changes.
    static let maxSamples = 100
    static let defaultWorkingSeconds: TimeInterval = 40
    static let defaultWarmupSeconds: TimeInterval = 30
    /// A set's clock outside this range was left open or logged by mistake, so it isn't learned from.
    static let longestSet: TimeInterval = 10 * 60
    static let shortestSet: TimeInterval = 5
    /// How many of the latest logged sets are read to learn from.
    static let setsRead = 3_000

    private struct ExerciseKey: Hashable { let exercise: String; let isWarmup: Bool }
    private struct FatigueKey: Hashable { let fatigueLevel: FatigueLevel; let isWarmup: Bool }

    private var byExercise: [ExerciseKey: TimeInterval] = [:]
    private var byFatigue: [FatigueKey: TimeInterval] = [:]
    private var bySetType: [Bool: TimeInterval] = [:]

    /// The defaults alone, before anything is logged.
    static let defaults = SetPace()

    init() {}

    /// Learns from `samples`, newest first.
    init(samples: [Sample]) {
        byExercise = Self.medians(of: samples) { sample in
            sample.exerciseKey.map { ExerciseKey(exercise: $0, isWarmup: sample.isWarmup) }
        }
        byFatigue = Self.medians(of: samples) { FatigueKey(fatigueLevel: $0.fatigueLevel, isWarmup: $0.isWarmup) }
        bySetType = Self.medians(of: samples) { $0.isWarmup }
    }

    /// Learns from the latest logged sets, read from `context`.
    init(learningFrom context: ModelContext) {
        var seen = Set<PersistentIdentifier>()
        var workouts: [Workout] = []
        for workoutSet in WorkoutSet.latestLogged(limit: Self.setsRead, in: context) {
            guard let workout = workoutSet.workoutExerciseValue?.workoutValue,
                  seen.insert(workout.persistentModelID).inserted
            else { continue }
            workouts.append(workout)
        }
        self.init(samples: workouts.flatMap(\.setPaceSamples))
    }

    /// The lifting time of `step`'s set.
    func seconds(for step: WorkoutStep) -> TimeInterval {
        let workoutSet = step.workoutSet
        let holdReps = step.workoutExercise.isTimed ? workoutSet.reps ?? workoutSet.repsPlanned ?? 0 : nil
        return seconds(for: step.workoutExercise.shownExercise, isWarmup: workoutSet.isWarmup, holdReps: holdReps)
    }

    /// The lifting time of one set of `exercise`. A timed hold of `holdReps` takes its length and its Get Set count.
    func seconds(for exercise: Exercise?, isWarmup: Bool, holdReps: Int? = nil) -> TimeInterval {
        if let holdReps {
            return TimeInterval(HoldTime.seconds(reps: holdReps)) + HoldClock.getSetSeconds
        }
        if let key = exercise?.syncKey, let seconds = byExercise[ExerciseKey(exercise: key, isWarmup: isWarmup)] {
            return seconds
        }
        if let fatigueLevel = exercise?.fatigueLevel,
           let seconds = byFatigue[FatigueKey(fatigueLevel: fatigueLevel, isWarmup: isWarmup)] {
            return seconds
        }
        return bySetType[isWarmup] ?? (isWarmup ? Self.defaultWarmupSeconds : Self.defaultWorkingSeconds)
    }

    /// The median of each group's latest `maxSamples`, for groups with at least `minSamples`.
    private static func medians<Key: Hashable>(of samples: [Sample], key: (Sample) -> Key?) -> [Key: TimeInterval] {
        var groups: [Key: [TimeInterval]] = [:]
        for sample in samples {
            guard let key = key(sample), groups[key, default: []].count < maxSamples else { continue }
            groups[key, default: []].append(sample.seconds)
        }
        return groups.compactMapValues { times in
            guard times.count >= minSamples else { return nil }
            let sorted = times.sorted()
            let middle = sorted.count / 2
            return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
        }
    }
}
