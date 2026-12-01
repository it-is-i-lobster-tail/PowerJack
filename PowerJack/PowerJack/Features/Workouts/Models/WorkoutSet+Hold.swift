//
//  WorkoutSet+Hold.swift
//  PowerJack
//
//  Timing a timed set: play starts a Get Set and then the hold, stop logs what was held, and the set
//  logs itself when the time is up. Compiled into the watch app too.
//

import Foundation

extension WorkoutSet {
    /// The hold running on this set, if one is.
    var holdClock: HoldClock? {
        guard let holdStartedAt, status == .active, !locked, let reps = upcomingReps, reps > 0 else { return nil }
        return HoldClock(startedAt: holdStartedAt, reps: reps)
    }

    /// A timed set still to do, with a time to hold and, unless it's bodyweight, a weight.
    var canStartHold: Bool {
        guard let workoutExercise = workoutExerciseValue, workoutExercise.isTimed else { return false }
        let repsOnly = workoutExercise.shownExercise?.repsOnly ?? false
        return status == .active && !locked && holdStartedAt == nil && (upcomingReps ?? 0) > 0
            && (repsOnly || upcomingWeightTenthsPounds != nil)
    }

    /// Starts the Get Set. Another hold running in the workout is cancelled, so only one ever runs.
    @discardableResult
    func startHold(at date: Date = .now) -> Bool {
        guard canStartHold else { return false }
        for other in workoutExerciseValue?.workoutValue?.runningHolds ?? [] where other !== self {
            other.cancelHold()
        }
        holdStartedAt = date
        TraceLog.record(.workout, "Started a hold on \(traceDescription)")
        return true
    }

    func cancelHold() {
        guard holdStartedAt != nil else { return }
        holdStartedAt = nil
        TraceLog.record(.workout, "Cancelled the hold on \(traceDescription)")
    }

    /// The square: cancels a Get Set, or logs the time held so far, rounded down to 5 seconds.
    /// A stop before the first 5 seconds logs nothing.
    /// - Returns: Whether the set was logged.
    @discardableResult
    func stopHold(at date: Date = .now) -> Bool {
        guard let clock = holdClock else { return false }
        switch clock.phase(at: date) {
        case .getSet:
            cancelHold()
            return false
        case .done:
            return finishHold(at: date)
        case .go, .holding:
            let held = clock.repsHeld(at: date)
            guard held > 0 else {
                cancelHold()
                return false
            }
            log(reps: held, of: clock, at: date)
            return true
        }
    }

    /// Logs the full time once it's up, at the moment it ended.
    @discardableResult
    func finishHold(at date: Date = .now) -> Bool {
        guard let clock = holdClock, clock.phase(at: date) == .done else { return false }
        log(reps: clock.reps, of: clock, at: clock.endsAt)
        return true
    }

    private func log(reps: Int, of clock: HoldClock, at date: Date) {
        self.reps = reps
        holdStartedAt = nil
        if let workoutExercise = workoutExerciseValue {
            if workoutExercise.shownExercise?.repsOnly == false, weightTenthsPounds == nil {
                weightTenthsPounds = upcomingWeightTenthsPounds
            }
            workoutExercise.completeSet(self, at: date)
        } else {
            complete(at: date)
        }
    }
}

extension Workout {
    /// Sets with a hold running: at most one, unless two devices started one apart.
    var runningHolds: [WorkoutSet] {
        workoutExercises.flatMap(\.workoutSets).filter { $0.holdClock != nil }
    }

    /// The hold running in this workout, the latest one if two devices started one apart.
    var runningHold: WorkoutSet? {
        runningHolds.max { ($0.holdStartedAt ?? .distantPast) < ($1.holdStartedAt ?? .distantPast) }
    }
}
