//
//  FinishWorkoutDialog.swift
//  PowerJack
//
//  The question asked before finishing a workout with sets still unlogged, on the iPhone and the watch.
//

import SwiftUI

extension View {
    /// Asks before finishing with `remainingSets` unlogged, since finishing skips them.
    func finishWorkoutDialog(isPresented: Binding<Bool>, remainingSets: Int, onFinish: @escaping () -> Void) -> some View {
        confirmationDialog(
            "\(remainingSets) \(remainingSets == 1 ? "set isn't" : "sets aren't") logged",
            isPresented: isPresented,
            titleVisibility: .visible
        ) {
            Button("Skip and Finish", role: .destructive, action: onFinish)
        } message: {
            Text("Unlogged sets are skipped when the workout finishes.")
        }
    }
}
