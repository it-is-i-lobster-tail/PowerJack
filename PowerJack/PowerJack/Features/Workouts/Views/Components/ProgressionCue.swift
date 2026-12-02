//
//  ProgressionCue.swift
//  PowerJack
//
//  The planner's aim for the last set (or a Strengthen top set) and why the plan changed, under an exercise's name.
//

import SwiftUI

struct ProgressionCue: View {
    let workoutExercise: WorkoutExercise

    var body: some View {
        if aim != nil || note != nil {
            VStack(spacing: 2) {
                if let aim {
                    Text(aim)
                        .font(.subheadline.weight(.semibold))
                }
                if let note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, LayoutMetrics.sectionSpacing)
            .padding(.top, LayoutMetrics.compactSpacing)
        }
    }

    private var aim: String? { workoutExercise.aimText }

    /// The note explains the planned exercise's weights, so a one-time substitute leaves it out.
    private var note: String? {
        guard workoutExercise.substitute == nil, let note = workoutExercise.progressionNote else { return nil }
        return WeightUnit.current.showingWeights(in: note)
    }
}
