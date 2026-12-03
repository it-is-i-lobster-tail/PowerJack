//
//  ExerciseRowAction.swift
//  PowerJack
//

import SwiftUI

/// What swiping an exercise row offers. Both swipes show the same actions in the same order,
/// Superset | Edit | Change | Trash, so neither side has to be learned.
enum ExerciseRowAction: CaseIterable {
    case superset, edit, change, trash

    /// Change and Trash both take the exercise off the day, along with anything logged.
    var removesExercise: Bool { self == .change || self == .trash }

    /// The actions a swipe from `edge` lists, from that edge inward, which is how SwiftUI lays
    /// them out. A logged exercise has no Change or Trash, since logged sets are never thrown away.
    static func actions(isLogged: Bool, from edge: HorizontalEdge) -> [ExerciseRowAction] {
        let leftToRight = allCases.filter { !isLogged || !$0.removesExercise }
        return edge == .leading ? leftToRight : leftToRight.reversed()
    }
}
