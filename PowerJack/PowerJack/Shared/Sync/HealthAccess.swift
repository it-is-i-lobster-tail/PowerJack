//
//  HealthAccess.swift
//  PowerJack
//
//  What PowerJack asks Apple Health for, and how a finished workout is saved there. The workout
//  session that shows live heart rate needs permission to write workouts. With Save to Apple
//  Health on, it also writes the heart rate and active energy it collected, and a finished
//  workout is saved, so it shows in Fitness. Only one device saves a workout: the watch when
//  its session ran, otherwise the iPhone (see `WorkoutMirroring` and `PhoneHeartRate`).
//

import Foundation
import HealthKit
import OSLog

enum HealthAccess {
    /// Previews and unit tests never start a workout session or ask for Health.
    static var isAvailable: Bool {
        let environment = ProcessInfo.processInfo.environment
        return HKHealthStore.isHealthDataAvailable()
            && environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1"
            && environment["XCTestConfigurationFilePath"] == nil
    }

    /// The Save to Apple Health setting. The watch follows the iPhone's (see `SettingsSync`).
    static var savesWorkouts: Bool {
        UserDefaults.standard.object(forKey: AppSettings.Key.saveToHealth) as? Bool ?? AppSettings.Default.saveToHealth
    }

    /// Asks for what PowerJack uses. Reading workouts lets past strength training set the lifting level. Health only shows the sheet for what hasn't been answered yet.
    static func request(_ healthStore: HKHealthStore = HKHealthStore()) async throws {
        var share: Set<HKSampleType> = [HKObjectType.workoutType()]
        if savesWorkouts {
            share.formUnion([HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)])
        }
        try await healthStore.requestAuthorization(toShare: share, read: [HKQuantityType(.heartRate), HKObjectType.workoutType()])
    }

    /// Ends a workout session's collection, then saves the workout to Health or throws it away.
    static func close(_ builder: HKLiveWorkoutBuilder, saving: Bool) async {
        do {
            try await builder.endCollection(at: .now)
            guard saving else {
                builder.discardWorkout()
                return
            }
            try await builder.finishWorkout()
            TraceLog.record(.watch, "Saved the workout to Health")
        } catch {
            builder.discardWorkout()
            Logger.sync.error("Workout not saved to Health: \(error.localizedDescription)")
            TraceLog.record(.watch, "Workout not saved to Health: \(TraceLog.describe(error))")
        }
    }
}
