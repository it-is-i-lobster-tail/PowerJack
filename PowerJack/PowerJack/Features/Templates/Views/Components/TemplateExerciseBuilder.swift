//
//  TemplateExerciseBuilder.swift
//  PowerJack
//

import SwiftUI

struct TemplateExerciseBuilder: View {
    let exercise: Exercise
    var isLogged = false

    var body: some View {
        TemplateExerciseLabel(exercise: exercise, isLogged: isLogged)
            .powerJackGlassPanel()
    }
}
