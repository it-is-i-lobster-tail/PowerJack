//
//  CardioStepView.swift
//  PowerJack
//
//  A cardio step's page in a workout: the run waiting in Wind Run, or what it did.
//

import SwiftData
import SwiftUI

struct CardioStepView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @AppStorage(AppSettings.Key.weightUnit) private var weightUnit = WeightUnit.deviceDefault

    let workoutExercise: WorkoutExercise

    private var isOpen: Bool {
        workoutExercise.status == .active && workoutExercise.workoutValue?.status == .active
    }

    var body: some View {
        ScrollView {
            VStack(spacing: LayoutMetrics.sectionSpacing) {
                Image(systemName: icon)
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(workoutExercise.status == .complete ? Color.green : Color.accentColor)
                    .symbolRenderingMode(.hierarchical)
                    .accessibilityHidden(true)

                VStack(spacing: LayoutMetrics.compactSpacing) {
                    Text(workoutExercise.cardioPlan?.title(unit: weightUnit) ?? "Run")
                        .font(.title2.weight(.semibold))
                        .multilineTextAlignment(.center)
                    Text(statusLine)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .accessibilityElement(children: .combine)

                if isOpen {
                    if PowerJackRunBridge.isWindRunInstalled {
                        Button {
                            PowerJackRunBridge.handOff(
                                workoutExercise,
                                in: modelContext,
                                program: workoutExercise.workoutValue?.programWeekValue?.programValue
                            ) { openURL($0) }
                        } label: {
                            Label("Open Wind Run", systemImage: "figure.run")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.glassProminent)
                        .accessibilityHint("Opens this run in Wind Run")

                        Text("Run on your iPhone or Apple Watch. When you save the run, PowerJack picks up its time and distance and moves on.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    } else {
                        Text("Install Wind Run to run this step, or skip it from the menu.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
            }
            .padding(.horizontal, LayoutMetrics.sectionSpacing * 2)
            .padding(.top, 48)
            .frame(maxWidth: .infinity)
        }
    }

    private var icon: String {
        switch workoutExercise.status {
        case .complete: "checkmark.circle.fill"
        case .skipped, .stopped: "forward.end.circle"
        default: "figure.run.circle"
        }
    }

    private var statusLine: String {
        switch workoutExercise.status {
        case .complete:
            let result = workoutExercise.cardioResult.map { CardioPlan.resultText(seconds: $0.seconds, meters: $0.meters, unit: weightUnit) } ?? ""
            return result.isEmpty ? "Done" : result
        case .skipped, .stopped: return "Skipped"
        case .planned: return "Runs in Wind Run"
        case .active: return "Waiting in Wind Run"
        }
    }
}
