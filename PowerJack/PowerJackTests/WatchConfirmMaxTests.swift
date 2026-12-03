//
//  WatchConfirmMaxTests.swift
//  PowerJackTests
//
//  A strength exercise's first max and how long the lifter has been lifting, answered on the watch:
//  the iPhone applies the answers, its own answer stands, and the watch knows the level from the
//  iPhone's history without asking.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
@Suite(.serialized)
struct WatchConfirmMaxTests {
    private let yearSeconds = 365.25 * 86_400

    init() {
        UserDefaults.standard.set(WeightUnit.pounds.rawValue, forKey: AppSettings.Key.weightUnit)
        UserDefaults.standard.removeObject(forKey: AppSettings.Key.healthStrengthSince)
    }

    @Test("A max confirmed on the watch plans the exercise on the iPhone too")
    func maxReachesIPhone() throws {
        let devices = try TwoDevices(type: .strength)
        let (phoneExercise, watchExercise) = try startedStrengthExercise(on: devices)

        devices.onWatch { $0.confirmMax(of: watchExercise, pounds: 300) }
        #expect(watchExercise.liftMaxPounds == 300)
        try devices.sendChanges()

        #expect(!phoneExercise.needsLiftMaxConfirmation)
        #expect(phoneExercise.liftMaxPounds == 300)
        #expect(phoneExercise.exercise?.enteredMaxPoundsValue == 300)
        #expect(phoneExercise.workingSets.map(\.weightTenthsPounds) == watchExercise.workingSets.map(\.weightTenthsPounds))
        #expect(phoneExercise.workingSets.allSatisfy { $0.weightTenthsPounds != nil })
    }

    @Test("I Don't Know on the watch has the iPhone work up by feel")
    func byFeelReachesIPhone() throws {
        let devices = try TwoDevices(type: .strength)
        let (phoneExercise, watchExercise) = try startedStrengthExercise(on: devices)

        devices.onWatch { $0.confirmMax(of: watchExercise, pounds: nil) }
        try devices.sendChanges()

        #expect(phoneExercise.progressionCode == WorkoutExercise.LiftCode.feel)
        #expect(!phoneExercise.needsLiftMaxConfirmation)
        #expect(!watchExercise.needsLiftMaxConfirmation)
    }

    @Test("A max confirmed on the iPhone first stands, and closes the question on the watch")
    func iPhoneAnswerStands() throws {
        let devices = try TwoDevices(type: .strength)
        let (phoneExercise, watchExercise) = try startedStrengthExercise(on: devices)

        phoneExercise.confirmLiftMax(pounds: 300)
        try devices.phoneContext.save()
        devices.onWatch { $0.confirmMax(of: watchExercise, pounds: 250) }
        try devices.sendChanges()

        #expect(phoneExercise.liftMaxPounds == 300)
        #expect(watchExercise.liftMaxPounds == 300)
        #expect(!watchExercise.needsLiftMaxConfirmation)
    }

    @Test("How long they've lifted, answered on the watch, is kept on the iPhone unless it was answered there")
    func levelReachesIPhone() throws {
        let devices = try TwoDevices(type: .strength)
        let (_, watchExercise) = try startedStrengthExercise(on: devices)

        devices.onWatch { $0.chooseLevel(.advanced, before: watchExercise, defaults: devices.replicaDefaults) }
        try devices.sendChanges()
        #expect(LiftingLevel.current(in: devices.phoneContext, defaults: devices.phoneDefaults) == .advanced)

        LiftingLevel.choose(.beginner, defaults: devices.phoneDefaults)
        devices.onWatch { $0.chooseLevel(.intermediate, before: watchExercise, defaults: devices.replicaDefaults) }
        try devices.sendChanges()
        #expect(LiftingLevel.current(in: devices.phoneContext, defaults: devices.phoneDefaults) == .beginner)
    }

    @Test("Older iPhones can't place the answers, so they skip them instead of failing")
    func olderIPhonesSkip() throws {
        let devices = try TwoDevices(type: .strength)
        let (_, watchExercise) = try startedStrengthExercise(on: devices)

        devices.onWatch {
            $0.chooseLevel(.advanced, before: watchExercise, defaults: devices.replicaDefaults)
            $0.confirmMax(of: watchExercise, pounds: 300)
        }
        let phoneProgram = try devices.phoneProgram
        for change in devices.replica.pending {
            // What an older iPhone reads: an entry on a set it can't find, so it counts the change as applied.
            #expect(change.action == .enterSet(weightTenthsPounds: nil, reps: nil))
            #expect(phoneProgram.workoutSet(at: change.row) == nil)
        }
        // And a program from an older iPhone, without the iPhone's history, still reads on the watch.
        let snapshot = try devices.referee.snapshot(in: devices.phoneContext)
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        json["firstLifted"] = nil
        let older = try JSONDecoder().decode(ProgramSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(older.firstLifted == nil)
    }

    @Test("The watch knows the level from the iPhone's history once it goes back a year")
    func levelKnownFromIPhoneHistory() throws {
        let devices = try TwoDevices(type: .strength)
        try devices.sendProgram()
        #expect(!LiftingLevel.isKnown(in: devices.watchContext, defaults: devices.replicaDefaults))

        importSet(daysAgo: 200, into: devices.phoneContext)
        try devices.sendProgram()
        #expect(!LiftingLevel.isKnown(in: devices.watchContext, defaults: devices.replicaDefaults), "under a year of history doesn't say")

        importSet(daysAgo: 800, into: devices.phoneContext)
        try devices.sendProgram()
        #expect(LiftingLevel.isKnown(in: devices.watchContext, defaults: devices.replicaDefaults))
        #expect(LiftingLevel.current(in: devices.watchContext, defaults: devices.replicaDefaults) == .intermediate)
    }

    @Test("A level chosen on the iPhone is known on the watch through its settings")
    func chosenLevelKnown() throws {
        let defaults = try #require(UserDefaults(suiteName: "WatchConfirmMaxTests.\(UUID().uuidString)"))
        #expect(!LiftingLevel.isKnown(in: nil, defaults: defaults))
        let phoneSettings = try #require(UserDefaults(suiteName: "WatchConfirmMaxTests.\(UUID().uuidString)"))
        LiftingLevel.choose(.advanced, defaults: phoneSettings)
        SettingsSync(defaults: defaults).apply(SettingsSync(defaults: phoneSettings).settings)
        #expect(LiftingLevel.isKnown(in: nil, defaults: defaults))
        #expect(LiftingLevel.current(in: nil, defaults: defaults) == .advanced)
    }

    // MARK: Helpers

    /// The iPhone starts its next workout and the watch gets it: a strength exercise waiting for its max, on each device.
    private func startedStrengthExercise(on devices: TwoDevices) throws -> (phone: WorkoutExercise, watch: WorkoutExercise) {
        let program = try devices.phoneProgram
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        workout.startAndCascade()
        try devices.phoneContext.save()
        let phoneExercise = try #require(workout.workoutExercises.first { $0.needsLiftMaxConfirmation })
        try devices.sendProgram()
        let path = try #require(RowPath(workout))
        let watchWorkout = try #require(try devices.watchProgram.workout(at: path))
        let watchExercise = try #require(watchWorkout.workoutExercises.first { $0.syncID == phoneExercise.syncID })
        #expect(watchExercise.needsLiftMaxConfirmation)
        return (phoneExercise, watchExercise)
    }

    private func importSet(daysAgo days: Double, into context: ModelContext) {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let imported = ImportedSet()
        imported.trainingDay = formatter.string(from: .now.addingTimeInterval(-days * 86_400))
        context.insert(imported)
    }
}
