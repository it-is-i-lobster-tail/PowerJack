//
//  TemplateExerciseLabel.swift
//  PowerJack
//

import SwiftUI

/// An exercise's name, equipment and main muscle, with a check once it has sets logged in a workout in progress.
struct TemplateExerciseLabel: View {
    let exercise: Exercise
    var isLogged = false

    var body: some View {
        HStack {
            details
            Spacer()
            if isLogged {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.blue)
                    .accessibilityLabel("Logged")
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 8)
    }

    private var details: some View {
        VStack(alignment: .leading) {
            Text(exercise.exerciseName.localizedCapitalized)
                .foregroundStyle(.blue)

            HStack {
                Text(exercise.equipmentDisplayName)
                    .font(.caption)
                    .foregroundStyle(.blue)
                    .foregroundStyle(.secondary)
                Text("|")
                    .font(.caption)
                    .foregroundStyle(.blue)
                    .foregroundStyle(.secondary)
                Text(exercise.primaryMuscle.rawValue.localizedCapitalized)
                    .font(.caption)
                    .foregroundStyle(.blue)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
