//
//  CardioUpgradeTests.swift
//  PowerJackTests
//
//  Stores saved before cardio steps existed load with no cardio, and the workout running in each one can
//  then take a cardio step, keep it across a relaunch, finish it from Wind Run's result, and carry it into
//  the next week with every lift still planned.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct CardioUpgradeTests {
    @Test("Old stores load with no cardio, then run a cardio step and carry it on", arguments: UpgradeFixture.bundled)
    func oldStoreRunsACardioStep(from fixture: UpgradeFixture) throws {
        let url = try copyStore(of: fixture)
        let store = PowerJackRunStore(folder: URL.temporaryDirectory.appending(path: "CardioUpgradeTests-\(UUID().uuidString)"))

        let liftCount: Int
        do {
            let container = try open(url, keep: false)
            let context = container.mainContext
            try ExerciseCatalog.seed(in: context)
            try TemplateCatalog.seed(in: context)
            let rows = try context.fetch(FetchDescriptor<WorkoutExercise>())
            #expect(!rows.isEmpty && rows.allSatisfy { !$0.isCardio && $0.cardioRunIDValue == nil && $0.cardioSecondsValue == nil }, "\(fixture.version)")
            #expect(try context.fetch(FetchDescriptor<TemplateExercise>()).allSatisfy { $0.cardioPlan == nil }, "\(fixture.version)")

            let program = try #require(try context.fetch(FetchDescriptor<Program>()).active, "\(fixture.version)")
            let workout = try #require(program.nextWorkout, "\(fixture.version)")
            if workout.status == .planned {
                program.prepareToStart(workout)
                workout.startAndCascade()
            }
            liftCount = workout.workoutExercises.count
            let layout = workout.workoutExercises.compactMap { row in
                row.exercise.map { (workoutExercise: Optional(row), exercise: $0, supersetID: row.supersetID) }
            } + [(workoutExercise: nil, exercise: ExerciseCatalog.cardio(in: context), supersetID: nil)]
            let applied = workout.applyLayout(layout)
            ProgramLayoutDraft.applyCardio(
                from: [TemplateExerciseDraft(order: 0, exercise: ExerciseCatalog.cardio(in: context), cardio: .time(minutes: 20))],
                to: applied
            )
            #expect(PowerJackRunBridge.sync(in: context, store: store), "\(fixture.version)")
            try context.save()
        }

        let container = try open(url)
        let context = container.mainContext
        let program = try #require(try context.fetch(FetchDescriptor<Program>()).active, "\(fixture.version)")
        let workout = try #require(program.nextWorkout, "\(fixture.version)")
        let step = try #require(workout.workoutExercises.first { $0.isCardio }, "\(fixture.version)")
        #expect(workout.workoutExercises.count == liftCount + 1, "\(fixture.version)")
        #expect(step.cardioPlan == .time(minutes: 20) && step.workoutSets.isEmpty && step.status == .active, "\(fixture.version)")
        let entry = try #require(store.entries().first, "\(fixture.version)")
        #expect(step.cardioRunIDValue == entry.id, "\(fixture.version)")

        store.save(entry.finished(seconds: 1_200, meters: 4_000, at: .now))
        #expect(PowerJackRunBridge.sync(in: context, store: store), "\(fixture.version)")
        #expect(step.status == .complete && step.cardioResult?.seconds == 1_200, "\(fixture.version)")

        // Finished the way the app does: anything not logged is skipped first.
        workout.skipRemainingSets()
        program.finishWorkout(workout)
        try context.save()
        // When that finished the week, the next one copied the day: the cardio step comes again, and every
        // lift is planned.
        let weekOrder = try #require(workout.programWeekValue?.order, "\(fixture.version)")
        if let sameDay = program.programWeeks.first(where: { $0.order == weekOrder + 1 })?.workouts.first(where: { $0.order == workout.order }) {
            #expect(sameDay.workoutExercises.contains { $0.isCardio && $0.workoutSets.isEmpty }, "\(fixture.version)")
            #expect(sameDay.liftExercises.allSatisfy { !$0.workoutSets.isEmpty }, "\(fixture.version)")
        }
        #expect(try context.fetch(FetchDescriptor<WorkoutExercise>()).allSatisfy { $0.exercise != nil }, "\(fixture.version)")
    }

    /// Stores stay open for the whole run, like `PowerJackSeed.makeInMemoryContainer()`.
    private static var kept: [ModelContainer] = []

    private func open(_ url: URL, keep: Bool = true) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: PowerJackSchema.schema, url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: PowerJackSchema.schema, configurations: [configuration])
        if keep { Self.kept.append(container) }
        return container
    }

    private func copyStore(of fixture: UpgradeFixture) throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "CardioUpgradeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "default.store")
        try FileManager.default.copyItem(at: fixture.store, to: url)
        return url
    }
}
