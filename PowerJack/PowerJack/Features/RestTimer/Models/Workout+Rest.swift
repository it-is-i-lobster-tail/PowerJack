//
//  Workout+Rest.swift
//  PowerJack
//
//  Derives the current set and the rest timer from stored completion times, so they survive relaunches.
//

import Foundation

extension Workout {
    /// Choose a lift without completing or skipping any of the exercises before it.
    func focusExercise(_ exercise: WorkoutExercise) {
        guard status == .active, exercise.workoutValue === self,
              currentSet?.workoutExercise !== exercise,
              exercise.nextSetForFocus != nil
        else { return }
        if exercise.syncID == nil { exercise.assignSyncIDs() }
        focusedExerciseID = exercise.syncID
        lastCompletionAtFocus = latestCompletedSet?.completedAt
        TraceLog.record(.workout, "Selected exercise \(exercise.order) in \(traceDescription)")
    }

    /// The set to do next: the rest of the exercise or superset in progress first, then the first one with sets
    /// waiting. A superset takes one set of each exercise in turn (see `roundOrder(of:)`).
    var currentSet: (workoutExercise: WorkoutExercise, workoutSet: WorkoutSet)? {
        guard status == .active else { return nil }
        let latest = latestCompletedSet
        if let focusedExerciseID, latest?.completedAt == lastCompletionAtFocus,
           let exercise = workoutExercises.first(where: { $0.syncID == focusedExerciseID }),
           let set = exercise.nextSetForFocus {
            return (exercise, set)
        }
        let inProgress = latest.map { [group(of: $0.workoutExercise)] } ?? []

        for group in inProgress + exerciseGroups {
            // Once its working sets are done, an exercise's leftover warmups aren't waiting.
            let next = Self.roundOrder(of: group).first {
                !$0.workoutExercise.allSetsDone() && $0.workoutSet.status == .active
            }
            if let next {
                return next
            }
        }
        return nil
    }

    /// The rest after the most recently completed set, while its exercise or superset still has a set waiting.
    /// Finishing the last set starts no rest, so the next exercise begins without a timer.
    /// A superset rests once each round is done, for the longest rest of the exercises in that round.
    /// A paused workout has no rest, so the timer, its buzzes, the voice and the watch alerts all stop.
    /// Resuming brings back only the time left on the clock, so a rest that ran out while paused stays gone.
    var currentRest: RestPeriod? {
        guard
            !isPaused,
            let latest = latestCompletedSet,
            let current = currentSet,
            let exercise = current.workoutExercise.shownExercise
        else {
            return nil
        }

        let group = group(of: latest.workoutExercise)
        let round = latest.workoutExercise.round(of: latest.workoutSet)
        // A partner still to go in the round means no rest yet, even when it warms up first.
        let roundIsDone = !group.contains { workoutExercise in
            guard let workoutSet = workoutExercise.set(in: round) else { return false }
            return !workoutExercise.allSetsDone() && workoutSet.status == .active
        }
        guard
            group.contains(where: { $0 === current.workoutExercise }),
            roundIsDone
        else {
            return nil
        }
        let restDuration = group
            .filter { $0.set(in: round)?.status == .complete }
            .map(\.restDuration)
            .max() ?? latest.workoutExercise.restDuration

        let nextSet = current.workoutSet
        let sets = current.workoutExercise.workoutSets
        let loggedWeight = sets.last { $0.status == .complete && $0.weightTenthsPounds != nil }?.weightTenthsPounds
        let weight = nextSet.upcomingWeightTenthsPounds ?? loggedWeight

        return RestPeriod(
            startedAt: latest.completedAt,
            endsAt: latest.completedAt.addingTimeInterval(restDuration.timeInterval),
            exerciseName: exercise.exerciseName,
            setNumber: current.workoutExercise.number(of: nextSet),
            setCount: current.workoutExercise.count(sameTypeAs: nextSet),
            isWarmup: nextSet.isWarmup,
            reps: nextSet.upcomingReps,
            repsLeft: nextSet.isWarmup ? nil : current.workoutExercise.rirTarget,
            weightTenthsPounds: exercise.repsOnly ? nil : weight,
            usesKilograms: WeightUnit.current == .kilograms,
            bandName: exercise.usesBands ? nextSet.upcomingBand?.name : nil,
            timed: exercise.isTimed ? true : nil
        )
    }

    /// The rest to show on `workoutExercise`'s screen: the one running before the next set of its
    /// exercise or superset. A superset rests after its last exercise, so every exercise in it shows it.
    func rest(shownOn workoutExercise: WorkoutExercise) -> RestPeriod? {
        guard let next = currentSet?.workoutExercise,
              group(of: workoutExercise).contains(where: { $0 === next })
        else { return nil }
        return currentRest
    }

    private var latestCompletedSet: (workoutExercise: WorkoutExercise, workoutSet: WorkoutSet, completedAt: Date)? {
        var latest: (workoutExercise: WorkoutExercise, workoutSet: WorkoutSet, completedAt: Date)?
        for workoutExercise in workoutExercises {
            for workoutSet in workoutExercise.workoutSets where workoutSet.status == .complete {
                guard let completedAt = workoutSet.completedAt,
                      completedAt > latest?.completedAt ?? .distantPast
                else {
                    continue
                }
                latest = (workoutExercise, workoutSet, completedAt)
            }
        }
        return latest
    }
}

extension WorkoutExercise {
    /// The rest after this exercise's sets: its own custom rest, or the rest its fatigue level gives.
    /// Every program uses this one rule, so the timer always matches the exercise's Rest Between Sets.
    var restDuration: Duration {
        shownExercise?.restDuration ?? .zero
    }
}

private extension WorkoutExercise {
    var nextSetForFocus: WorkoutSet? {
        guard status == .active, !allSetsDone() else { return nil }
        return workoutSets.first { $0.status == .active }
    }
}
