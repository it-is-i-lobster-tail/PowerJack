//
//  TemplateWorkoutDraft+Estimate.swift
//  PowerJack
//
//  How long a template day takes when a program first runs it, with the same rules as a workout
//  (see `Workout+Estimate`): each exercise starts with its warmups and working sets.
//

import Foundation

extension TemplateWorkoutDraft {
    /// Nil for a day with no exercises.
    func estimatedDuration(pace: SetPace) -> TimeInterval? {
        guard !templateExerciseDrafts.isEmpty else { return nil }
        return blocks.reduce(0) { total, block in
            total + Self.estimatedDuration(of: block.exercises, pace: pace)
        }
    }

    /// One exercise, or a superset going round by round and resting after each round for its longest rest.
    private static func estimatedDuration(of exercises: [TemplateExerciseDraft], pace: SetPace) -> TimeInterval {
        if let cardio = exercises.first, cardio.exercise.isCardio {
            return Workout.cardioSeconds(cardio.cardio)
        }
        var rounds: [[(exercise: Exercise, isWarmup: Bool)]] = []
        for isWarmup in [true, false] {
            let count = isWarmup ? WorkoutExercise.initialWarmupSets : WorkoutExercise.initialSets
            for _ in 0..<count {
                // A timed hold has no warmups.
                let round = exercises.map(\.exercise).filter { !(isWarmup && $0.isTimed) }
                if !round.isEmpty { rounds.append(round.map { ($0, isWarmup) }) }
            }
        }
        var seconds = Workout.setupSeconds
        for (index, round) in rounds.enumerated() {
            for set in round {
                seconds += pace.seconds(for: set.exercise, isWarmup: set.isWarmup, holdReps: set.exercise.isTimed ? set.exercise.minReps : nil)
            }
            if index < rounds.count - 1 {
                seconds += round.map(\.exercise.restDuration.timeInterval).max() ?? 0
            }
        }
        return seconds
    }
}
