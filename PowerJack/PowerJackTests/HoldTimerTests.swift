//
//  HoldTimerTests.swift
//  PowerJackTests
//
//  The hold on a timed set: Get Set, GO and the hold read from one start time, a stop during Get Set
//  cancels, a stop during the hold logs the time held rounded down, and the full time logs itself.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct HoldTimerTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("The clock counts 3, 2, 1, then GO, then holds to the set's time")
    func phases() {
        let clock = HoldClock(startedAt: start, reps: 9)
        #expect(clock.phase(at: start) == .getSet(3))
        #expect(clock.phase(at: start + 1.2) == .getSet(2))
        #expect(clock.phase(at: start + 2.9) == .getSet(1))
        #expect(clock.phase(at: start + 3.1) == .go)
        #expect(clock.phase(at: start + 4) == .holding)
        #expect(clock.endsAt == start + 48)
        #expect(clock.phase(at: start + 48) == .done)
        #expect(clock.remaining(at: start + 1) == 45)
        #expect(clock.fractionHeld(at: start + 3 + 22.5) == 0.5)
        #expect(clock.repsHeld(at: start + 3 + 49) == 9)
        #expect(clock.repsHeld(at: start + 3 + 32.9) == 6)
        #expect(clock.cues.map(\.cue) == [.count, .count, .count, .go, .warning, .done])
        #expect(HoldClock(startedAt: start, reps: 3).cues.map(\.cue) == [.count, .count, .count, .go, .done])
    }

    @Test("Start, then a stop during Get Set cancels and logs nothing")
    func cancelDuringGetSet() throws {
        let (set, context) = try timedSet()
        #expect(set.startHold(at: start))
        #expect(set.holdClock?.reps == 9)
        #expect(!set.startHold(at: start + 1))
        #expect(!set.stopHold(at: start + 2))
        #expect(set.holdClock == nil)
        #expect(set.status == .active)
        #expect(set.reps == 9)
        _ = context
    }

    @Test("A stop during the hold logs the time held, rounded down to 5 seconds")
    func stopEarly() throws {
        let (set, _) = try timedSet()
        set.startHold(at: start)
        #expect(set.stopHold(at: start + 3 + 32.9))
        #expect(set.status == .complete)
        #expect(set.reps == 6)
        #expect(HoldTime.text(reps: set.reps ?? 0) == "0:30")
        #expect(set.holdStartedAt == nil)
    }

    @Test("A stop before 5 seconds held logs nothing")
    func stopTooSoon() throws {
        let (set, _) = try timedSet()
        set.startHold(at: start)
        #expect(!set.stopHold(at: start + 3 + 4))
        #expect(set.status == .active)
        #expect(set.holdClock == nil)
    }

    @Test("At zero the set logs its full time, at the moment the hold ended")
    func autoComplete() throws {
        let (set, _) = try timedSet()
        set.startHold(at: start)
        #expect(!set.finishHold(at: start + 40))
        #expect(set.finishHold(at: start + 60))
        #expect(set.status == .complete)
        #expect(set.reps == 9)
        #expect(set.completedAt == start + 48)
    }

    @Test("Starting a hold cancels one running on another set, and reps sets can't start one")
    func oneHoldAtATime() throws {
        let (set, _) = try timedSet()
        let other = try #require(set.workoutExerciseValue?.workingSets.last)
        #expect(other !== set)
        other.reps = 6
        set.startHold(at: start)
        other.startHold(at: start + 1)
        #expect(set.holdClock == nil)
        #expect(other.workoutExerciseValue?.workoutValue?.runningHold === other)

        let squat = try #require(set.workoutExerciseValue?.workoutValue?.workoutExercises.first { !$0.isTimed })
        #expect(squat.workingSets.allSatisfy { !$0.canStartHold })
    }

    @Test("A hold started on the watch starts on the iPhone, and its start time syncs")
    func holdSyncs() throws {
        let (set, _) = try timedSet()
        set.startHold(at: start)
        #expect(set.syncState?.holdStartedAt == start)
        let program = try #require(set.workoutExerciseValue?.workoutValue?.programWeekValue?.programValue)
        let path = try #require(RowPath(set))
        set.cancelHold()
        let change = WatchChange(hold: .start, id: 1, install: UUID(), date: start, together: true, row: path,
                                 action: .enterSet(weightTenthsPounds: nil, reps: nil))
        #expect(change.apply(to: program, in: try #require(set.modelContext)))
        #expect(set.holdStartedAt == start)
    }

    /// The first working set of a started workout whose first exercise is a timed 0:45 hold.
    private func timedSet() throws -> (WorkoutSet, ModelContext) {
        let scenario = PowerJackSeed.weekOneProgress()
        let context = scenario.container.mainContext
        let plank = Exercise(exerciseName: "Front Plank", exerciseEquipment: .bodyweight, primaryMuscleFocus: .abs, userCreated: true)
        plank.isTimed = true
        context.insert(plank)
        let workout = try #require(scenario.program.programWeeks.flatMap(\.workouts).first { $0.status == .planned })
        let added = try #require(workout.addWorkoutExercise(exercise: plank))
        added.addInitialSets()
        scenario.program.prepareToStart(workout, at: start)
        workout.startAndCascade(at: start)
        let row = try #require(workout.workoutExercises.first { $0.isTimed })
        let set = try #require(row.workingSets.first)
        set.reps = 9
        return (set, context)
    }
}
