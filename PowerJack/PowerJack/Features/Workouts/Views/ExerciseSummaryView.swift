//
//  ExerciseSummaryView.swift
//  PowerJack
//
//  Shown after a workout is finished: the total workout time, and completed sets
//  per muscle as bars that grow in one row at a time.
//

import SwiftUI

struct ExerciseSummaryView: View {
    /// Sorted most sets first, as `Workout.completedSetsByMuscle` returns them.
    let setCounts: [MuscleSetCount]
    /// `nil` for workouts started before workouts were timed.
    var duration: TimeInterval?
    let onContinue: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        content.traceScreen("Exercise Summary")
    }

    @ViewBuilder
    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LayoutMetrics.sectionSpacing) {
                Text("Workout complete!")
                    .font(.largeTitle.bold())

                if let duration {
                    WorkoutTimeCard(title: "Total workout time", duration: duration)
                }

                Text("Today you did")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.secondary)

                MuscleBarChart(
                    bars: setCounts.map { MuscleBar(muscle: $0.muscle, value: $0.sets, color: ChartPalette.primary(scheme)) },
                    reveal: .rowByRow,
                    fractionDigits: 1,
                    unit: { $0 == 1 ? "set" : "sets" }
                )
                .padding(.top, LayoutMetrics.compactSpacing)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(LayoutMetrics.sectionSpacing)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            Button(action: onContinue) {
                Text("Done")
                    .font(.title3)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.glassProminent)
            .padding(LayoutMetrics.sectionSpacing)
        }
    }
}

#Preview("ExerciseSummaryView") {
    ExerciseSummaryView(
        setCounts: [
            MuscleSetCount(muscle: .chest, sets: 6),
            MuscleSetCount(muscle: .back, sets: 3),
            MuscleSetCount(muscle: .biceps, sets: 3.5),
            MuscleSetCount(muscle: .triceps, sets: 1),
            MuscleSetCount(muscle: .forearms, sets: 0.5),
        ],
        duration: 3125,
        onContinue: {}
    )
}
