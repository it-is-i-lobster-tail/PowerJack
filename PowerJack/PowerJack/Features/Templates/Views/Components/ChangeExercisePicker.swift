//
//  ChangeExercisePicker.swift
//  PowerJack
//

import SwiftUI

/// The exercise picker, opened to swap an exercise for another. The current one can't be picked.
struct ChangeExercisePicker: View {
    let current: Exercise
    let onSelect: (Exercise) -> Void

    var body: some View {
        ExerciseSelectionView(
            navigationTitle: "Change Exercise",
            mode: .change(current),
            onSelect: onSelect
        )
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}
