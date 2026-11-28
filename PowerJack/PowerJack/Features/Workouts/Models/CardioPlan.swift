//
//  CardioPlan.swift
//  PowerJack
//
//  A cardio step: a run in Wind Run between lifts. It has no sets, no progression and no volume. It's done
//  when Wind Run sends back the run's time and distance, or when it's skipped.
//

import Foundation

/// What a cardio step runs: one of Wind Run's saved workouts, or a plain run by time or by distance.
/// A step with none of these runs until the lifter finishes.
struct CardioPlan: Hashable, Codable {
    var minutes: Int?
    var meters: Double?
    var workoutID: UUID?
    /// The Wind Run workout's name when it was picked, so the step reads the same if Wind Run renames it.
    var workoutName: String?

    static let minuteRange = 1...180
    static let meterRange = 100.0...100_000.0

    static func time(minutes: Int) -> CardioPlan {
        CardioPlan(minutes: min(max(minutes, minuteRange.lowerBound), minuteRange.upperBound))
    }

    static func distance(meters: Double) -> CardioPlan {
        CardioPlan(meters: min(max(meters, meterRange.lowerBound), meterRange.upperBound))
    }

    static func workout(_ workout: WindRunWorkout) -> CardioPlan {
        CardioPlan(workoutID: workout.id, workoutName: workout.name)
    }

    /// The step's line in PowerJack and its title in Wind Run: "20 min run", "5 km run" or the workout's name.
    func title(unit: WeightUnit) -> String {
        if workoutID != nil, let workoutName, !workoutName.isEmpty { return workoutName }
        if let minutes { return "\(minutes) min run" }
        if let meters { return "\(Self.distanceText(meters, unit: unit)) run" }
        return "Run"
    }

    /// Kilometers for kilograms, miles for pounds, to one decimal place where it needs one.
    static func distanceText(_ meters: Double, unit: WeightUnit) -> String {
        let miles = unit == .pounds
        let value = miles ? meters / 1_609.344 : meters / 1_000
        let text = value.formatted(.number.precision(.fractionLength(0...2)))
        return "\(text) \(miles ? "mi" : "km")"
    }

    /// "22:31 · 4.02 km": what a finished run did.
    static func resultText(seconds: Int?, meters: Double?, unit: WeightUnit) -> String {
        var parts: [String] = []
        if let seconds {
            let duration = Duration.seconds(seconds)
            parts.append(duration.formatted(seconds >= 3_600 ? .time(pattern: .hourMinuteSecond) : .time(pattern: .minuteSecond)))
        }
        if let meters, meters > 0 { parts.append(distanceText(meters, unit: unit)) }
        return parts.joined(separator: " · ")
    }
}

extension Exercise {
    /// The built-in Cardio exercise every cardio step points at.
    var isCardio: Bool { catalogID == ExerciseCatalog.cardioID }
}

extension TemplateExercise {
    var isCardio: Bool { exercise?.isCardio == true }

    /// What the step runs. Nil for every other exercise.
    var cardioPlan: CardioPlan? {
        get {
            guard isCardio else { return nil }
            return CardioPlan(minutes: cardioMinutesValue, meters: cardioMetersValue, workoutID: cardioWorkoutIDValue, workoutName: cardioWorkoutNameValue)
        }
        set {
            cardioMinutesValue = newValue?.minutes
            cardioMetersValue = newValue?.meters
            cardioWorkoutIDValue = newValue?.workoutID
            cardioWorkoutNameValue = newValue?.workoutName
        }
    }
}

extension WorkoutExercise {
    var isCardio: Bool { exercise?.isCardio == true }

    /// What the step runs. Nil for every other exercise.
    var cardioPlan: CardioPlan? {
        get {
            guard isCardio else { return nil }
            return CardioPlan(minutes: cardioMinutesValue, meters: cardioMetersValue, workoutID: cardioWorkoutIDValue, workoutName: cardioWorkoutNameValue)
        }
        set {
            cardioMinutesValue = newValue?.minutes
            cardioMetersValue = newValue?.meters
            cardioWorkoutIDValue = newValue?.workoutID
            cardioWorkoutNameValue = newValue?.workoutName
        }
    }

    /// The run's time and distance, once Wind Run sent them.
    var cardioResult: (seconds: Int, meters: Double)? {
        guard let seconds = cardioSecondsValue else { return nil }
        return (seconds, cardioDistanceMetersValue ?? 0)
    }

    /// Marks the step done with the run Wind Run saved. Only an open step takes a result: the first one wins.
    func completeCardio(seconds: Int, meters: Double) {
        guard isCardio, status == .active, !locked else { return }
        cardioSecondsValue = max(0, seconds)
        cardioDistanceMetersValue = max(0, meters)
        complete()
        TraceLog.record(.workout, "Cardio done: \(seconds) s")
    }
}

extension Workout {
    /// The exercises the planners and progression work with: every exercise but cardio steps.
    var liftExercises: [WorkoutExercise] { workoutExercises.filter { !$0.isCardio } }

    /// The workout has reached a cardio step that isn't done yet.
    var isOnCardioStep: Bool { workoutExercises.first { !$0.isDone }?.isCardio == true }
}
