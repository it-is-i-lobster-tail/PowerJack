//
//  WatchLiftReturnTests.swift
//  PowerJackTests
//
//  Back after a long gap, the watch asks on Start as the iPhone does. Yes there reaches the iPhone, which plans
//  the workout for the gap at the watch's start time, so both devices end up with the same weights. No, or an
//  older watch that doesn't say, starts it as planned.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
@Suite(.serialized)
struct WatchLiftReturnTests {
    private let oneDay: TimeInterval = 86_400

    init() {
        UserDefaults.standard.set(WeightUnit.pounds.rawValue, forKey: AppSettings.Key.weightUnit)
        UserDefaults.standard.removeObject(forKey: AppSettings.Key.healthStrengthSince)
        LiftingLevel.choose(.intermediate)
    }

    @Test("Yes on the watch plans the workout for the gap on the iPhone too, and both show the same weights")
    func yesReachesIPhone() throws {
        let devices = try TwoDevices(type: .strength)
        let start = Date.now.addingTimeInterval(60)
        try trainFirstWeek(on: devices, from: start)
        let back = start.addingTimeInterval(42 * oneDay)

        let (phoneWorkout, watchWorkout) = try nextWorkout(on: devices)
        #expect(LiftReturn.promptWeeks(for: watchWorkout, at: back) != nil)
        let phoneStrength = try #require(phoneWorkout.liftExercises.first { $0.liftKind == .strength && LiftReturn.gap(for: $0, at: back) != nil })
        let exercise = try #require(phoneStrength.exercise)
        let gap = try #require(LiftReturn.gap(for: phoneStrength, at: back))
        let max = try #require(LiftMax.current(for: exercise, excluding: phoneStrength, now: back))

        let watchProgram = try devices.watchProgram
        devices.onWatch { $0.start(watchWorkout, in: watchProgram, at: back, adjustingForReturn: true) }
        #expect(devices.replica.pending.last?.adjustedForReturn == true)
        try devices.sendChanges()

        #expect(phoneWorkout.status == .active)
        let factor = LiftReturn.factor(after: gap, level: LiftingLevel.current(in: devices.phoneContext, now: back))
        #expect(abs((phoneStrength.liftMaxPounds ?? 0) - max * factor) < 0.001)
        let path = try #require(RowPath(phoneWorkout))
        let watchCopy = try #require(try devices.watchProgram.workout(at: path))
        #expect(weights(of: watchCopy) == weights(of: phoneWorkout))
    }

    @Test("No on the watch starts the workout on the iPhone as planned")
    func noStartsAsPlanned() throws {
        let devices = try TwoDevices(type: .strength)
        let start = Date.now.addingTimeInterval(60)
        try trainFirstWeek(on: devices, from: start)
        let back = start.addingTimeInterval(42 * oneDay)

        let (phoneWorkout, watchWorkout) = try nextWorkout(on: devices)
        let phoneStrength = try #require(phoneWorkout.liftExercises.first { $0.liftKind == .strength && LiftReturn.gap(for: $0, at: back) != nil })
        let exercise = try #require(phoneStrength.exercise)
        let max = LiftMax.current(for: exercise, excluding: phoneStrength, now: back)

        let watchProgram = try devices.watchProgram
        devices.onWatch { $0.start(watchWorkout, in: watchProgram, at: back) }
        #expect(devices.replica.pending.last?.adjustedForReturn == nil)
        try devices.sendChanges()

        #expect(phoneWorkout.status == .active)
        #expect(phoneStrength.liftMaxPounds == max)
    }

    // MARK: Helpers

    /// Trains every workout of week 1 on the watch, a day apart from `start`, sending each to the iPhone.
    private func trainFirstWeek(on devices: TwoDevices, from start: Date) throws {
        let firstWeek = try #require(try devices.phoneProgram.programWeeks.first)
        var day = 0
        while let workout = try devices.phoneProgram.nextWorkout, try devices.phoneProgram.programWeek(containing: workout) === firstWeek {
            try devices.sendProgram()
            let watchProgram = try devices.watchProgram
            let path = try #require(RowPath(workout))
            let watchWorkout = try #require(watchProgram.workout(at: path))
            devices.onWatch { actions in
                for workoutExercise in watchWorkout.workoutExercises where workoutExercise.needsLiftMaxConfirmation {
                    actions.confirmMax(of: workoutExercise, pounds: workoutExercise.liftMaxPounds)
                }
                actions.train(watchWorkout, in: watchProgram, at: start.addingTimeInterval(Double(day) * oneDay))
            }
            try devices.sendChanges()
            day += 1
            try #require(day <= 7)
        }
    }

    /// The next workout on the iPhone, and the watch's copy of it once the iPhone has sent its program.
    private func nextWorkout(on devices: TwoDevices) throws -> (phone: Workout, watch: Workout) {
        let phoneWorkout = try #require(try devices.phoneProgram.nextWorkout)
        try devices.sendProgram()
        let path = try #require(RowPath(phoneWorkout))
        let watchWorkout = try #require(try devices.watchProgram.workout(at: path))
        return (phoneWorkout, watchWorkout)
    }

    /// Every set's weight, planned or entered, exercise by exercise.
    private func weights(of workout: Workout) -> [[Int?]] {
        workout.workoutExercises.map { $0.workoutSets.map { $0.weightTenthsPounds ?? $0.weightTenthsPlannedPounds } }
    }
}
