import Foundation
import Testing
@testable import PowerJack

@MainActor
struct HeartRateSourcesTests {
    @Test func nothingRunsWithoutARunningWorkout() {
        let sources = HeartRateSources(workoutIsRunning: false)
        #expect(!sources.runsPhoneSession)
        #expect(!sources.readsHealthSamples)
    }

    @Test func theWatchComesFirst() {
        let sources = HeartRateSources(workoutIsRunning: true, watchIsMirroring: true)
        #expect(!sources.runsPhoneSession)
        #expect(!sources.readsHealthSamples)
    }

    @Test func theIPhoneWaitsForAWatchToMirror() {
        let sources = HeartRateSources(workoutIsRunning: true, isWaitingForWatch: true)
        #expect(!sources.runsPhoneSession)
        #expect(!sources.readsHealthSamples)
    }

    @Test func withoutAWatchTheIPhoneRunsItsOwnSessionAndReadsHealth() {
        let sources = HeartRateSources(workoutIsRunning: true)
        #expect(sources.runsPhoneSession)
        #expect(sources.readsHealthSamples)
    }

    @Test func aLiveIPhoneReadingStopsTheHealthSamples() {
        let sources = HeartRateSources(workoutIsRunning: true, phoneHasFreshReading: true)
        #expect(sources.runsPhoneSession)
        #expect(!sources.readsHealthSamples)
    }

    @Test func onlyAnActiveWorkoutOnItsLiftsMeasures() throws {
        let scenario = PowerJackSeed.weekOneProgress()
        let workout = try #require(scenario.program.nextWorkout)
        #expect(workout.status == .active)
        #expect(workout.measuresHeartRate)
        workout.pause()
        #expect(!workout.measuresHeartRate)
        workout.resume()
        #expect(workout.measuresHeartRate)
    }
}
