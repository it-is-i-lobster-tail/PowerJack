//
//  WatchSyncCostTests.swift
//  PowerJackTests
//
//  The iPhone sends its whole program several times for each change. The watch must only rewrite
//  what changed, and skip a copy it already has, or every set logged stalls its screen.
//

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import PowerJack

@MainActor
struct WatchSyncCostTests {
    /// Rows each save of `context` rewrote while `body` ran.
    private func rowsRewritten(in context: ModelContext, during body: () throws -> Void) rethrows -> [PersistentIdentifier] {
        var updated: [PersistentIdentifier] = []
        let observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: context, queue: nil) { note in
            let ids = note.userInfo?[ModelContext.NotificationKey.updatedIdentifiers.rawValue] as? [PersistentIdentifier] ?? []
            MainActor.assumeIsolated { updated += ids }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        try body()
        return updated
    }

    /// Saves of `context` while `body` ran.
    private func saves(of context: ModelContext, during body: () throws -> Void) rethrows -> Int {
        var count = 0
        let observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: context, queue: nil) { _ in
            MainActor.assumeIsolated { count += 1 }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        try body()
        return count
    }

    /// A watch that has the iPhone's program, with a workout started on the watch.
    private func started() throws -> (TwoDevices, Workout) {
        let devices = try TwoDevices(weeks: 6)
        try devices.sendProgram()
        let program = try devices.watchProgram
        let workout = try #require(program.nextWorkout)
        devices.onWatch { $0.start(workout, in: program) }
        try devices.sendChanges()
        return (devices, workout)
    }

    @Test("The iPhone's program applied again rewrites no row on the watch")
    func sameProgramRewritesNothing() throws {
        let (devices, _) = try started()
        let snapshot = try devices.referee.snapshot(in: devices.phoneContext)

        let rewritten = try rowsRewritten(in: devices.watchContext) {
            try devices.onWatch { _ in try snapshot.apply(to: devices.watchContext) }
        }

        #expect(rewritten.isEmpty)
    }

    @Test("A set logged on the iPhone rewrites only that set's rows on the watch")
    func changedSetRewritesOnlyIt() throws {
        let (devices, watchWorkout) = try started()
        let phoneWorkout = try #require(try devices.phoneProgram.nextWorkout)
        let phoneExercise = try #require(phoneWorkout.workoutExercises.first)
        let phoneSet = try #require(phoneExercise.nextSet)
        var entry = SetEntry(for: phoneSet, unit: .pounds)
        if entry.reps == nil { entry.reps = 8 }
        if entry.weightTenthsPounds == nil { entry.weight = 100 }
        phoneExercise.log(entry, on: phoneSet, at: .now)
        try devices.phoneContext.save()

        let rewritten = try rowsRewritten(in: devices.watchContext) { try devices.sendProgram() }

        let watchSet = try #require(watchWorkout.workoutExercises.first?.workoutSets.first { $0.syncID == phoneSet.syncID })
        #expect(watchSet.status == .complete)
        #expect(rewritten.contains(watchSet.persistentModelID))
        // The set, and at most a later set its weight carried to: never the whole program.
        let sets = try devices.watchContext.fetchCount(FetchDescriptor<WorkoutSet>())
        #expect(rewritten.count <= 3, "rewrote \(rewritten.count) of \(sets) sets' rows")
    }

    @Test("The same program arriving again is skipped")
    func repeatCopySkipped() throws {
        let (devices, watchWorkout) = try started()

        var applied: [Bool] = []
        let again = try saves(of: devices.watchContext) {
            applied.append(try devices.sendProgram())
            applied.append(try devices.sendProgram())
        }
        #expect(applied == [true, true])
        #expect(again == 0)

        // A set logged on the iPhone: the first copy is applied, the ones after it skipped.
        let phoneExercise = try #require(try devices.phoneProgram.nextWorkout?.workoutExercises.first)
        let phoneSet = try #require(phoneExercise.nextSet)
        var entry = SetEntry(for: phoneSet, unit: .pounds)
        if entry.reps == nil { entry.reps = 8 }
        if entry.weightTenthsPounds == nil { entry.weight = 100 }
        phoneExercise.log(entry, on: phoneSet, at: .now)
        try devices.phoneContext.save()
        let afterLog = try saves(of: devices.watchContext) {
            applied = [try devices.sendProgram(), try devices.sendProgram(), try devices.sendProgram()]
        }
        #expect(applied == [true, true, true])
        #expect(afterLog == 1)
        let watchSet = try #require(watchWorkout.workoutExercises.first?.workoutSets.first { $0.syncID == phoneSet.syncID })
        #expect(watchSet.status == .complete)
    }

    @Test("Rows iCloud brought make the same program apply again")
    func forgottenAfterImport() throws {
        let (devices, watchWorkout) = try started()
        let workoutSet = try #require(watchWorkout.workoutExercises.first?.nextSet)
        let planned = workoutSet.reps
        // Stands in for iCloud changing the watch's copy behind the program's back.
        workoutSet.reps = (planned ?? 8) + 3
        try devices.watchContext.save()

        devices.replica.forgetApplied()
        try devices.sendProgram()

        #expect(workoutSet.reps == planned)
    }

    @Test("Changes kept in memory are the ones saved, so a relaunched watch still sends them all")
    func pendingSurvivesRelaunch() throws {
        let (devices, watchWorkout) = try started()
        let exercise = try #require(watchWorkout.workoutExercises.first)
        let workoutSet = try #require(exercise.nextSet)
        var entry = SetEntry(for: workoutSet, unit: .pounds)
        devices.onWatch(together: false) { actions in
            for reps in 1...12 {
                entry.reps = reps
                actions.enter(entry, on: workoutSet, of: exercise)
            }
            actions.skipWarmups(of: exercise)
        }

        let relaunched = WatchReplica(defaults: devices.replicaDefaults)
        #expect(relaunched.pending == devices.replica.pending)
        // The dialing became one change, then Skip Warmups.
        #expect(relaunched.pending.count == 2)
    }
}

struct RestTicksTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func rest(seconds: TimeInterval) -> RestPeriod {
        RestPeriod(startedAt: start, endsAt: start.addingTimeInterval(seconds), exerciseName: "Squat", setNumber: 2, setCount: 3)
    }

    @Test("With no rest running, the countdown isn't redrawn")
    func noRest() {
        let now = start.addingTimeInterval(5)
        #expect(Array(RestTicks(rest: nil).entries(from: now, mode: .normal)) == [now])
        // A rest that's over needs nothing more either.
        let after = start.addingTimeInterval(120)
        #expect(Array(RestTicks(rest: rest(seconds: 90)).entries(from: after, mode: .normal)) == [after])
    }

    @Test("A running rest ticks on its whole seconds through its end")
    func runningRest() {
        let now = start.addingTimeInterval(87.4)
        let ticks = Array(RestTicks(rest: rest(seconds: 90)).entries(from: now, mode: .normal))
        #expect(ticks == [now, start.addingTimeInterval(88), start.addingTimeInterval(89), start.addingTimeInterval(90)])
    }
}
