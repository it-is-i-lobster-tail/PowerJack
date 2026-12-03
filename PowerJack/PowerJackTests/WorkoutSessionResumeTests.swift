//
//  WorkoutSessionResumeTests.swift
//  PowerJackTests
//
//  Live heart rate comes back after a pause: a set logged on the watch resumes the workout, which
//  starts the watch's session, and the iPhone's own session waits for PowerJack to come forward
//  when iOS refuses it in the background.
//

import Foundation
import HealthKit
import Testing
@testable import PowerJack

@MainActor
struct WorkoutSessionResumeTests {
    private let t0 = Date.now.addingTimeInterval(-3600)

    @Test("A set logged on the watch during a pause resumes the workout and starts the watch's session")
    func setLoggedOnPausedWatchWorkoutStartsSession() throws {
        let devices = try TwoDevices()
        try devices.sendProgram()
        let program = try devices.watchProgram
        let workout = try #require(program.nextWorkout)
        devices.onWatch { $0.start(workout, in: program, at: t0) }
        workout.pause(at: t0.addingTimeInterval(60))
        let wasPaused = workout.isPaused
        try #require(wasPaused)
        #expect(!WorkoutMirroring.resumes(wasPaused: wasPaused, workout: workout))

        let workoutExercise = try #require(workout.workoutExercises.first { $0.exercise?.repsOnly == false })
        if workoutExercise.checkInPending {
            devices.onWatch { $0.resolveCheckIn(of: workoutExercise, with: .continue) }
        }
        let workoutSet = try #require(workoutExercise.nextSet)
        var entry = SetEntry(for: workoutSet, unit: .pounds)
        if entry.reps == nil { entry.reps = 8 }
        if entry.weightTenthsPounds == nil { entry.weight = 100 }
        devices.onWatch { $0.log(entry, on: workoutSet, of: workoutExercise, at: t0.addingTimeInterval(600)) }
        try #require(workoutSet.status == .complete)

        #expect(!workout.isPaused)
        #expect(WorkoutMirroring.resumes(wasPaused: wasPaused, workout: workout))
    }

    @Test("Only a paused workout that runs again resumes")
    func onlyAPauseEndingResumes() throws {
        let scenario = PowerJackSeed.weekOneProgress()
        let workout = try #require(scenario.program.nextWorkout)
        try #require(workout.status == .active)
        #expect(!WorkoutMirroring.resumes(wasPaused: false, workout: workout))
        #expect(!WorkoutMirroring.resumes(wasPaused: true, workout: nil))
        workout.pause()
        #expect(!WorkoutMirroring.resumes(wasPaused: true, workout: workout))
        workout.resume()
        #expect(WorkoutMirroring.resumes(wasPaused: true, workout: workout))
    }

    @Test("Only iOS refusing a session in the background waits for PowerJack to come forward")
    func backgroundRefusalIsRetried() {
        #expect(PhoneHeartRate.isBackgroundRefusal(HKError(.errorBackgroundWorkoutSessionNotAllowed)))
        #expect(!PhoneHeartRate.isBackgroundRefusal(HKError(.errorAuthorizationDenied)))
        #expect(!PhoneHeartRate.isBackgroundRefusal(HKError(.errorAnotherWorkoutSessionStarted)))
        #expect(!PhoneHeartRate.isBackgroundRefusal(CocoaError(.xpcConnectionReplyInvalid)))
    }
}
