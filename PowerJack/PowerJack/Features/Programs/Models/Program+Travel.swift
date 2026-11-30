//
//  Program+Travel.swift
//  PowerJack
//
//  Travel Mode: a break trip pauses the program where it is. Its status stays active and its weeks don't
//  change, so planners, week counts, percent and the 12-week cap never see the trip. Coming back after a
//  long break is left to each planner's own break rules.
//

import Foundation
import OSLog

extension Program {
    /// Every trip, oldest first.
    var trips: [Trip] { (tripsValue ?? []).sorted { $0.start < $1.start } }

    /// The trip the lifter is on now, if any.
    func currentTrip(at date: Date = .now) -> Trip? {
        trips.last { $0.isCurrent(at: date) }
    }

    /// The end day of the current trip. The watch's copy learns it from the iPhone.
    func pausedUntil(at date: Date = .now) -> Date? {
        if let trip = currentTrip(at: date) { return trip.end }
        return travelPausedUntilValue.flatMap { date < $0 ? $0 : nil }
    }

    /// While on a trip the program waits: nothing can be started.
    func isOnTrip(at date: Date = .now) -> Bool {
        pausedUntil(at: date) != nil
    }

    /// The workout the lifter can start or resume now. Nil during a trip, otherwise `nextWorkout`.
    func workoutToStart(at date: Date = .now) -> Workout? {
        isOnTrip(at: date) ? nil : nextWorkout
    }

    /// A trip can begin between workouts of a running program, never during one.
    func canStartTrip(at date: Date = .now) -> Bool {
        nextWorkout?.status == .planned && !isOnTrip(at: date)
    }

    /// The week the program is paused in: the week of the next workout.
    var pausedWeek: ProgramWeek? { nextWorkout.flatMap(programWeek(containing:)) }

    /// Some of the paused week is done, and a week follows it, so the rest of it can be skipped.
    var canSkipRestOfPausedWeek: Bool {
        guard let week = pausedWeek else { return false }
        return week.workouts.contains(where: \.isFinished)
            && programWeeks.contains { $0.order == week.order + 1 }
    }

    /// Pauses the program until the start of `end`'s day.
    @discardableResult
    func startTrip(until end: Date, skipRestOfWeek: Bool, at date: Date = .now, calendar: Calendar = .current) -> Trip? {
        guard canStartTrip(at: date), let week = pausedWeek else {
            Logger.program.warning("Cannot start a trip now.")
            return nil
        }
        let partway = week.workouts.contains(where: \.isFinished)
        let trip = Trip(
            start: date,
            end: calendar.startOfDay(for: end),
            afterWeek: partway ? week.order : week.order - 1,
            skipRestOfWeek: skipRestOfWeek && canSkipRestOfPausedWeek
        )
        tripsValue = (tripsValue ?? []) + [trip]
        TraceLog.record(.workout, "Started a trip in \(traceDescription)")
        return trip
    }

    /// End Travel Now: the program picks up today.
    func endTripNow(_ trip: Trip, at date: Date = .now, calendar: Calendar = .current) {
        trip.endEarly(at: date, calendar: calendar)
        endFinishedTrips(at: date)
        TraceLog.record(.workout, "Ended a trip early in \(traceDescription)")
    }

    /// Trips the grid shows: every one that lasted into a later day. One ended the day it began shows nothing.
    var shownTrips: [Trip] {
        trips.filter { $0.end > $0.start }
    }

    /// Where the program picks up after `trip`: "Week 3 · Day 2".
    func resumeTitle(after trip: Trip) -> String? {
        guard let workout = nextWorkout, let week = weekNumber(containing: workout) else { return nil }
        if trip.skipsRestOfWeek && trip.afterWeek == week - 1 {
            return "Week \(week + 1) · Day 1"
        }
        return "Week \(week) · Day \(workout.order + 1)"
    }

    /// Settles trips that are over, once each: one that skips the rest of its week skips the workouts still
    /// planned there, through Skip Workout, so the next week builds as usual. A workout already underway
    /// means the lifter chose to carry on with the week, so nothing is skipped.
    func endFinishedTrips(at date: Date = .now) {
        guard status == .active else { return }
        let training = programWeeks.flatMap(\.workouts).contains { $0.status == .active }
        for trip in trips where trip.skipsRestOfWeek && !trip.isCurrent(at: date) {
            trip.settle()
            guard !training, let week = programWeeks.first(where: { $0.order == trip.afterWeek }) else { continue }
            TraceLog.record(.workout, "Trip over, skipping the rest of week \(week.order + 1) of \(traceDescription)")
            for workout in week.workouts where workout.status == .planned {
                skipWorkout(workout)
            }
        }
    }
}
