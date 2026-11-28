//
//  TemplateExerciseDraft.swift
//  PowerJack
//
//  Created by trogdor on 7/19/26.
//

import Foundation

struct TemplateExerciseDraft: Identifiable, Hashable {
    let id: UUID
    var order: Int
    var exercise: Exercise
    /// Shared with the other exercises in its superset. Nil when it stands alone.
    var supersetID: UUID?
    /// A cardio step's run. Nil for every other exercise.
    var cardio: CardioPlan?

    init(
        id: UUID = UUID(),
        order: Int,
        exercise: Exercise,
        supersetID: UUID? = nil,
        cardio: CardioPlan? = nil
    ) {
        self.id = id
        self.exercise = exercise
        self.order = order
        self.supersetID = supersetID
        self.cardio = exercise.isCardio ? cardio ?? CardioPlan() : nil
    }
}

/// One exercise, or the exercises stacked into a superset, shown as one card in the template builder.
struct TemplateExerciseBlock: Identifiable {
    var exercises: [TemplateExerciseDraft]

    var id: UUID { exercises[0].id }
    /// A superset can hold a single exercise while it waits for others to join.
    var isSuperset: Bool { exercises[0].supersetID != nil }
}
