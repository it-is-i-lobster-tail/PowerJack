//
//  RepMaxSheet.swift
//  PowerJack
//
//  Opened from the workout header pill: the exercise's one-rep max, pinned on top, and its best weight
//  for each rep count in its rep range. Estimated weights are gray and marked "Est."
//

import SwiftUI

struct RepMaxSheet: View {
    let exercise: Exercise

    @State private var maxes: RepMaxes?
    private let unit = WeightUnit.current

    var body: some View {
        VStack(spacing: 0) {
            header
            if let maxes {
                if maxes.rows.isEmpty {
                    ContentUnavailableView(
                        "No Lifts Yet",
                        systemImage: "dumbbell",
                        description: Text("Log a set and your best weights show up here.")
                    )
                } else {
                    list(maxes)
                }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .task { maxes = RepMaxes(for: exercise, unit: unit) }
    }

    /// The exercise and its one-rep max. Stays put while the rep counts scroll.
    private var header: some View {
        VStack(spacing: 4) {
            Text(exercise.exerciseName)
                .font(.headline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let oneRepMax = maxes?.oneRepMax {
                Text(weightText(oneRepMax))
                    .font(.largeTitle.bold())
                    .monospacedDigit()
                Text("1 Rep Max")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func list(_ maxes: RepMaxes) -> some View {
        List {
            Section {
                ForEach(maxes.rows) { row in
                    RepMaxRow(row: row, weight: weightText(row.pounds))
                }
            } header: {
                Text("Best by Reps")
            } footer: {
                Text("Your best set for each rep count from the last \(RepMaxes.historyDays) days of training."
                     + (maxes.hasEstimates ? " Est. weights are estimated from your 1 rep max." : ""))
            }
        }
        .contentMargins(.top, 0, for: .scrollContent)
    }

    private func weightText(_ pounds: Double) -> String {
        "\(unit.format(tenthsPounds: Int((pounds * 10).rounded()))) \(unit.symbol)"
    }
}

private struct RepMaxRow: View {
    let row: RepMaxes.Row
    let weight: String

    var body: some View {
        HStack {
            Text(row.reps == 1 ? "1 rep" : "\(row.reps) reps")
            Spacer()
            if row.isEstimated {
                Text("Est.")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text(weight)
                .monospacedDigit()
                .foregroundStyle(row.isEstimated ? .secondary : .primary)
                .fontWeight(row.isEstimated ? .regular : .semibold)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.reps == 1 ? "1 rep" : "\(row.reps) reps"), \(row.isEstimated ? "estimated " : "")\(weight)")
    }
}
