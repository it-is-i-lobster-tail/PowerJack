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
    @State private var highlightedWeek: GridWeek?
    /// The skipped workout whose Restore prompt is showing.
    @State private var workoutToRestore: Workout?
    /// The day whose summary sheet is showing.
    @State private var shownDay: ProgramDay?

    /// A row's label the current-week pill can sit on: a program week, or a travel plan's week.
    private enum GridWeek: Hashable {
        case week(Int)
        case travel(PersistentIdentifier, Int)
    }

    /// The week of the workout to resume or start next: a travel week during a training trip. Nil unless
    /// the program is active.
    private var currentWeek: GridWeek? {
        guard let next = program.nextWorkout else { return nil }
        if let travel = program.travelProgram(holding: next), let trip = travel.travelTripValue {
            return travel.weekNumber(containing: next).map { .travel(trip.persistentModelID, $0) }
        }
        return program.weekNumber(containing: next).map(GridWeek.week)
    }

    /// The trips the grid shows that trained, with their travel plans.
    private var travelPlans: [Program] {
        program.shownTrips.compactMap(\.travelProgram)
    }

    var body: some View {
        // Wide enough for the program's days and every travel plan's.
        let days = max(1, program.workoutsPerWeek, travelPlans.map(\.workoutsPerWeek).max() ?? 0)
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

                travelBands(after: -1, days: days, nextWorkout: nextWorkout)

                ForEach(program.programWeeks) { programWeek in
                    let week = programWeek.order + 1
                    // Later weeks have no workouts until the program gets there, so they show as planned.
                    let workouts = programWeek.workouts

                    GridRow {
                        weekLabel(Text("Wk \(week)"), for: .week(week))

                        ForEach(0..<days, id: \.self) { index in
                            if index < program.workoutsPerWeek {
                                let workout = workouts.indices.contains(index) ? workouts[index] : nil
                                cell(
                                    for: ProgramDay(
                                        title: "Week \(week) · Day \(index + 1)", plan: program, week: week,
                                        dayIndex: index, workout: workout,
                                        isNext: workout != nil && workout === nextWorkout
                                    ),
                                    label: "Week \(week), Day \(index + 1)"
                                )
                            } else {
                                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                            }
                        }
                    }

                    travelBands(after: programWeek.order, days: days, nextWorkout: nextWorkout)
                }
            }
            .background {
                if let highlightedWeek {
                    CurrentWeekPill()
                        .matchedGeometryEffect(id: highlightedWeek, in: weekLabels, isSource: false)
                }
            }
            // Each trip's band: a light teal behind its header and its travel weeks.
            .backgroundPreferenceValue(TravelBandBounds.self) { bands in
                GeometryReader { proxy in
                    ForEach(Array(bands.keys), id: \.self) { trip in
                        let frame = bands[trip, default: []].map { proxy[$0] }.reduce(CGRect.null) { $0.union($1) }
                        RoundedRectangle(cornerRadius: LayoutMetrics.compactCornerRadius)
                            .fill(.teal.opacity(VisualOpacity.subtle))
                            .frame(width: frame.width, height: frame.height)
                            .position(x: frame.midX, y: frame.midY)
                    }
                }
                .accessibilityHidden(true)
            }
        }
        .padding(LayoutMetrics.sectionSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .powerJackGlassPanel()
        .sheet(item: $shownDay) { day in
            ProgramDaySummary(program: program, day: day)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: shownDay != nil) { _, isPresented in
            isPresented
        }
        .onAppear { slideHighlight(to: currentWeek, animated: highlightedWeek != nil) }
        .onChange(of: currentWeek) { _, week in slideHighlight(to: week, animated: true) }
    }

    /// A row's week label, which the current-week pill slides onto.
    private func weekLabel(_ label: some View, for week: GridWeek) -> some View {
        label
            .font(.caption)
            .foregroundStyle(week == highlightedWeek ? .primary : .secondary)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .matchedGeometryEffect(id: week, in: weekLabels, isSource: true)
            .gridColumnAlignment(.leading)
    }

    /// Each trip shows as a band across the grid right after the week it follows, and stays once it's
    /// over. A training trip's band holds a row for each travel week, its days under Day 1 on.
    private func travelBands(after weekOrder: Int, days: Int, nextWorkout: Workout?) -> some View {
        ForEach(program.shownTrips.filter { $0.afterWeek == weekOrder }) { trip in
            GridRow {
                TravelBand(trip: trip)
                    .gridCellColumns(days + 1)
                    .travelBandPart(of: trip)
            }
            if let travel = trip.travelProgram {
                ForEach(shownWeeks(of: travel)) { travelWeek in
                    let week = travelWeek.order + 1
                    let workouts = travelWeek.workouts
                    GridRow {
                        weekLabel(
                            Label("T\(week)", systemImage: "airplane").labelStyle(TravelWeekLabelStyle()),
                            for: .travel(trip.persistentModelID, week)
                        )
                        .accessibilityLabel("Travel week \(week)")
                        .travelBandPart(of: trip)

                        ForEach(0..<days, id: \.self) { index in
                            let workout = workouts.indices.contains(index) ? workouts[index] : nil
                            // Once the trip is over, a travel workout not done was dropped and shows
                            // nothing, so nothing reads as missed.
                            if index < travel.workoutsPerWeek, travel.status.isOpen || workout?.status == .complete {
                                cell(
                                    for: ProgramDay(
                                        title: "Travel Week \(week) · Day \(index + 1)", plan: travel, week: week,
                                        dayIndex: index, workout: workout,
                                        isNext: workout != nil && workout === nextWorkout
                                    ),
                                    label: "Travel week \(week), Day \(index + 1)"
                                )
                            } else {
                                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                            }
                        }
                    }
                }
            }
        }
    }

    /// A running travel plan shows every week. Once it's over, only the weeks the lifter trained in.
    private func shownWeeks(of travel: Program) -> [ProgramWeek] {
        guard !travel.status.isOpen else { return travel.programWeeks }
        return travel.programWeeks.filter { $0.workouts.contains { $0.status == .complete || $0.hasLoggedSets } }
    }

    private func restore(_ workout: Workout) {
        withAnimation {
            program.restoreWorkout(workout)
        }
        modelContext.saveTraced("workout restored")
    }

    /// Builds speed slowly, then stops hard on the new week with no overshoot.
    private func slideHighlight(to week: GridWeek?, animated: Bool) {
        guard week != highlightedWeek else { return }
        guard animated, week != nil else {
            highlightedWeek = week
            return
        }
        withAnimation(.timingCurve(0.7, 0, 0.9, 0.4, duration: 0.55)) {
            highlightedWeek = week
        }
    }

    /// The workout underway resumes. A skipped workout that can still come back offers Restore. Any other
    /// day, done or still to come, shows its summary.
    @ViewBuilder
    private func cell(for day: ProgramDay, label: String) -> some View {
        let workout = day.workout
        let dot = ProgramProgressDot(status: workout?.status ?? .planned, isNext: day.isNext)

        if let workout, workout.status == .active {
            Button { router.showWorkout(workout, in: program) } label: { dot }
                .buttonStyle(.plain)
                .accessibilityLabel("\(label), \(dot.statusDescription)")
                .accessibilityHint("Resumes the workout")
        } else if workout == nil || workout?.status == .complete || workout?.status == .planned {
            Button { shownDay = day } label: { dot }
                .buttonStyle(.plain)
                .accessibilityLabel("\(label), \(dot.statusDescription)")
                .accessibilityHint("Shows the day's summary")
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

/// A trip's header between weeks: "Travel · Dec 3 – Dec 16", with "· Break" when it doesn't train. Its
/// band is a light teal, apart from the green current-week pill and the blue done circles.
private struct TravelBand: View {
    let trip: Trip

    /// "Dec 3 – Dec 16", or one day for a trip ended the day it began.
    private var dates: String {
        Calendar.current.isDate(trip.start, inSameDayAs: trip.end)
            ? trip.start.travelShortDay : "\(trip.start.travelShortDay) – \(trip.end.travelShortDay)"
    }

    var body: some View {
        Label {
            Text(trip.trains ? "Travel · \(dates)" : "Travel · \(dates) · Break")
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Travel, \(dates.replacingOccurrences(of: " – ", with: " to "))\(trip.trains ? "" : ", break")")
    }
}

/// "✈ T1": the airplane in teal, close to the week.
private struct TravelWeekLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
                .foregroundStyle(.teal)
                .imageScale(.small)
            configuration.title
        }
    }
}

/// The pieces of each trip's band, by trip, which the grid draws one teal shape behind.
private struct TravelBandBounds: PreferenceKey {
    static let defaultValue: [PersistentIdentifier: [Anchor<CGRect>]] = [:]

    static func reduce(value: inout [PersistentIdentifier: [Anchor<CGRect>]], nextValue: () -> [PersistentIdentifier: [Anchor<CGRect>]]) {
        value.merge(nextValue()) { $0 + $1 }
    }
}

private extension View {
    func travelBandPart(of trip: Trip) -> some View {
        anchorPreference(key: TravelBandBounds.self, value: .bounds) { [trip.persistentModelID: [$0]] }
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
