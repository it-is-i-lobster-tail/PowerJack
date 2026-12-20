//
//  ProgramDaySummary.swift
//  PowerJack
//
//  The sheet a tapped day in the Progress grid opens: what was done that day, or what's planned for it.
//

import SwiftData
import SwiftUI

/// A day tapped in the Progress grid.
struct ProgramDay: Identifiable {
    let id = UUID()
    /// "Week 2 · Day 1", or "Travel Week 1 · Day 2" on a trip.
    let title: String
    /// The program, or travel plan, the day belongs to.
    let plan: Program
    /// Week 1 on, in `plan`.
    let week: Int
    /// Day 1 is 0.
    let dayIndex: Int
    /// Nil for a week the program hasn't written yet.
    let workout: Workout?
    let isNext: Bool
}

struct ProgramDaySummary: View {
    let program: Program
    let day: ProgramDay

    @Environment(ProgramsRouter.self) private var router
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppSettings.Key.weightUnit) private var unit = WeightUnit.deviceDefault
    @State private var pace = SetPace.defaults
    @State private var isAskingToDoNow = false
    @State private var returnPrompt: ReturnWeightsPrompt?

    private struct Row: Identifiable {
        let id: Int
        let name: String
        let details: [String]
    }

    private var isDone: Bool { day.workout?.status == .complete }

    /// The workout up next, when this day is a later one this week that can be done now instead.
    private var upNext: Workout? { day.workout.flatMap(program.upNext(before:)) }

    private func dayNumber(of workout: Workout) -> Int {
        (program.ownWeek(containing: workout)?.workouts.firstIndex { $0 === workout } ?? 0) + 1
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: LayoutMetrics.sectionSpacing) {
                    ForEach(rows) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.name)
                                .font(.headline)
                            ForEach(row.details, id: \.self) { detail in
                                Text(detail)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }

                    if day.workout == nil {
                        Text("Sets and weights are planned once Week \(day.week - 1) is done.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(LayoutMetrics.sectionSpacing)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle(day.title)
            .navigationSubtitle(subtitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
            .safeAreaBar(edge: .bottom, spacing: 0) {
                if isDone, let workout = day.workout {
                    Button {
                        dismiss()
                        router.showWorkout(workout, in: program)
                    } label: {
                        Text("Open Workout")
                            .font(.title3)
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.glass)
                    .padding(LayoutMetrics.sectionSpacing)
                } else if let next = upNext, let workout = day.workout {
                    Button {
                        isAskingToDoNow = true
                    } label: {
                        Text("Do Workout Now")
                            .font(.title3)
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.glassProminent)
                    .padding(LayoutMetrics.sectionSpacing)
                    // An alert sits in the middle of the screen, so it reads the same at any sheet height.
                    .alert("Do Day \(day.dayIndex + 1) now?", isPresented: $isAskingToDoNow) {
                        Button("Swap Days for Good") {
                            open(program.swapForGood(workout))
                        }
                        Button("Just This Week") {
                            open(program.swapForThisWeek(workout))
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Day \(dayNumber(of: next)) is up next.")
                    }
                }
            }
        }
        // On the sheet rather than the button, so it can follow the Do Workout Now alert.
        .returnWeightsAlert($returnPrompt) { workout, adjusting in
            start(workout, adjustingForReturn: adjusting)
        }
        .presentationDetents([.medium, .large])
        // A swipe scrolls the list at the medium height too, so its last row can clear the button bar.
        .presentationContentInteraction(.scrolls)
        .task { pace = SetPace(learningFrom: modelContext) }
    }

    /// Closes the sheet and starts `workout` the way Start Workout does, asking first when its lifts are back
    /// after a long gap.
    private func open(_ workout: Workout?) {
        guard let workout else { return }
        if let prompt = ReturnWeightsPrompt(for: workout) {
            returnPrompt = prompt
            return
        }
        start(workout, adjustingForReturn: false)
    }

    private func start(_ workout: Workout, adjustingForReturn: Bool) {
        dismiss()
        Task {
            await ProgramStartWorkout.open(workout, in: program, context: modelContext, router: router, adjustingForReturn: adjustingForReturn)
        }
    }

    /// "Done · Mon, Nov 30 · 52 min", "Up next · About 50 min", or "Planned".
    private var subtitle: String {
        guard let workout = day.workout else { return "Planned" }
        switch workout.status {
        case .complete:
            var parts = ["Done"]
            if let ended = workout.endedAt {
                parts.append(ended.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
            }
            if let duration = workout.duration() { parts.append(Workout.durationText(duration)) }
            return parts.joined(separator: " · ")
        case .active:
            return "In progress"
        default:
            let label = day.isNext ? "Up next" : "Planned"
            guard workout.workoutExercises.contains(where: { !$0.isDone }) else { return label }
            return "\(label) · About \(Workout.durationText(workout.estimatedTimeLeft(pace: pace)))"
        }
    }

    private var rows: [Row] {
        guard let workout = day.workout else {
            // An unwritten week follows the last week written, so its days have the same exercises.
            let written = day.plan.programWeeks.last { $0.workouts.indices.contains(day.dayIndex) }
            let exercises = written?.workouts[day.dayIndex].workoutExercises ?? []
            return exercises.map { Row(id: $0.order, name: name(of: $0), details: []) }
        }
        return workout.workoutExercises.map { entry in
            Row(id: entry.order, name: name(of: entry), details: details(of: entry, done: isDone))
        }
    }

    private func name(of entry: WorkoutExercise) -> String {
        entry.shownExercise?.exerciseName ?? "Exercise"
    }

    /// One line for each weight, "225 lb × 5, 5, 5": what was lifted once the day is done, before then
    /// what's planned.
    private func details(of entry: WorkoutExercise, done: Bool) -> [String] {
        if entry.isCardio { return [entry.cardioPlan?.title(unit: unit) ?? "Run"] }
        let sets = done
            ? entry.workingSets.filter { $0.status == .complete }.map { ($0.weightTenthsPounds, $0.reps) }
            : entry.workingSets.filter { !$0.isDone }.map { ($0.weightTenthsPlannedPounds, $0.repsPlanned) }
        guard !sets.isEmpty else { return [done ? "Skipped" : setCount(entry.workingSets.count)] }

        let timed = entry.shownExercise?.isTimed == true
        var groups: [(weight: Int?, reps: [Int?])] = []
        for (weight, reps) in sets {
            if let last = groups.last, last.weight == weight {
                groups[groups.count - 1].reps.append(reps)
            } else {
                groups.append((weight, [reps]))
            }
        }
        return groups.map { group in
            let weight = group.weight.flatMap { $0 > 0 ? "\(unit.format(tenthsPounds: $0)) \(unit.symbol)" : nil }
            // Week 1 of a new program has no reps to aim for yet: "2 sets at 220 lb".
            guard group.reps.contains(where: { $0 != nil }) else {
                return [setCount(group.reps.count), weight].compactMap(\.self).joined(separator: " at ")
            }
            let reps = group.reps.map { $0.map { HoldTime.repsText($0, timed: timed) } ?? "–" }.joined(separator: ", ")
            guard let weight else { return timed ? reps : "\(reps) reps" }
            return "\(weight) × \(reps)"
        }
    }

    private func setCount(_ count: Int) -> String {
        count == 1 ? "1 set" : "\(count) sets"
    }
}
