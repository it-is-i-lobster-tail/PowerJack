//
//  ExerciseSheetHint.swift
//  PowerJack
//

import SwiftUI

/// Shown above the first exercise's sets until the lifter opens the exercise sheet or closes it.
struct ExerciseSheetHint: Hint {
    var title: Text { Text("Tap the exercise name for notes and its settings.") }
}
