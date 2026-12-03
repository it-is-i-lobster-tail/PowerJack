//
//  SupersetBuilder.swift
//  PowerJack
//

import SwiftUI

/// Exercises stacked into a superset share one card, done one set of each in turn.
struct SupersetBuilder: View {
    let letter: String
    var color: Color = SupersetStyle.color(at: 0)
    let exercises: [Exercise]
    /// Whether each exercise has sets logged in a workout in progress.
    var logged: [Bool] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: "link")
                Text("Superset \(letter)")
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
            }
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
                .padding(.horizontal, 15)
                .padding(.top, 8)

            ForEach(exercises.indices, id: \.self) { index in
                if index > 0 {
                    Divider()
                        .padding(.horizontal, 15)
                }
                TemplateExerciseLabel(exercise: exercises[index], isLogged: logged.indices.contains(index) && logged[index])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .powerJackGlassPanel()
    }
}
