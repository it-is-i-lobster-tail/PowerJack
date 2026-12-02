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

    private let unit = WeightUnit.current
    /// The exercise's load step from My Gym, such as 10 lb for a barbell, so every choice is one it can plan with.
    private let step: Double

    init(workoutExercise: WorkoutExercise, onConfirmed: @escaping () -> Void) {
        self.workoutExercise = workoutExercise
        self.onConfirmed = onConfirmed
        _asksLevel = State(initialValue: !LiftingLevel.isKnown(in: workoutExercise.exercise?.modelContext))
        let unit = WeightUnit.current
        let step = Self.loadStep(for: workoutExercise.exercise, in: unit)
        self.step = step
        let start = workoutExercise.liftMaxPounds.map { unit.value(fromTenthsPounds: Int($0 * 10)) } ?? (unit == .pounds ? 135 : 60)
        _steps = State(initialValue: min(max(Int((start / step).rounded()), 1), Self.stepCount(step, in: unit)))
    }

    /// The equipment's load step, or 5 lb / 2.5 kg for equipment without one.
    static func loadStep(for exercise: Exercise?, in unit: WeightUnit) -> Double {
        exercise.flatMap { StrengthLoadSteps.step(for: $0.equipment, in: unit) } ?? (unit == .pounds ? 5 : 2.5)
    }

    /// How many steps fit under the heaviest weight a set can log.
    private static func stepCount(_ step: Double, in unit: WeightUnit) -> Int {
        Int((unit.maxEntry / step).rounded(.down))
    }

    private var maxValue: Double { Double(steps) * step }

    private var maxText: String {
        "\(maxValue.formatted(.number.precision(.fractionLength(0...2)))) \(unit.symbol)"
    }

    private var maxPounds: Double {
        Double(unit.tenthsPounds(from: maxValue)) / 10
    }

    var body: some View {
        if asksLevel {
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
            Picker("Max", selection: $steps) {
                ForEach(1...Self.stepCount(step, in: unit), id: \.self) { count in
                    Text("\((Double(count) * step).formatted(.number.precision(.fractionLength(0...2)))) \(unit.symbol)")
                        .font(.title2.bold())
                        .monospacedDigit()
                        .tag(count)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 150)

            Button {
                confirm(maxPounds)
            } label: {
                Text("Use \(maxText)")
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
