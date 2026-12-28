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
    var records: WorkoutSummaryRecords?
    let onContinue: () -> Void
    @Environment(\.colorScheme) private var scheme
    /// Coming back from a record's page shows the summary again, without the buzz.
    @State private var hasBuzzed = false

    var body: some View {
        content
            .traceScreen("Exercise Summary")
            .task { await buzz() }
    }

    /// One success tap for a finished workout. A personal record builds up to it with three strong taps.
    private func buzz() async {
        guard !hasBuzzed else { return }
        hasBuzzed = true
        if let records, !records.entries.isEmpty {
            let impact = UIImpactFeedbackGenerator(style: .heavy)
            for _ in 0..<3 {
                impact.impactOccurred()
                try? await Task.sleep(for: .seconds(0.12))
                guard !Task.isCancelled else { return }
            }
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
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

                if let records, !records.entries.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(records.entries.count == 1 ? "1 personal record" : "\(records.entries.count) personal records",
                              systemImage: "trophy.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                        records.rows(limit: 2)
                        if records.entries.count > 2 {
                            NavigationLink {
                                records.allRecordsPage
                            } label: {
                                Text("Show \(records.entries.count - 2) more")
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                    }
                    .padding(16)
                    .powerJackGroupedCard()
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


struct WorkoutSummaryRecords {
    let entries: [LiftRecord]
    private let history: StudyHistory

    init(workout: String, history: StudyHistory) {
        self.history = history
        let keys = Set(history.sessions.lazy.filter { $0.workout == workout }.map(\.key))
        entries = LiftRecord.all(in: history.sessions.filter { keys.contains($0.key) })
            .filter { $0.workout == workout }
            .sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                if order != .orderedSame { return order == .orderedAscending }
                return ($0.key, $0.reps, $0.load) < ($1.key, $1.reps, $1.load)
            }
    }

    @ViewBuilder
    func rows(limit: Int) -> some View {
        let groups = Dictionary(grouping: entries.prefix(limit), by: \.key)
        let keys = entries.prefix(limit).map(\.key).reduce(into: [String]()) { keys, key in
            if keys.last != key { keys.append(key) }
        }
        ForEach(keys, id: \.self) { key in
            if let records = groups[key], let first = records.first {
                if key != keys.first { Divider() }
                NavigationLink {
                    liftPage(key)
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(first.name).font(.body.weight(.semibold))
                            ForEach(records) { record in
                                HStack {
                                    Text(record.setLabel(unit: history.unit))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(record.improvementLabel(unit: history.unit))
                                        .fontWeight(.semibold)
                                }
                                .font(.subheadline.monospacedDigit())
                            }
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .padding(.top, 5)
                    }
                    .foregroundStyle(.primary)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }

    var allRecordsPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("\(entries.count) new records this workout")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 12) {
                    rows(limit: entries.count)
                }
                .padding(16)
                .powerJackGroupedCard()
            }
            .padding(16)
        }
        .navigationTitle("Personal records")
        .toolbarVisibility(.hidden, for: .tabBar)
    }

    private func liftPage(_ key: String) -> some View {
        LiftPage(lift: LiftSummary(key: key, sessions: history.sessions, today: history.today,
                                   calendar: history.calendar, seconds: history.setSeconds(forExercise: key)),
                 unit: history.unit, workoutRecords: entries.filter { $0.key == key })
            .toolbarVisibility(.hidden, for: .tabBar)
    }
}
