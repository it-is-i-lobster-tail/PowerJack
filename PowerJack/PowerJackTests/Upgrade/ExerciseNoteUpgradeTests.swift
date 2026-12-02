//
//  ExerciseNoteUpgradeTests.swift
//  PowerJackTests
//
//  Stores saved before exercise notes existed load with none, and the program running in each one can
//  then keep a note on one of its days across a relaunch.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct ExerciseNoteUpgradeTests {
    @Test("Old stores load with no notes, then keep one on a day of the running program", arguments: UpgradeFixture.bundled)
    func oldStoreKeepsANote(from fixture: UpgradeFixture) throws {
        let url = try copyStore(of: fixture)

        do {
            let container = try open(url, keep: false)
            let context = container.mainContext
            try ExerciseCatalog.seed(in: context)
            try TemplateCatalog.seed(in: context)
            #expect(try context.fetchCount(FetchDescriptor<ExerciseNote>()) == 0, "\(fixture.version)")
            let programs = try context.fetch(FetchDescriptor<Program>())
            #expect(programs.allSatisfy { $0.exerciseNotes.isEmpty }, "\(fixture.version)")

            let program = try #require(programs.active, "\(fixture.version)")
            let row = try #require(program.nextWorkout?.workoutExercises.first { $0.canEditNote }, "\(fixture.version)")
            row.setNote("Belt on")
            try context.save()
        }

        let container = try open(url)
        let context = container.mainContext
        let program = try #require(try context.fetch(FetchDescriptor<Program>()).active, "\(fixture.version)")
        let row = try #require(program.nextWorkout?.workoutExercises.first { $0.canEditNote }, "\(fixture.version)")
        #expect(row.note == "Belt on", "\(fixture.version)")
        #expect(program.exerciseNotes.count == 1, "\(fixture.version)")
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
        let folder = URL.temporaryDirectory.appending(path: "ExerciseNoteUpgradeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "default.store")
        try FileManager.default.copyItem(at: fixture.store, to: url)
        return url
    }
}
