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

    var body: some View {
        Button(action: startWorkout) {
            Text(workout.status == .active ? "Resume" : "Start Workout")
                .font(.title3)
                .frame(maxWidth: .infinity, minHeight: 40)
        }
        .buttonStyle(.glassProminent)
    }

    private func startWorkout() {
        guard !isOpening else { return }
        let isStarting = workout.status == .planned && workout.locked
        if isStarting {
            HintOccasion.workoutStarted(weekNumber: program.weekNumber(containing: workout), workout: workout)
            program.prepareToStart(workout)
            workout.startAndCascade()
            modelContext.saveTraced("workout started")
        }
        isOpening = true
        Task {
            // Health asks here, the first time, rather than in the middle of a set.
            if isStarting, HealthAccess.isAvailable {
                try? await HealthAccess.request()
                await LiftingLevel.refreshFromHealth()
            }
            WorkoutMirroring.shared.openOnWatch()
            router.showSession(program)
            isOpening = false
        }
    }
}
