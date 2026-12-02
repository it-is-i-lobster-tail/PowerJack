//
//  Workout+Estimate.swift
//  PowerJack
//
//  How long a workout should take: each set's lifting time, the rest the timer runs after it,
//  and a minute to set up each exercise. Lifting times are learned from the lifter's logged sets
//  (see `SetPace`); rests always come from the current rest rules, so a new program is estimated
//  with its own rests from day one.
//

import Foundation

/// One set in the order it's done, with the rest the timer runs after it.
struct WorkoutStep {
    let workoutExercise: WorkoutExercise
    let workoutSet: WorkoutSet
    /// Zero after the last set of an exercise or superset, and between partners in a superset round.
    let restAfter: TimeInterval
}

extension Workout {
    /// Time to set up each exercise or superset.
    static let setupSeconds: TimeInterval = 60
    /// A run with no planned time: a distance at this pace, or `cardioDefaultSeconds` when it has neither.
    static let cardioSecondsPerKilometer: TimeInterval = 360
    static let cardioDefaultSeconds: TimeInterval = 20 * 60

    /// Each exercise or superset's sets in the order they're done, skipped ones left out. A superset rests
    /// once a round is done, for the longest rest in that round, like the rest timer (see `currentRest`).
    var steps: [[WorkoutStep]] {
        exerciseGroups.map { group in
            let order = Self.roundOrder(of: group).filter {
                $0.workoutExercise.status != .skipped && ![.skipped, .stopped].contains($0.workoutSet.status)
            }
            var steps: [WorkoutStep] = []
            var round: [(workoutExercise: WorkoutExercise, workoutSet: WorkoutSet)] = []
            for (index, item) in order.enumerated() {
                round.append(item)
                let next = order.indices.contains(index + 1) ? order[index + 1] : nil
                let position = { (workoutExercise: WorkoutExercise) in group.firstIndex { $0 === workoutExercise } ?? 0 }
                let roundEnds = next.map { position($0.workoutExercise) <= position(item.workoutExercise) } ?? true
                var rest: TimeInterval = 0
                if roundEnds {
                    if next != nil {
                        rest = round.map(\.workoutExercise.restDuration.timeInterval).max() ?? 0
                    }
                    round = []
                }
                steps.append(WorkoutStep(workoutExercise: item.workoutExercise, workoutSet: item.workoutSet, restAfter: rest))
            }
            return steps
        }
    }

    /// The whole workout, start to finish.
    func estimatedDuration(pace: SetPace) -> TimeInterval {
        estimate(pace: pace, remainingOnly: false)
    }

    /// The sets still to do, plus setup for exercises not started yet.
    func estimatedTimeLeft(pace: SetPace) -> TimeInterval {
        estimate(pace: pace, remainingOnly: true)
    }

    private func estimate(pace: SetPace, remainingOnly: Bool) -> TimeInterval {
        var total: TimeInterval = 0
        for (group, steps) in zip(exerciseGroups, steps) {
            if let cardio = group.first, cardio.isCardio {
                if !(remainingOnly && cardio.isDone) {
                    total += Self.cardioSeconds(cardio.cardioPlan)
                }
                continue
            }
            let todo = remainingOnly ? steps.filter { !$0.workoutSet.isDone } : steps
            guard !todo.isEmpty else { continue }
            let started = steps.contains { $0.workoutSet.status == .complete }
            if !(remainingOnly && started) {
                total += Self.setupSeconds
            }
            for step in todo {
                total += pace.seconds(for: step) + step.restAfter
            }
        }
        return total
    }

    /// Rounded to the nearest 5 minutes, and never under 5: "45 min", "1 hr", "1 hr 15 min".
    static func durationText(_ seconds: TimeInterval) -> String {
        let minutes = max(5, Int((seconds / 300).rounded()) * 5)
        let hours = minutes / 60
        let rest = minutes % 60
        switch (hours, rest) {
        case (0, _): return "\(rest) min"
        case (_, 0): return "\(hours) hr"
        default: return "\(hours) hr \(rest) min"
        }
    }

    static func cardioSeconds(_ plan: CardioPlan?) -> TimeInterval {
        if let minutes = plan?.minutes { return TimeInterval(minutes * 60) }
        if let meters = plan?.meters { return meters / 1_000 * cardioSecondsPerKilometer }
        return cardioDefaultSeconds
    }

    /// The lifting time of each of this workout's logged sets: its clock less the rest before it.
    /// An exercise's first set is left out, since its clock also holds the setup and the move from
    /// the exercise before. So are timed holds, whose length is planned, and sets left open too long.
    var setPaceSamples: [SetPace.Sample] {
        steps.flatMap { steps in
            zip(steps.dropFirst(), steps).compactMap { step, before in
                let workoutSet = step.workoutSet
                guard
                    !step.workoutExercise.isTimed,
                    let duration = workoutSet.duration,
                    duration <= SetPace.longestSet,
                    let exercise = step.workoutExercise.shownExercise
                else { return nil }
                let seconds = duration - before.restAfter
                guard seconds >= SetPace.shortestSet else { return nil }
                return SetPace.Sample(
                    exerciseKey: exercise.syncKey,
                    fatigueLevel: exercise.fatigueLevel,
                    isWarmup: workoutSet.isWarmup,
                    seconds: seconds
                )
            }
        }
    }
}
