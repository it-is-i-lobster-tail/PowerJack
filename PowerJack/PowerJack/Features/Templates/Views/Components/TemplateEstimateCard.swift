//
//  TemplateEstimateCard.swift
//  PowerJack
//
//  How long the template's next workout should take: the running program's next workout,
//  or Day 1 when no program runs it.
//

import SwiftData
import SwiftUI

struct TemplateEstimateCard: View {
    @Environment(\.modelContext) private var modelContext

    let draft: TemplateProgramDraft
    /// The next workout of a program running this template, if there is one.
    let nextWorkout: Workout?
    let boxHeight: CGFloat

    /// Learned from logged sets once the card appears; the defaults until then.
    @State private var pace = SetPace.defaults

    private var estimate: (seconds: TimeInterval, detail: LocalizedStringKey)? {
        if let nextWorkout, !nextWorkout.workoutExercises.isEmpty {
            return nextWorkout.status == .active
                ? (nextWorkout.estimatedTimeLeft(pace: pace), "Left in the workout in progress")
                : (nextWorkout.estimatedDuration(pace: pace), "Next workout")
        }
        guard let day = draft.templateWorkoutDraftsValue.first(where: \.enabled),
              let seconds = day.estimatedDuration(pace: pace)
        else { return nil }
        return (seconds, "Day 1")
    }

    var body: some View {
        if let estimate {
            FormFieldLabel(
                systemImage: "clock",
                title: "About \(Workout.durationText(estimate.seconds))",
                detail: estimate.detail
            )
            .padding(.horizontal, LayoutMetrics.sectionSpacing)
            .frame(maxWidth: .infinity, minHeight: boxHeight, maxHeight: boxHeight)
            .powerJackGlassCard()
            .task { pace = SetPace(learningFrom: modelContext) }
        }
    }
}
