//
//  Program+DoNow.swift
//  PowerJack
//
//  Doing a later day of this week now, before the one up next. For good, the two days trade places from now
//  on, the same as Swap Day in Edit Days. Just this week, the two workouts trade places in this week only and
//  go back to their own days once the week is done, so next week is built day by day as usual and each day
//  progresses from its own session.
//

import Foundation

extension Program {
    /// The workout up next, when `workout` is a later planned day of the same week that can be done now.
    /// Nil while a workout is in progress or on a trip.
    func upNext(before workout: Workout) -> Workout? {
        guard status == .active,
              travelProgram(holding: workout) == nil,
              workout.status == .planned,
              let next = nextWorkout, next !== workout, next.status == .planned,
              let week = ownWeek(containing: workout), week === ownWeek(containing: next)
        else {
            return nil
        }
        return next
    }

    /// Trades `workout`'s exercises with the next workout's for good, sets exactly as written, the same as
    /// Swap Day in Edit Days. Returns the next workout, now holding `workout`'s exercises, ready to start.
    @discardableResult
    func swapForGood(_ workout: Workout) -> Workout? {
        guard let next = upNext(before: workout) else { return nil }
        // Edit Days lists each day in its own place, even one moved for this week.
        let (day, nextDay) = (workout.homeOrder, next.homeOrder)
        var layout = ProgramLayoutDraft(program: self)
        layout.days.swapTemplateWorkouts(nextDay, day)
        layout.apply()
        TraceLog.record(.workout, "Swapped day \(day + 1) with day \(nextDay + 1) to do it now")
        return next
    }

    /// Trades `workout`'s place with the next workout's for this week only, so it's the one to do now and the
    /// day up next runs in its place later this week. Returns `workout`, ready to start.
    @discardableResult
    func swapForThisWeek(_ workout: Workout) -> Workout? {
        guard let next = upNext(before: workout) else { return nil }
        let (place, nextPlace) = (workout.order, next.order)
        workout.moveForThisWeek(to: nextPlace)
        next.moveForThisWeek(to: place)
        return workout
    }
}
