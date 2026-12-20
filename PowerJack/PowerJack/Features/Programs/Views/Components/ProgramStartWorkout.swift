//
//  ProgramStartWorkout.swift
//  PowerJack
//
//  Created on 6/29/26.
//

import SwiftData
import SwiftUI

struct ProgramStartWorkout: View {
    let program: Program
    let workout: Workout

    @Environment(\.modelContext) private var modelContext
    @Environment(ProgramsRouter.self) private var router
    @State private var isOpening = false
    @State private var returnPrompt: ReturnWeightsPrompt?

    var body: some View {
        Button(action: startWorkout) {
            Text(workout.status == .active ? "Resume" : "Start Workout")
                .font(.title3)
                .frame(maxWidth: .infinity, minHeight: 40)
        }
        .buttonStyle(.glassProminent)
        .returnWeightsAlert($returnPrompt) { workout, adjusting in
            open(workout, adjustingForReturn: adjusting)
        }
    }

    private func startWorkout() {
        guard !isOpening else { return }
        // Back after a long gap: ask first whether the weights should allow for it.
        if let prompt = ReturnWeightsPrompt(for: workout) {
            returnPrompt = prompt
            return
        }
        open(workout, adjustingForReturn: false)
    }

    private func open(_ workout: Workout, adjustingForReturn: Bool) {
        guard !isOpening else { return }
        isOpening = true
        Task {
            await Self.open(workout, in: program, context: modelContext, router: router, adjustingForReturn: adjustingForReturn)
            isOpening = false
        }
    }

    /// Starts `workout` if it hasn't started, then opens it, here and on the watch. `adjustingForReturn` plans
    /// lifts back after a long gap for the time away (see `LiftReturn`).
    static func open(_ workout: Workout, in program: Program, context: ModelContext, router: ProgramsRouter, adjustingForReturn: Bool = false) async {
        let isStarting = workout.status == .planned && workout.locked
        if isStarting {
            HintOccasion.workoutStarted(weekNumber: program.weekNumber(containing: workout), workout: workout)
            LiftReturn.$adjusting.withValue(adjustingForReturn) {
                program.prepareToStart(workout)
            }
            workout.startAndCascade()
            context.saveTraced("workout started")
        }
        // Health asks here, the first time, rather than in the middle of a set.
        if isStarting, HealthAccess.isAvailable {
            try? await HealthAccess.request()
            await LiftingLevel.refreshFromHealth()
        }
        WorkoutMirroring.shared.openOnWatch()
        router.showSession(program)
    }
}
