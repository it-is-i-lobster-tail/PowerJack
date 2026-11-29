//
//  TemplateExercise.swift
//  PowerJack
//
//  Created on 6/28/26.
//

import Foundation
import SwiftData

@Model
final class TemplateExercise {
    @Relationship(deleteRule: .nullify, inverse: \Exercise.templateExercisesValue)
    var exerciseValue: Exercise?
    var orderValue: Int = 0
    // Shared by the exercises stacked into one superset. Nil when the exercise stands alone.
    var supersetIDValue: UUID?
    var templateWorkoutValue: TemplateWorkout?
    // Set instead of a template workout when the row is a program day's edit waiting for next week.
    var nextWeekWorkoutValue: Workout?
    // A cardio step's run (see `CardioPlan`): minutes or meters for a plain run, or a Wind Run workout.
    // All nil for every other exercise, and on rows saved before cardio steps existed.
    var cardioMinutesValue: Int?
    var cardioMetersValue: Double?
    var cardioWorkoutIDValue: UUID?
    var cardioWorkoutNameValue: String?

    init(exercise: Exercise, order: Int, supersetID: UUID? = nil) {
        self.exerciseValue = exercise
        self.orderValue = order
        self.supersetIDValue = supersetID
    }
}

//
// Public Accessors
//
extension TemplateExercise {
    // Exercise. Optional because a synced row can arrive before its exercise.
    var exercise: Exercise? {
        get {
            exerciseValue
        }
        set {
            exerciseValue = newValue
        }
    }
    // Order
    var order: Int {
        get {
            orderValue
        }
        set {
            orderValue = newValue
        }
    }
    // Superset
    var supersetID: UUID? { supersetIDValue }
}

extension TemplateExercise: OrderedModel {}
