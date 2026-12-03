//
//  Feedback.swift
//  PowerJack
//
//  Created by trogdor on 7/15/26.
//

import SwiftData
import SwiftUI

struct Feedback: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Bindable var workoutExercise: WorkoutExercise
    let onFinished: () -> Void
    @State private var draft: FeedbackDraft

    init(workoutExercise: WorkoutExercise, onFinished: @escaping () -> Void) {
        self.workoutExercise = workoutExercise
        self.onFinished = onFinished
        _draft = State(initialValue: FeedbackDraft(for: workoutExercise))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 4) {
                    // The exercise's name is the title, so the lifter always knows what they're rating.
                    Text(workoutExercise.shownExercise?.exerciseName ?? "Exercise Feedback")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("Your answers set next week's weight, reps, and sets.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if draft.asksTopSet {
                    FeedbackScaleSection(
                        title: "Top Set",
                        subheading: "How many more good reps could you have done on your top set?",
                        selection: $draft.topSetRepsInReserve
                    )
                }

                if draft.ratesRepsInReserve, workoutExercise.isTimed {
                    // A hold's reps left are 5 seconds each, so it asks for time left.
                    FeedbackScaleSection(
                        title: "Time Left",
                        subheading: "How much longer could you have held your last set with good form?",
                        selection: Binding(
                            get: { draft.repsInReserve.map(HoldReserve.init) },
                            set: { draft.repsInReserve = $0?.repsInReserve }
                        )
                    )
                } else if draft.ratesRepsInReserve {
                    FeedbackScaleSection(
                        title: "Reps Left",
                        subheading: "How many more good reps could you have done on your last set?",
                        selection: $draft.repsInReserve
                    )
                } else {
                    FeedbackScaleSection(
                        title: "Level of Effort",
                        subheading: "How difficult was this exercise to perform?",
                        selection: $draft.levelOfEffort
                    )
                }

                FeedbackScaleSection(
                    title: "Level of Pain",
                    subheading: "Pushing muscles is good, pain is not.",
                    selection: $draft.levelOfPain
                )
            }
            .padding(.vertical, 28)
        }
        .scrollBounceBehavior(.basedOnSize)
        // The last answer saves and moves on straight away.
        .onChange(of: draft.canSave) { wasComplete, isComplete in
            if isComplete, !wasComplete { saveFeedback() }
        }
    }

    private func saveFeedback() {
        guard let newFeedback = draft.makeFeedback() else { return }

        // The exercise stays open, so the lifter can still add a set before finishing the workout.
        workoutExercise.answerFeedback(newFeedback, topSet: draft.topSetRepsInReserve)
        modelContext.saveTraced("feedback answered")
        dismiss()
        onFinished()
    }
}

/// Reps left on a hold, shown as time: each rep left is 5 more seconds.
private struct HoldReserve: ScaleSelectorOption {
    let repsInReserve: RepsInReserve

    init(_ repsInReserve: RepsInReserve) { self.repsInReserve = repsInReserve }
    init?(rawValue: Int) { guard let reps = RepsInReserve(rawValue: rawValue) else { return nil }; self.init(reps) }

    static var allCases: [HoldReserve] { RepsInReserve.allCases.map(HoldReserve.init) }
    var rawValue: Int { repsInReserve.rawValue }
    var valueText: String {
        HoldTime.text(reps: rawValue) + (repsInReserve == .fiveOrMore ? "+" : "")
    }
    var label: String {
        switch repsInReserve {
        case .zero: "No time left"
        case .fiveOrMore: "\(HoldTime.text(reps: rawValue)) or more"
        default: "\(HoldTime.text(reps: rawValue)) left"
        }
    }
}

private struct FeedbackScaleSection<Option: ScaleSelectorOption>: View {
    let title: String
    let subheading: String
    @Binding var selection: Option?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(subheading)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ScaleSelector(selection: $selection)
        }
    }
}

#Preview("Feedback") {
    let scenario = PowerJackSeed.weekOneProgress()

    Feedback(
        workoutExercise: scenario.weekOneWorkouts[1].workoutExercises[0],
        onFinished: {}
    )
    .padding(.horizontal, LayoutMetrics.sectionSpacing)
    .modelContainer(scenario.container)
}
