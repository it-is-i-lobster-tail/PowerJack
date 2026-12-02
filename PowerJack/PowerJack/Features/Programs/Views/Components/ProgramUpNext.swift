//
//  ProgramUpNext.swift
//  PowerJack
//
//  The workout the lifter does next: where it sits in the program, its exercises, and Start or Resume.
//

import SwiftData
import SwiftUI

struct ProgramUpNext: View {
    @Environment(ProgramsRouter.self) private var router
    @Environment(\.modelContext) private var modelContext

    /// Learned once the card appears; the defaults until then.
    @State private var pace = SetPace.defaults

    let program: Program
    let workout: Workout
    let startHint: (any Hint)?

    private var isInProgress: Bool { workout.status == .active }

    /// e.g. "Week 3 · Day 1", or "Travel Week 1 · Day 2" on a trip, with "(paused)" after it while the
    /// workout is paused.
    private var title: String {
        let day = workout.order + 1
        let title = program.travelTitle(for: workout)
            ?? program.weekNumber(containing: workout).map { "Week \($0) · Day \(day)" } ?? "Day \(day)"
        return workout.isPaused ? "\(title) (paused)" : title
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutMetrics.compactSpacing) {
            Text(isInProgress ? "In progress" : "Up next")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isInProgress ? .green : .secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title2.bold())

                if let estimate {
                    Label(estimate, systemImage: "clock")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 6) {
                ForEach(workout.workoutExercises) { workoutExercise in
                    HStack {
                        Text(workoutExercise.shownExercise?.exerciseName ?? "Exercise")
                        Spacer()
                        Text(workoutExercise.isCardio
                             ? workoutExercise.cardioPlan?.title(unit: .current) ?? "Run"
                             : setCount(workoutExercise.workingSets.count))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .font(.subheadline)
                }
            }
            .padding(.vertical, LayoutMetrics.compactSpacing)

            ProgramStartWorkout(program: program, workout: workout)
                .popoverHint(startHint)

            if workout.status == .planned && !workout.workoutExercises.isEmpty {
                Button("Preview what’s next", systemImage: "list.bullet") {
                    router.showPreview(workout, in: program)
                }
                .buttonStyle(.borderless)
            }

            if let device = workout.inProgressElsewhere {
                Text("In progress on \(device)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(LayoutMetrics.sectionSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .powerJackGlassPanel()
        .task { pace = SetPace(learningFrom: modelContext) }
    }

    /// "About 1 hr 5 min" before the workout, "About 25 min left" during it. Nil for an empty day.
    private var estimate: String? {
        guard workout.workoutExercises.contains(where: { !$0.isDone }) else { return nil }
        if isInProgress {
            return "About \(Self.durationText(workout.estimatedTimeLeft(pace: pace))) left"
        }
        return "About \(Self.durationText(workout.estimatedDuration(pace: pace)))"
    }

    /// Rounded to the nearest 5 minutes, and never under 5: "45 min", "1 hr", "1 hr 15 min".
    static func durationText(_ seconds: TimeInterval) -> String {
        let minutes = max(5, Int((seconds / 300).rounded()) * 5)
        let hours = minutes / 60
        let rest = minutes % 60
        switch (hours, rest) {
        case (0, _): return "\(rest) min"
        case (_, 0): return "\(hours) hr"
        default: return "\(hours) hr \(rest) min"
        }
    }

    private func setCount(_ count: Int) -> String {
        count == 1 ? "1 set" : "\(count) sets"
    }
}
