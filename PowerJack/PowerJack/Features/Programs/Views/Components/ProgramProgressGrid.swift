//
//  ProgramProgressGrid.swift
//  PowerJack
//
//  Created on 6/29/26.
//

import SwiftData
import SwiftUI

/// The whole program at a glance, laid out like a calendar: weeks down, days across.
struct ProgramProgressGrid: View {
    let program: Program

    @Environment(ProgramsRouter.self) private var router
    @Environment(\.modelContext) private var modelContext
    @Namespace private var weekLabels
    /// Trails `currentWeek` so the pill can slide there each time the grid is shown.
    @State private var highlightedWeek: Int?
    /// The skipped workout whose Restore prompt is showing.
    @State private var workoutToRestore: Workout?

    /// The week of the workout to resume or start next. Nil unless the program is active.
    private var currentWeek: Int? {
        program.nextWorkout.flatMap { program.weekNumber(containing: $0) }
    }

    var body: some View {
        let days = max(1, program.workoutsPerWeek)
        let nextWorkout = program.nextWorkout

        VStack(alignment: .leading, spacing: LayoutMetrics.compactSpacing) {
            Text("Progress")
                .font(.headline)

            Grid(horizontalSpacing: LayoutMetrics.compactSpacing, verticalSpacing: 6) {
                GridRow {
                    Color.clear
                        .gridCellUnsizedAxes([.horizontal, .vertical])
                    ForEach(1...days, id: \.self) { day in
                        Text("Day \(day)")
                            .frame(maxWidth: .infinity)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                travelBands(after: -1, columns: days + 1)

                ForEach(program.programWeeks) { programWeek in
                    let week = programWeek.order + 1
                    // Later weeks have no workouts until the program gets there, so they show as planned.
                    let workouts = programWeek.workouts

                    GridRow {
                        Text("Wk \(week)")
                            .font(.caption)
                            .foregroundStyle(week == highlightedWeek ? .primary : .secondary)
                            .fixedSize()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            // The current-week pill slides onto this label's frame.
                            .matchedGeometryEffect(id: week, in: weekLabels, isSource: true)
                            .gridColumnAlignment(.leading)

                        ForEach(0..<days, id: \.self) { index in
                            let workout = workouts.indices.contains(index) ? workouts[index] : nil
                            cell(
                                for: workout,
                                isNext: workout != nil && workout === nextWorkout,
                                label: "Week \(week), Day \(index + 1)"
                            )
                        }
                    }

                    travelBands(after: programWeek.order, columns: days + 1)
                }
            }
            .background {
                if let highlightedWeek {
                    CurrentWeekPill()
                        .matchedGeometryEffect(id: highlightedWeek, in: weekLabels, isSource: false)
                }
            }
        }
        .padding(LayoutMetrics.sectionSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .powerJackGlassPanel()
        .onAppear { slideHighlight(to: currentWeek, animated: highlightedWeek != nil) }
        .onChange(of: currentWeek) { _, week in slideHighlight(to: week, animated: true) }
    }

    /// Each trip shows as a band across the grid right after the week it follows, and stays once it's over.
    private func travelBands(after weekOrder: Int, columns: Int) -> some View {
        ForEach(program.shownTrips.filter { $0.afterWeek == weekOrder }) { trip in
            GridRow {
                TravelBand(trip: trip)
                    .gridCellColumns(columns)
            }
        }
    }

    private func restore(_ workout: Workout) {
        withAnimation {
            program.restoreWorkout(workout)
        }
        modelContext.saveTraced("workout restored")
    }

    /// Builds speed slowly, then stops hard on the new week with no overshoot.
    private func slideHighlight(to week: Int?, animated: Bool) {
        guard week != highlightedWeek else { return }
        guard animated, week != nil else {
            highlightedWeek = week
            return
        }
        withAnimation(.timingCurve(0.7, 0, 0.9, 0.4, duration: 0.55)) {
            highlightedWeek = week
        }
    }

    /// Only the workout underway or one already completed has anything to show.
    /// A skipped workout that can still come back offers Restore.
    @ViewBuilder
    private func cell(for workout: Workout?, isNext: Bool, label: String) -> some View {
        let dot = ProgramProgressDot(status: workout?.status ?? .planned, isNext: isNext)

        if let workout, workout.status == .active || workout.status == .complete {
            Button { router.showWorkout(workout, in: program) } label: { dot }
                .buttonStyle(.plain)
                .accessibilityLabel("\(label), \(dot.statusDescription)")
                .accessibilityHint(workout.status == .active ? "Resumes the workout" : "Shows the workout")
        } else if let workout, program.canRestoreWorkout(workout) {
            Button { workoutToRestore = workout } label: { dot }
                .buttonStyle(.plain)
                .accessibilityLabel("\(label), \(dot.statusDescription)")
                .accessibilityHint("Restores the workout")
                .confirmationDialog(
                    "Restore this workout?",
                    isPresented: Binding(
                        get: { workoutToRestore === workout },
                        set: { if !$0 { workoutToRestore = nil } }
                    ),
                    titleVisibility: .visible
                ) {
                    Button("Restore Workout") { restore(workout) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("It comes back just as it was before you skipped it.")
                }
        } else {
            dot
                .accessibilityElement()
                .accessibilityLabel("\(label), \(dot.statusDescription)")
        }
    }
}

/// One workout: blue when done, green while underway, a dash when skipped, and an outline until then.
/// The next workout is drawn larger so it's easy to see where the program is.
private struct ProgramProgressDot: View {
    let status: Status
    let isNext: Bool

    private static let size: CGFloat = 20
    private static let nextSize: CGFloat = 30

    var statusDescription: String {
        switch status {
        case .complete: "done"
        case .active: "in progress"
        case .skipped: "skipped"
        default: isNext ? "up next" : "planned"
        }
    }

    var body: some View {
        ZStack {
            switch status {
            case .complete:
                Circle().fill(.blue)
            case .active:
                Circle().fill(.green)
            case .skipped:
                Circle().fill(.gray.opacity(VisualOpacity.light))
                Image(systemName: "minus")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            default:
                Circle().strokeBorder(
                    isNext ? Color.blue : Color.gray.opacity(VisualOpacity.standard),
                    lineWidth: isNext ? 3 : 1.5
                )
            }
        }
        .frame(width: isNext ? Self.nextSize : Self.size, height: isNext ? Self.nextSize : Self.size)
        .frame(maxWidth: .infinity, minHeight: Self.nextSize)
        .contentShape(.rect)
    }
}

/// A trip between weeks: "Travel · Dec 3 – Dec 16 · Break" on a light teal band, apart from the green
/// current-week pill and the blue done circles.
private struct TravelBand: View {
    let trip: Trip

    var body: some View {
        Label {
            Text("Travel · \(trip.start.travelShortDay) – \(trip.end.travelShortDay) · Break")
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        } icon: {
            Image(systemName: "airplane")
                .foregroundStyle(.teal)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.teal.opacity(VisualOpacity.subtle), in: .rect(cornerRadius: LayoutMetrics.compactCornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Travel, \(trip.start.travelShortDay) to \(trip.end.travelShortDay), break")
    }
}

/// See-through green glass behind the current week's label.
private struct CurrentWeekPill: View {
    var body: some View {
        Color.clear
            .glassEffect(.clear.tint(.green.opacity(VisualOpacity.light)), in: .capsule)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
