//
//  ConfirmMaxSheet.swift
//  PowerJack
//
//  The first time a program reaches a strength lift, the lifter confirms the max its weights come from,
//  or works up by feel when they don't know it. With no lifting history to go on, it first asks how long
//  they've been lifting (see `LiftingLevel`), once.
//

import SwiftData
import SwiftUI

struct ConfirmMaxSheet: View {
    @Environment(\.dismiss) private var dismiss

    let workoutExercise: WorkoutExercise
    let onConfirmed: () -> Void

    /// The max on screen, counted in load steps.
    @State private var steps: Int
    @State private var showsHowTo = false
    /// Asked once, before the max, when nothing says how long they've been lifting.
    @State private var asksLevel: Bool
    /// Set once they answer, here or on the watch.
    @AppStorage(AppSettings.Key.liftingSince) private var liftingSince: Double?

    private let scale: MaxWheel.Scale

    init(workoutExercise: WorkoutExercise, onConfirmed: @escaping () -> Void) {
        self.workoutExercise = workoutExercise
        self.onConfirmed = onConfirmed
        _asksLevel = State(initialValue: !LiftingLevel.isKnown(in: workoutExercise.exercise?.modelContext))
        let scale = MaxWheel.Scale(for: workoutExercise.exercise)
        self.scale = scale
        _steps = State(initialValue: scale.steps(nearest: workoutExercise.liftMaxPounds))
    }

    var body: some View {
        if asksLevel && liftingSince == nil {
            levelQuestion
        } else {
            maxQuestion
        }
    }

    private var levelQuestion: some View {
        VStack(spacing: LayoutMetrics.sectionSpacing) {
            VStack(spacing: 4) {
                Text("How long have you been lifting?")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("Sets how fast your strength lifts get heavier.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            VStack(spacing: LayoutMetrics.compactSpacing) {
                ForEach(LiftingLevel.allCases) { level in
                    Button {
                        LiftingLevel.choose(level)
                        withAnimation { asksLevel = false }
                    } label: {
                        Text(level.howLong)
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .padding(.vertical, 28)
    }

    private var maxQuestion: some View {
        VStack(spacing: LayoutMetrics.sectionSpacing) {
            VStack(spacing: 4) {
                Text(workoutExercise.exercise?.exerciseName ?? "Strength Lift")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(workoutExercise.liftMaxPounds == nil
                     ? "About how much could you lift once?"
                     : "Your max, from your history. Is it about right?")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if showsHowTo {
                howTo
            } else {
                picker
            }
        }
        .padding(.vertical, 28)
    }

    private var picker: some View {
        VStack(spacing: LayoutMetrics.sectionSpacing) {
            MaxWheel(steps: $steps, scale: scale)

            Button {
                confirm(scale.pounds(steps))
            } label: {
                Text("Use \(scale.text(steps))")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glassProminent)

            Button("I Don't Know") {
                withAnimation { showsHowTo = true }
            }
            .frame(minHeight: 44)
        }
    }

    private var howTo: some View {
        VStack(alignment: .leading, spacing: LayoutMetrics.sectionSpacing) {
            Text("Work up to it today")
                .font(.headline)
            Text("Do sets of 5, adding weight each time, until 5 reps feels hard with about 1 rep left. Then do all 3 working sets at that weight. Your next weights come from what you log.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                confirm(nil)
            } label: {
                Text("Work Up by Feel")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glassProminent)
            Button("Back") {
                withAnimation { showsHowTo = false }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    private func confirm(_ pounds: Double?) {
        workoutExercise.confirmLiftMax(pounds: pounds)
        dismiss()
        onConfirmed()
    }
}
