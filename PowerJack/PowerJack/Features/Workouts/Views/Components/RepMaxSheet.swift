//
//  RepMaxSheet.swift
//  PowerJack
//
//  Opened from the workout header pill: the exercise's one-rep max, pinned on top, and its best weight
//  for each rep count in its rep range. Estimated weights are gray and marked "Est." Edit sets the max on
//  the same wheel as the confirm sheet, and plans the weights not yet lifted from it.
//

import SwiftData
import SwiftUI

struct RepMaxSheet: View {
    @Environment(\.modelContext) private var modelContext

    let exercise: Exercise
    /// The max today's weights came from, shown when there's no other.
    var plannedMax: Double? = nil

    @State private var maxes: RepMaxes?
    /// The max on the wheel while the lifter changes it, counted in load steps. Nil when not editing.
    @State private var editingSteps: Int?
    private let unit = WeightUnit.current

    var body: some View {
        VStack(spacing: 0) {
            header
            if let maxes, editingSteps == nil {
                if maxes.rows.isEmpty {
                    ContentUnavailableView {
                        Label("No Lifts Yet", systemImage: "dumbbell")
                    } description: {
                        Text("Log a set or set your max, and your best weights show up here.")
                    } actions: {
                        Button("Set Your Max", action: startEditing)
                            .buttonStyle(.glass)
                    }
                } else {
                    list(maxes)
                }
            } else {
                Spacer()
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .task { load() }
    }

    /// The exercise and its one-rep max, or the wheel to change it. Stays put while the rep counts scroll.
    private var header: some View {
        VStack(spacing: 4) {
            Text(exercise.exerciseName)
                .font(.headline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            if let editingSteps {
                editor(editingSteps)
            } else if let oneRepMax = maxes?.oneRepMax {
                Text(weightText(oneRepMax))
                    .font(.largeTitle.bold())
                    .monospacedDigit()
                    .accessibilityLabel("\(weightText(oneRepMax)) 1 Rep Max")
                Text("1 Rep Max")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Button("Edit", action: startEditing)
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .padding(.top, 8)
                    .accessibilityLabel("Edit 1 Rep Max")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, LayoutMetrics.sectionSpacing)
        .padding(.top, 28)
        .padding(.bottom, 12)
    }

    private func editor(_ steps: Int) -> some View {
        let scale = MaxWheel.Scale(for: exercise, unit: unit)
        return VStack(spacing: LayoutMetrics.sectionSpacing) {
            Text("About how much could you lift once?")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            MaxWheel(steps: Binding(get: { editingSteps ?? steps }, set: { editingSteps = $0 }), scale: scale)
            Button {
                save(scale.pounds(steps))
            } label: {
                Text("Use \(scale.text(steps))")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glassProminent)
            Button("Cancel") {
                withAnimation { editingSteps = nil }
            }
            .frame(minHeight: 44)
        }
    }

    private func startEditing() {
        withAnimation { editingSteps = MaxWheel.Scale(for: exercise, unit: unit).steps(nearest: maxes?.oneRepMax) }
    }

    /// Sets the lifter's max, plans the weights not yet lifted from it, and shows the new estimates.
    private func save(_ pounds: Double) {
        exercise.changeMax(to: pounds, in: modelContext)
        withAnimation {
            editingSteps = nil
            load()
        }
    }

    private func load() {
        maxes = RepMaxes(for: exercise, plannedMax: plannedMax, unit: unit)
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
                     + (maxes.hasEstimates ? (maxes.isEntered
                        ? " Est. weights are estimated from the 1 rep max you set."
                        : " Est. weights are estimated from your 1 rep max.") : ""))
            }
        }
        .contentMargins(.top, 0, for: .scrollContent)
    }

    private func weightText(_ pounds: Double) -> String {
        "\(unit.format(tenthsPounds: WeightUnit.tenthsPounds(fromPounds: pounds))) \(unit.symbol)"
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
