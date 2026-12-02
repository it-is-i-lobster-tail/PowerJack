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
        // A strength lift shows its sets in short under Working Sets instead.
        if workoutExercise.liftSchemeText == nil, aim != nil || note != nil {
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

    private var aim: String? {
        guard let target = workoutExercise.rirTarget else { return nil }
        // A hold's reps left are time left: 2 reps is 0:10.
        let timed = workoutExercise.isTimed
        let reps = HoldTime.countText(target, timed: timed)
        if workoutExercise.programWeek?.weekKind == .deload {
            return "Aim: at least \(timed ? reps : "\(target) reps") left on every set"
        }
        if target == 0 {
            return "Last set: to failure (optional)"
        }
        // A Strengthen top set carries the aim; its back-offs follow from how it went.
        if workoutExercise.strengthRole != nil, workoutExercise.topSets > 0 {
            return "Aim: \(reps) left on your top set"
        }
        return "Aim: \(reps) left on your last set"
    }

    /// The note explains the planned exercise's weights, so a one-time substitute leaves it out.
    private var note: String? {
        guard workoutExercise.substitute == nil, let note = workoutExercise.progressionNote else { return nil }
        return WeightUnit.current.showingWeights(in: note)
    }
}
