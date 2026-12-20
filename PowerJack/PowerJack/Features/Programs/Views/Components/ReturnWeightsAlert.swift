//
//  ReturnWeightsAlert.swift
//  PowerJack
//
//  Asked on Start when a workout's lifts are back after 14 days or more without them: whether to adjust the
//  weights for the gap (see `LiftReturn`). Yes plans them for the time away; No starts as planned.
//

import SwiftUI

/// A workout waiting on the lifter's answer before it starts.
struct ReturnWeightsPrompt: Identifiable {
    let id = UUID()
    let workout: Workout
    let weeks: Int

    /// The question for `workout`, or nil when it can start without one.
    init?(for workout: Workout, at date: Date = .now) {
        guard let weeks = LiftReturn.promptWeeks(for: workout, at: date) else { return nil }
        self.workout = workout
        self.weeks = weeks
    }
}

extension View {
    /// Asks `prompt`'s question, then starts its workout with the lifter's answer: true to adjust.
    func returnWeightsAlert(_ prompt: Binding<ReturnWeightsPrompt?>, start: @escaping (Workout, Bool) -> Void) -> some View {
        alert(
            LiftReturn.title,
            isPresented: Binding(get: { prompt.wrappedValue != nil }, set: { if !$0 { prompt.wrappedValue = nil } }),
            presenting: prompt.wrappedValue
        ) { asked in
            Button("No", role: .cancel) { start(asked.workout, false) }
            Button("Yes") { start(asked.workout, true) }
        } message: { asked in
            Text(LiftReturn.question(weeks: asked.weeks))
        }
    }
}
