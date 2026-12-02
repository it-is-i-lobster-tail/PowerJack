//
//  ConfirmMaxSheet.swift
//  PowerJack
//
//  The first time a program reaches a strength lift, the lifter confirms the max its weights come from,
//  or works up by feel when they don't know it.
//

import SwiftUI

struct ConfirmMaxSheet: View {
    @Environment(\.dismiss) private var dismiss

    let workoutExercise: WorkoutExercise
    let onConfirmed: () -> Void

    @State private var maxValue: Double
    @State private var showsHowTo = false

    private let unit = WeightUnit.current
    private var step: Double { unit == .pounds ? 5 : 2.5 }

    init(workoutExercise: WorkoutExercise, onConfirmed: @escaping () -> Void) {
        self.workoutExercise = workoutExercise
        self.onConfirmed = onConfirmed
        let unit = WeightUnit.current
        let step = unit == .pounds ? 5.0 : 2.5
        let start = workoutExercise.liftMaxPounds.map { unit.value(fromTenthsPounds: Int($0 * 10)) } ?? (unit == .pounds ? 135 : 60)
        _maxValue = State(initialValue: (start / step).rounded() * step)
    }

    private var maxPounds: Double {
        Double(unit.tenthsPounds(from: maxValue)) / 10
    }

    /// Today's working sets from the max on screen, such as "3 sets of 5 at 255 lb".
    private var workingText: String {
        guard let exercise = workoutExercise.exercise else { return "" }
        let day = workoutExercise.programWeek?.programValue.map { LiftPlanner.position(of: workoutExercise.programWeek, in: $0) }
            ?? LiftDay(block: 1, week: 1, deload: false)
        let sets = LiftPlanner.strengthPlan(maxPounds: maxPounds, at: day, exercise: exercise).working
        var groups: [(reps: Int?, tenths: Int?, count: Int)] = []
        for set in sets {
            if let last = groups.last, last.reps == set.reps, last.tenths == set.weightTenthsPounds {
                groups[groups.count - 1].count += 1
            } else {
                groups.append((set.reps, set.weightTenthsPounds, 1))
            }
        }
        return groups.map { group in
            let weight = group.tenths.map { "\(unit.format(tenthsPounds: $0)) \(unit.symbol)" } ?? ""
            return "\(group.count) \(group.count == 1 ? "set" : "sets") of \(group.reps ?? 0) at \(weight)"
        }.joined(separator: ", ")
    }

    var body: some View {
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
            HStack(spacing: 24) {
                stepButton("minus", by: -step)
                Text("\(maxValue.formatted(.number.precision(.fractionLength(0...1)))) \(unit.symbol)")
                    .font(.largeTitle.bold())
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .frame(minWidth: 140)
                stepButton("plus", by: step)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Max")
            .accessibilityValue("\(maxValue.formatted()) \(unit.symbol)")
            .accessibilityAdjustableAction { direction in
                adjust(by: direction == .increment ? step : -step)
            }

            Text("Today: \(workingText)")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Button {
                confirm(maxPounds)
            } label: {
                Text("Use \(maxValue.formatted()) \(unit.symbol)")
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

    private func stepButton(_ symbol: String, by amount: Double) -> some View {
        Button {
            adjust(by: amount)
        } label: {
            Image(systemName: symbol)
                .font(.title2.bold())
                .frame(width: 52, height: 52)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .buttonRepeatBehavior(.enabled)
        .accessibilityHidden(true)
    }

    private func adjust(by amount: Double) {
        withAnimation { maxValue = min(max(maxValue + amount, step), unit.maxEntry) }
    }

    private func confirm(_ pounds: Double?) {
        workoutExercise.confirmLiftMax(pounds: pounds)
        dismiss()
        onConfirmed()
    }
}
