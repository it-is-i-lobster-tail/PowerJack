//
//  ConfirmMaxSetup.swift
//  PowerJack
//
//  Where the confirm-max screens start, on the iPhone and the watch.
//

import SwiftData

struct ConfirmMaxSetup {
    /// The weights the max can be picked from.
    let scale: MaxWheel.Scale
    /// The max shown first, counted in load steps.
    let startingSteps: Int
    /// Ask how long they've been lifting first, when nothing says.
    let asksLevel: Bool

    init(for workoutExercise: WorkoutExercise) {
        let scale = MaxWheel.Scale(for: workoutExercise.exercise)
        self.scale = scale
        startingSteps = scale.steps(nearest: workoutExercise.liftMaxPounds)
        asksLevel = !LiftingLevel.isKnown(in: workoutExercise.exercise?.modelContext)
    }
}
