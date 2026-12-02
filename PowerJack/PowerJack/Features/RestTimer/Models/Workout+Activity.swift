//
//  Workout+Activity.swift
//  PowerJack
//
//  What the Live Activity shows for the active workout, and logging a set from it.
//

import Foundation

extension Workout {
    /// The current set and the rest before it while that rest is still running.
    /// A rest that has already run out is left off: iOS drops an activity that starts out stale.
    /// A paused workout has none, so pausing ends the Live Activity and resuming brings it back. Nor does a
    /// cardio step: the run is in Wind Run, and the next lift's sets come back once it's done.
    /// Once every set is done it stays up and asks for Review, until the workout is finished or discarded.
    func activityState(at now: Date = .now) -> WorkoutActivityState? {
        guard status == .active, !isPaused, !isOnCardioStep else { return nil }
        guard let current = currentSet else {
            return workoutExercises.isEmpty ? nil : .allSetsDone(workoutID: syncID?.uuidString)
        }
        guard let exercise = current.workoutExercise.shownExercise else { return nil }

        let workoutExercise = current.workoutExercise
        let workoutSet = current.workoutSet
        let repsOnly = exercise.repsOnly
        return WorkoutActivityState(
            exerciseName: exercise.exerciseName,
            setText: workoutExercise.setText(for: workoutSet),
            exerciseOrder: workoutExercise.order,
            setOrder: workoutSet.order,
            workoutID: syncID?.uuidString,
            sets: workoutExercise.workoutSets.filter(\.showsOnLiveActivity).map {
                $0.activitySet(
                    label: $0.isWarmup ? "W\(workoutExercise.number(of: $0))" : "\(workoutExercise.number(of: $0))",
                    isCurrent: $0 === workoutSet,
                    repsOnly: repsOnly
                )
            },
            repsOnly: repsOnly,
            canCompleteAtTarget: workoutSet.canCompleteAsEntered(repsOnly: repsOnly),
            rest: currentRest.flatMap { $0.isResting(at: now) ? $0.interval : nil }
        )
    }

    /// Logs the current set as entered, if it is the set at these positions of this workout and has
    /// weight and reps to log. A `workoutID` of nil, from an older activity, matches any workout.
    @discardableResult
    func completeCurrentSet(exerciseOrder: Int, setOrder: Int, workoutID: String? = nil, at date: Date = .now) -> Bool {
        guard
            workoutID == nil || workoutID == syncID?.uuidString,
            let current = currentSet,
            current.workoutExercise.order == exerciseOrder,
            current.workoutSet.order == setOrder,
            let exercise = current.workoutExercise.shownExercise
        else {
            return false
        }
        return current.workoutSet.completeAsEntered(repsOnly: exercise.repsOnly, at: date)
    }
}

extension WorkoutSet {
    /// What the lifter typed in, else the set's target. The voice and Live Activity always say this.
    var upcomingReps: Int? { reps ?? repsPlanned }
    var upcomingWeightTenthsPounds: Int? { weightTenthsPounds ?? weightTenthsPlannedPounds }

    /// Done and skipped warmups leave the Live Activity so the working sets get the room.
    var showsOnLiveActivity: Bool {
        !(isWarmup && isDone)
    }

    /// What was logged once the set is done, what's entered until then.
    func activitySet(label: String, isCurrent: Bool, repsOnly: Bool) -> ActivitySet {
        let progress: ActivitySet.Progress = switch status {
        case .complete: .done
        case .skipped, .stopped: .skipped
        default: isCurrent ? .current : .upcoming
        }
        return ActivitySet(
            label: label,
            progress: progress,
            reps: upcomingReps,
            weightTenthsPounds: repsOnly ? nil : upcomingWeightTenthsPounds,
            usesKilograms: WeightUnit.current == .kilograms,
            band: upcomingBand?.name,
            timed: workoutExerciseValue?.isTimed == true ? true : nil
        )
    }

    /// Has reps to log, plus weight unless reps only.
    func canCompleteAsEntered(repsOnly: Bool) -> Bool {
        guard status == .active, !locked, upcomingReps != nil else { return false }
        return repsOnly || upcomingWeightTenthsPounds != nil
    }

    /// Logs the weight and reps entered, else the target, and completes the set.
    @discardableResult
    func completeAsEntered(repsOnly: Bool, at date: Date = .now) -> Bool {
        guard canCompleteAsEntered(repsOnly: repsOnly), let workoutExercise = workoutExerciseValue else { return false }
        reps = upcomingReps
        if !repsOnly {
            weightTenthsPounds = upcomingWeightTenthsPounds
        }
        // Logged the way the app logs a set: it ends a pause, writes a receipt, applies the
        // program's rules for a completed set and skips the warmups left after the first working set.
        workoutExercise.completeSet(self, at: date)
        return true
    }
}

extension Program {
    /// e.g. "Day 2 · Week 1", or "Travel Week 1 · Day 2" on a trip.
    func activityTitle(for workout: Workout) -> String {
        if let travel = travelTitle(for: workout) { return travel }
        let day = "Day \(workout.order + 1)"
        guard let week = weekNumber(containing: workout) else { return day }
        return "\(day) · Week \(week)"
    }
}
