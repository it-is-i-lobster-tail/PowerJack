//
//  TravelModeTests.swift
//  PowerJackTests
//
//  Break trips pause a program where it is, and it picks up on the end day: where it left off, or at the
//  next week when the rest of the paused week is skipped.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct TravelModeTests {
    /// Held by the suite instance so models stay valid for the whole test.
    private let container = PowerJackSeed.makeInMemoryContainer()

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    /// Wed, Dec 3 2026, 10 AM in Los Angeles.
    private var dec3: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 10))! }
    private func day(_ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    @Test("A trip pauses the program: nothing to start, the status stays active, weeks and percent don't change")
    func tripPausesTheProgram() throws {
        let program = try makeStartedProgram(weeks: 4, workouts: 3)
        let next = try #require(program.nextWorkout)
        let percent = program.percentFinished

        #expect(program.canStartTrip(at: dec3))
        let trip = try #require(program.startTrip(until: day(16, hour: 15), skipRestOfWeek: false, at: dec3, calendar: calendar))

        #expect(trip.end == day(16))
        #expect(program.isOnTrip(at: dec3))
        #expect(program.workoutToStart(at: dec3) == nil)
        #expect(program.nextWorkout === next)
        #expect(program.status == .active)
        #expect(program.programWeeks.count == 4 && program.totalWorkouts == 12 && program.percentFinished == percent)
        #expect(!program.canStartTrip(at: dec3))
        // The pause holds through the night before and ends at the start of the end day.
        #expect(program.isOnTrip(at: day(15, hour: 23)))
        #expect(!program.isOnTrip(at: day(16)))
        #expect(program.workoutToStart(at: day(16)) === next)
    }

    @Test("A trip started during a running workout skips what's left of it and keeps the sets already logged")
    func tripDuringARunningWorkout() throws {
        let program = try makeStartedProgram(weeks: 2, workouts: 2)
        let underway = try startWithOneSetLogged(in: program)
        let logged = try #require(underway.workoutExercises.first?.workoutSets.first)
        let dayTwo = try #require(program.programWeeks[0].workouts.first { $0.order == 1 })
        #expect(program.workoutUnderway === underway)
        #expect(program.canStartTrip(at: dec3))
        #expect(program.resumeWorkout === dayTwo)

        let trip = try #require(program.startTrip(until: day(10), skipRestOfWeek: false, at: dec3, calendar: calendar))

        #expect(underway.status == .skipped)
        #expect(logged.status == .complete && logged.reps == 10 && logged.weightTenthsPounds == 1000)
        #expect(program.workoutUnderway == nil)
        #expect(program.workoutToStart(at: dec3) == nil)
        #expect(program.resumeTitle(after: trip) == "Week 1 · Day 2")
        program.endFinishedTrips(at: day(10, hour: 9))
        #expect(program.workoutToStart(at: day(10, hour: 9)) === dayTwo)
        #expect(dayTwo.status == .planned)
    }

    @Test("A paused workout is skipped the same way, and the program picks up the day after it")
    func tripDuringAPausedWorkout() throws {
        let program = try makeStartedProgram(weeks: 2, workouts: 3)
        let underway = try startWithOneSetLogged(in: program)
        underway.pause()
        #expect(underway.isPaused && underway.status == .active)
        #expect(program.canStartTrip(at: dec3))

        try #require(program.startTrip(until: day(10), skipRestOfWeek: false, at: dec3, calendar: calendar))

        #expect(underway.status == .skipped)
        program.endFinishedTrips(at: day(10, hour: 9))
        let next = try #require(program.workoutToStart(at: day(10, hour: 9)))
        #expect(program.weekNumber(containing: next) == 1 && next.order == 1)
    }

    @Test("Skip the rest of the week is offered during the week's first workout and skips only the days after it")
    func skipRestOfWeekDuringAWorkout() throws {
        let program = try makeStartedProgram(weeks: 2, workouts: 3)
        let underway = try startWithOneSetLogged(in: program)
        #expect(program.canSkipRestOfPausedWeek)

        let trip = try #require(program.startTrip(until: day(10), skipRestOfWeek: true, at: dec3, calendar: calendar))
        #expect(trip.skipsRestOfWeek)
        #expect(program.resumeTitle(after: trip) == "Week 2 · Day 1")

        program.endFinishedTrips(at: day(10, hour: 9))
        #expect(underway.status == .skipped)
        #expect(program.programWeeks[0].workouts.map(\.status) == [.skipped, .skipped, .skipped])
        let next = try #require(program.workoutToStart(at: day(10, hour: 9)))
        #expect(program.weekNumber(containing: next) == 2 && next.order == 0)
    }

    @Test("During a week's last workout the trip picks up at the next week, with nothing left to skip")
    func tripDuringTheWeeksLastWorkout() throws {
        let program = try makeStartedProgram(weeks: 2, workouts: 2)
        try finishNext(in: program)
        _ = try startWithOneSetLogged(in: program)
        #expect(!program.canSkipRestOfPausedWeek)

        let trip = try #require(program.startTrip(until: day(10), skipRestOfWeek: true, at: dec3, calendar: calendar))

        #expect(!trip.skipsRestOfWeek)
        #expect(program.programWeeks[0].status == .complete)
        #expect(program.resumeTitle(after: trip) == "Week 2 · Day 1")
    }

    @Test("No trip can start during the program's very last workout, since no day follows it")
    func noTripDuringTheLastWorkout() throws {
        let program = try makeStartedProgram(weeks: 1, workouts: 1)
        let underway = try startWithOneSetLogged(in: program)
        #expect(!program.canStartTrip(at: dec3))
        #expect(program.startTrip(until: day(10), skipRestOfWeek: false, at: dec3, calendar: calendar) == nil)
        #expect(underway.status == .active && program.trips.isEmpty)
    }

    @Test("Coming back picks up exactly where the program left off")
    func resumeWhereLeftOff() throws {
        let program = try makeStartedProgram(weeks: 3, workouts: 3)
        try finishNext(in: program)
        let dayTwo = try #require(program.nextWorkout)
        let trip = try #require(program.startTrip(until: day(10), skipRestOfWeek: false, at: dec3, calendar: calendar))
        #expect(program.resumeTitle(after: trip) == "Week 1 · Day 2")

        program.endFinishedTrips(at: day(10, hour: 9))

        #expect(program.workoutToStart(at: day(10, hour: 9)) === dayTwo)
        #expect(dayTwo.status == .planned)
        #expect(program.programWeeks[0].workouts.count { $0.status == .skipped } == 0)
    }

    @Test("Skip the rest of the week skips what's left through Skip Workout, and the next week builds")
    func skipRestOfWeek() throws {
        let program = try makeStartedProgram(weeks: 3, workouts: 3)
        try finishNext(in: program)
        #expect(program.canSkipRestOfPausedWeek)
        let trip = try #require(program.startTrip(until: day(10), skipRestOfWeek: true, at: dec3, calendar: calendar))
        #expect(program.resumeTitle(after: trip) == "Week 2 · Day 1")

        // Nothing happens before the end day.
        program.endFinishedTrips(at: day(9, hour: 20))
        #expect(program.programWeeks[0].workouts.map(\.status) == [.complete, .planned, .planned])

        program.endFinishedTrips(at: day(10, hour: 9))
        let weekOne = program.programWeeks[0]
        #expect(weekOne.workouts.map(\.status) == [.complete, .skipped, .skipped])
        #expect(weekOne.status == .complete)
        let next = try #require(program.workoutToStart(at: day(10, hour: 9)))
        #expect(program.weekNumber(containing: next) == 2 && next.order == 0)
        #expect(!program.programWeeks[1].workouts.isEmpty)
        #expect(!trip.skipsRestOfWeek)

        // Running it again changes nothing.
        program.endFinishedTrips(at: day(11))
        #expect(next.status == .planned)
    }

    @Test("End Travel Now ends the trip today and the program picks up right away")
    func endTravelNow() throws {
        let program = try makeStartedProgram(weeks: 3, workouts: 2)
        try finishNext(in: program)
        let trip = try #require(program.startTrip(until: day(20), skipRestOfWeek: true, at: dec3, calendar: calendar))

        program.endTripNow(trip, at: day(5, hour: 14), calendar: calendar)

        #expect(trip.endedEarly && trip.end == day(5))
        #expect(program.shownTrips.count == 1)
        #expect(!program.isOnTrip(at: day(5, hour: 14)))
        #expect(program.programWeeks[0].status == .complete)
        #expect(program.nextWorkout.flatMap(program.weekNumber(containing:)) == 2)
    }

    @Test("A trip ended the same day it began leaves no band in the grid")
    func sameDayTripHidden() throws {
        let program = try makeStartedProgram(weeks: 2, workouts: 2)
        let trip = try #require(program.startTrip(until: day(10), skipRestOfWeek: false, at: dec3, calendar: calendar))
        program.endTripNow(trip, at: day(3, hour: 11), calendar: calendar)
        #expect(!program.isOnTrip(at: day(3, hour: 11)))
        #expect(program.trips.count == 1 && program.shownTrips.isEmpty)
    }

    @Test("Skipping the rest of the week is only offered partway through a week that has a next week")
    func skipOnlyWhenPartway() throws {
        let program = try makeStartedProgram(weeks: 2, workouts: 2)
        #expect(!program.canSkipRestOfPausedWeek)
        let trip = try #require(program.startTrip(until: day(10), skipRestOfWeek: true, at: dec3, calendar: calendar))
        #expect(!trip.skipsRestOfWeek)

        let lastWeek = try makeStartedProgram(weeks: 1, workouts: 2)
        try finishNext(in: lastWeek)
        #expect(!lastWeek.canSkipRestOfPausedWeek)
    }

    @Test("A trip shows in the grid after the week it follows: before a week not started, after one partway done")
    func gridPlacement() throws {
        let program = try makeStartedProgram(weeks: 3, workouts: 2)
        let first = try #require(program.startTrip(until: day(5), skipRestOfWeek: false, at: dec3, calendar: calendar))
        #expect(first.afterWeek == -1)
        program.endFinishedTrips(at: day(5))

        try finishNext(in: program)
        let partway = try #require(program.startTrip(until: day(8), skipRestOfWeek: false, at: day(5, hour: 10), calendar: calendar))
        #expect(partway.afterWeek == 0)
        program.endFinishedTrips(at: day(8))

        try finishNext(in: program)
        let betweenWeeks = try #require(program.startTrip(until: day(12), skipRestOfWeek: false, at: day(8, hour: 10), calendar: calendar))
        #expect(betweenWeeks.afterWeek == 0)

        // Past trips stay, oldest first.
        #expect(program.trips.map(\.afterWeek) == [-1, 0, 0])
        #expect(program.currentTrip(at: day(9)) === betweenWeeks)
    }

    @Test("Travel notices: the evening before the end day and 8 AM that morning, naming where it picks up")
    func noticeDates() throws {
        let program = try makeStartedProgram(weeks: 3, workouts: 3)
        try finishNext(in: program)
        try #require(program.startTrip(until: day(16), skipRestOfWeek: false, at: dec3, calendar: calendar))

        let notices = TravelNotices.make(for: program, eveningMinute: 20 * 60, at: dec3, calendar: calendar)

        #expect(notices.map(\.id) == [TravelNotices.dayBeforeID, TravelNotices.welcomeBackID])
        #expect(notices.map(\.date) == [day(15, hour: 20), day(16, hour: 8)])
        #expect(notices[0].title == "Back to it tomorrow")
        #expect(notices[0].body == "Your Test program picks up tomorrow with Week 1 · Day 2.")
        #expect(notices[1].title == "Welcome back")
        #expect(notices[1].body == "Travel Mode is off. Week 1 · Day 2 is ready when you are.")

        // A notice whose time has passed isn't scheduled, and none are once the trip is over.
        #expect(TravelNotices.make(for: program, eveningMinute: 20 * 60, at: day(15, hour: 21), calendar: calendar).map(\.id) == [TravelNotices.welcomeBackID])
        #expect(TravelNotices.make(for: program, eveningMinute: 20 * 60, at: day(16, hour: 1), calendar: calendar).isEmpty)
    }

    @Test("Travel notices name the next week when the rest of the paused week is skipped, and follow a changed end day")
    func noticesFollowTheTrip() throws {
        let program = try makeStartedProgram(weeks: 3, workouts: 3)
        try finishNext(in: program)
        let trip = try #require(program.startTrip(until: day(16), skipRestOfWeek: true, at: dec3, calendar: calendar))
        trip.change(end: day(20), skipRestOfWeek: true)

        let notices = TravelNotices.make(for: program, eveningMinute: 19 * 60 + 30, at: dec3, calendar: calendar)

        #expect(notices.map(\.date) == [day(19, hour: 19).addingTimeInterval(30 * 60), day(20, hour: 8)])
        #expect(notices[1].body == "Travel Mode is off. Week 2 · Day 1 is ready when you are.")

        trip.endEarly(at: day(4), calendar: calendar)
        #expect(TravelNotices.make(for: program, eveningMinute: 20 * 60, at: day(4, hour: 12), calendar: calendar).isEmpty)
    }

    @Test("The watch learns about the trip from the iPhone's snapshot and offers nothing to start")
    func watchCopyIsPaused() throws {
        let program = try makeStartedProgram(weeks: 2, workouts: 2)
        try #require(program.startTrip(until: day(10), skipRestOfWeek: false, at: dec3, calendar: calendar))
        // `syncState` reads the trip as of now, so check the field the iPhone fills in.
        var state = try #require(program.syncState)
        state.pausedUntil = day(10)

        let copy = Program(snapshot: state)
        container.mainContext.insert(copy)

        #expect(copy.trips.isEmpty)
        #expect(copy.isOnTrip(at: dec3))
        #expect(copy.workoutToStart(at: dec3) == nil)
        #expect(!copy.isOnTrip(at: day(10)))

        // Older iPhones send no such field.
        let data = try JSONEncoder().encode(state)
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "pausedUntil")
        let old = try JSONDecoder().decode(ProgramState.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.pausedUntil == nil)
    }

    @Test("Trips are saved and deleted with their program")
    func tripsPersistAndCascade() throws {
        let context = container.mainContext
        let program = try makeStartedProgram(weeks: 2, workouts: 2)
        try #require(program.startTrip(until: day(10), skipRestOfWeek: false, at: dec3, calendar: calendar))
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Trip>()) == 1)

        program.stop()
        program.delete()
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Trip>()) == 0)
    }

    // MARK: - Helpers

    private func makeStartedProgram(weeks: Int, workouts: Int) throws -> Program {
        let context = container.mainContext
        let exercise = Exercise(
            exerciseName: "Bench",
            exerciseEquipment: .barbell,
            primaryMuscleFocus: .chest,
            minReps: 6,
            maxReps: 12
        )
        context.insert(exercise)

        let template = TemplateProgram(templateName: "Test", workoutsPerWeek: workouts, templateMuscleFocus: [.chest])
        template.templateWorkoutsValue = (0..<workouts).map { order in
            let workout = TemplateWorkout(order: order)
            workout.templateExercisesValue = [TemplateExercise(exercise: exercise, order: 0)]
            return workout
        }
        context.insert(template)

        let program = Program(programLengthWeeks: weeks, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        return program
    }

    /// Does the next workout: every set logged and rated, then finished.
    /// Starts the next workout and logs its first set, as a lifter partway through one.
    @discardableResult
    private func startWithOneSetLogged(in program: Program) throws -> Workout {
        let workout = try #require(program.nextWorkout)
        workout.startAndCascade()
        let set = try #require(workout.workoutExercises.first?.workoutSets.first)
        set.reps = 10
        set.weightTenthsPounds = 1000
        set.complete()
        return workout
    }

    private func finishNext(in program: Program) throws {
        let workout = try #require(program.nextWorkout)
        workout.startAndCascade()
        for exercise in workout.workoutExercises {
            for set in exercise.workoutSets {
                set.reps = 10
                set.weightTenthsPounds = 1000
                set.complete()
            }
            exercise.addFeedback(feedback: ExerciseFeedback(levelOfEffort: .challenge, levelOfPain: .none))
            exercise.completeAndCascade()
        }
        program.finishWorkout(workout)
    }
}
