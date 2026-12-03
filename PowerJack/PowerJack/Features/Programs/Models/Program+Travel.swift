//
//  Program+Travel.swift
//  PowerJack
//
//  Travel Mode: a trip pauses the program where it is. Its status stays active and its weeks don't
//  change, so planners, week counts, percent and the 12-week cap never see the trip. Coming back after a
//  long break is left to each planner's own break rules.
//
//  A training trip runs a travel plan: a hidden program of its own, made from the trip's answers. While
//  the trip is on, the paused program hands its next workout over to the travel plan, and Start, Finish,
//  Skip and Restore go to it, so the workout screen, logging, the Live Activity and the watch work as
//  they always do. When the trip ends, what's left of the travel plan is dropped.
//

import Foundation
import OSLog

extension Program {
    var isTravel: Bool { isTravelValue }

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

    /// While on a trip the program waits: none of its own workouts can be started.
    func isOnTrip(at date: Date = .now) -> Bool {
        pausedUntil(at: date) != nil
    }

    /// The travel plan the lifter trains on now: the current trip's, or one whose workout is still
    /// underway after its trip ended, so a workout that runs past midnight on the end day carries on.
    func activeTravelProgram(at date: Date = .now) -> Program? {
        trips.reversed().lazy.compactMap { trip -> Program? in
            guard let travel = trip.travelProgram, travel.status == .active else { return nil }
            return trip.isCurrent(at: date) || travel.ownNextWorkout?.status == .active ? travel : nil
        }.first
    }

    /// The workout to show next: the travel plan's while the lifter trains away, else the program's own.
    /// A break trip shows the paused one, though it can't start (see `workoutToStart`).
    var nextWorkout: Workout? {
        activeTravelProgram()?.ownNextWorkout ?? ownNextWorkout
    }

    /// The travel plan of one of this program's trips that holds `workout`, if any.
    func travelProgram(holding workout: Workout) -> Program? {
        guard let owner = workout.programWeekValue?.programValue, owner !== self, owner.isTravel,
              owner.travelTripValue?.programValue === self else { return nil }
        return owner
    }

    /// "Travel Week 1 · Day 2" for one of the travel plan's workouts, else nil.
    func travelTitle(for workout: Workout) -> String? {
        travelProgram(holding: workout)?.weekNumber(containing: workout).map { "Travel Week \($0) · Day \(workout.order + 1)" }
    }

    /// The workout the lifter can start or resume now: the travel plan's on a training trip, nothing on a
    /// break, otherwise the program's own.
    func workoutToStart(at date: Date = .now) -> Workout? {
        if let travel = activeTravelProgram(at: date) { return travel.ownNextWorkout }
        return isOnTrip(at: date) ? nil : ownNextWorkout
    }

    /// The program's own workout underway, running or paused. Starting a trip skips what's left of it.
    var workoutUnderway: Workout? {
        ownNextWorkout.flatMap { $0.status == .active ? $0 : nil }
    }

    /// A trip can begin whenever the program has a day ahead, even during a workout: what's left of that
    /// one is skipped first, so a day must follow it.
    func canStartTrip(at date: Date = .now) -> Bool {
        guard let next = ownNextWorkout, !isOnTrip(at: date), activeTravelProgram(at: date) == nil else { return false }
        guard next.status == .active, let week = programWeek(containing: next) else { return next.status == .planned }
        return week.workouts.contains { $0.status == .planned } || programWeeks.contains { $0.order > week.order }
    }

    /// The week the program is paused in: the week of its own next workout.
    var pausedWeek: ProgramWeek? { ownNextWorkout.flatMap(programWeek(containing:)) }

    /// The workout the program picks up at after a trip: its own next one, or the day after the
    /// workout underway, which the trip skips.
    var resumeWorkout: Workout? {
        guard let underway = workoutUnderway else { return ownNextWorkout }
        return pausedWeek?.workouts.first { $0 !== underway && $0.status == .planned }
    }

    /// Some of the paused week is done (or will be, once the workout underway is skipped), more of it is
    /// left, and a week follows it, so the rest of it can be skipped.
    var canSkipRestOfPausedWeek: Bool {
        guard let week = pausedWeek, resumeWorkout.flatMap(programWeek(containing:)) === week else { return false }
        return week.workouts.contains { $0.isFinished || $0 === workoutUnderway }
            && programWeeks.contains { $0.order == week.order + 1 }
    }

    /// Pauses the program until the start of `end`'s day. A workout underway is skipped first, keeping
    /// the sets already logged.
    @discardableResult
    func startTrip(until end: Date, skipRestOfWeek: Bool, at date: Date = .now, calendar: Calendar = .current) -> Trip? {
        guard canStartTrip(at: date) else {
            Logger.program.warning("Cannot start a trip now.")
            return nil
        }
        let canSkipRest = canSkipRestOfPausedWeek
        if let underway = workoutUnderway {
            TraceLog.record(.workout, "Skipping the workout underway to start a trip in \(traceDescription)")
            skipWorkout(underway)
        }
        guard let week = pausedWeek else {
            Logger.program.warning("Cannot start a trip now.")
            return nil
        }
        let partway = week.workouts.contains(where: \.isFinished)
        let trip = Trip(
            start: date,
            end: calendar.startOfDay(for: end),
            afterWeek: partway ? week.order : week.order - 1,
            skipRestOfWeek: skipRestOfWeek && canSkipRest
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

    /// Trips the grid shows: every one that lasted into a later day, or trained. A break ended the day it
    /// began shows nothing.
    var shownTrips: [Trip] {
        trips.filter { $0.end > $0.start || $0.travelProgram?.hasLoggedSets == true }
    }

    /// Where the program picks up after `trip`: "Week 3 · Day 2".
    func resumeTitle(after trip: Trip) -> String? {
        guard let workout = ownNextWorkout, let week = weekNumber(containing: workout) else { return nil }
        if trip.skipsRestOfWeek && trip.afterWeek == week - 1 {
            return "Week \(week + 1) · Day 1"
        }
        return "Week \(week) · Day \(workout.order + 1)"
    }

    /// Settles trips that are over, once each. A travel plan stops, dropping what's left of it, as soon as
    /// none of its workouts is underway. One that skips the rest of its week skips the workouts still
    /// planned there, through Skip Workout, so the next week builds as usual. A workout already underway
    /// means the lifter chose to carry on with the week, so nothing is skipped.
    func endFinishedTrips(at date: Date = .now) {
        guard status == .active else { return }
        for trip in trips where !trip.isCurrent(at: date) {
            if let travel = trip.travelProgram, travel.status == .active, travel.ownNextWorkout?.status != .active {
                TraceLog.record(.workout, "Trip over, dropping what's left of its travel plan in \(traceDescription)")
                drop(travel)
            }
        }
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

    /// Stopping the program ends its current trip and drops every travel plan still running.
    func endTrips(at date: Date = .now) {
        for trip in trips where trip.isCurrent(at: date) {
            trip.endEarly(at: date)
            trip.settle()
        }
        for travel in trips.compactMap(\.travelProgram) where travel.status == .active {
            drop(travel)
        }
    }

    /// Unfinished travel workouts are dropped, not skipped, so nothing reads as missed.
    private func drop(_ travel: Program) {
        travel.stop()
        travel.stopAndCascade()
    }

    /// Fits a training trip's travel plan to its end day: a later day adds weeks, an earlier one trims
    /// weeks not started yet. The week underway always stays.
    func fitTravelPlan(of trip: Trip, calendar: Calendar = .current) {
        guard let travel = trip.travelProgram, travel.status == .active else { return }
        let underway = travel.ownNextWorkout.flatMap(travel.programWeek(containing:))?.order ?? 0
        let weeks = max(trip.weeks(from: trip.start, calendar: calendar), underway + 1)
        while travel.programWeeks.count < weeks, travel.addProgramWeek() != nil {}
        while travel.programWeeks.count > weeks, let last = travel.programWeeks.last,
              last.order > underway, last.workouts.isEmpty {
            travel.removeLastProgramWeek()
        }
        travel.programLengthWeeksValue = travel.programWeeks.count
    }
}

extension Collection where Element == Program {
    /// The program to train on now: a travel plan while its program is paused, else the active one.
    /// The watch reads this, since its copies of the two aren't linked by a trip.
    var training: Program? { first { $0.isTravel && $0.status == .active } ?? active }
}
