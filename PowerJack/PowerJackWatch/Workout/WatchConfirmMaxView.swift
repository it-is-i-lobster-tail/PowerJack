//
//  WatchConfirmMaxView.swift
//  PowerJackWatch
//
//  The first time a program reaches a strength exercise, the lifter confirms the max its weights come from,
//  or works up by feel, as on the iPhone. With nothing to say how long they've been lifting, it asks that first.
//

import SwiftData
import SwiftUI

struct WatchConfirmMaxView: View {
    @Environment(WatchSync.self) private var sync
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var crownFocused: Bool

    let workoutExercise: WorkoutExercise
    let onConfirmed: () -> Void

    /// The max on screen, counted in load steps. A Double, since the Digital Crown turns it.
    @State private var steps: Double
    @State private var showsHowTo = false
    /// Asked once, before the max, when nothing says how long they've been lifting.
    @State private var asksLevel: Bool
    /// Set once they answer, here or on the iPhone.
    @AppStorage(AppSettings.Key.liftingSince) private var liftingSince: Double?

    private let scale: MaxWheel.Scale

    init(workoutExercise: WorkoutExercise, onConfirmed: @escaping () -> Void) {
        self.workoutExercise = workoutExercise
        self.onConfirmed = onConfirmed
        _asksLevel = State(initialValue: !LiftingLevel.isKnown(in: workoutExercise.exercise?.modelContext))
        let scale = MaxWheel.Scale(for: workoutExercise.exercise)
        self.scale = scale
        _steps = State(initialValue: Double(scale.steps(nearest: workoutExercise.liftMaxPounds)))
    }

    private var step: Int { Int(steps.rounded()) }

    var body: some View {
        Group {
            if asksLevel && liftingSince == nil {
                levelQuestion
            } else if showsHowTo {
                howTo
            } else {
                maxQuestion
            }
        }
        .interactiveDismissDisabled()
        .toolbar(.hidden, for: .navigationBar)
    }

    private var levelQuestion: some View {
        List {
            Section {
                ForEach(LiftingLevel.allCases) { level in
                    Button(level.howLong) {
                        sync.perform { $0.chooseLevel(level, before: workoutExercise) }
                        withAnimation { asksLevel = false }
                    }
                }
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("How long have you been lifting?")
                        .font(.headline)
                    Text("Sets how fast your strength lifts get heavier.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .textCase(nil)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var maxQuestion: some View {
        ScrollView {
            VStack(spacing: 6) {
                VStack(spacing: 2) {
                    Text(workoutExercise.exercise?.exerciseName ?? "Strength Exercise")
                        .font(.headline)
                    Text(workoutExercise.liftMaxPounds == nil
                         ? "About how much could you lift once?"
                         : "Your max, from your history. Is it about right?")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

                dial

                Button {
                    confirm(scale.pounds(step))
                } label: {
                    Text("Use \(scale.text(step))")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)

                Button("I Don't Know") {
                    withAnimation { showsHowTo = true }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .frame(minHeight: 44)
            }
        }
        .onAppear { crownFocused = true }
        // A notification or lowering the wrist can take the crown away. Coming back gives it back.
        .onChange(of: scenePhase) {
            if scenePhase == .active { crownFocused = true }
        }
    }

    /// The max, turned with the Digital Crown in the equipment's load step.
    private var dial: some View {
        HStack {
            adjustmentButton(increasing: false)
            Text(scale.text(step))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
                .frame(maxWidth: .infinity)
                .focusable()
                .focused($crownFocused)
                .digitalCrownRotation($steps, from: 1, through: Double(scale.count), by: 1,
                                      sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
                .accessibilityLabel("Max")
                .accessibilityValue(scale.text(step))
                .accessibilityHint("Turn the Digital Crown to adjust")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: adjust(by: 1)
                    case .decrement: adjust(by: -1)
                    @unknown default: break
                    }
                }
            adjustmentButton(increasing: true)
        }
    }

    private func adjustmentButton(increasing: Bool) -> some View {
        Button {
            adjust(by: increasing ? 1 : -1)
            crownFocused = true
        } label: {
            Image(systemName: increasing ? "plus" : "minus")
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.small)
        .frame(width: 44, height: 44)
        .disabled(increasing ? step >= scale.count : step <= 1)
        .accessibilityLabel(increasing ? "Increase" : "Decrease")
    }

    private var howTo: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Work up to it today")
                    .font(.headline)
                Text("Do sets of 5, adding weight each time, until 5 reps feels hard with about 1 rep left. Then do all 3 working sets at that weight. Your next weights come from what you log.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    confirm(nil)
                } label: {
                    Text("Work Up by Feel")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .frame(maxWidth: .infinity)
                Button("Back") {
                    withAnimation { showsHowTo = false }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func adjust(by change: Int) {
        steps = Double(min(scale.count, max(1, step + change)))
    }

    private func confirm(_ pounds: Double?) {
        sync.perform { $0.confirmMax(of: workoutExercise, pounds: pounds) }
        onConfirmed()
    }
}
