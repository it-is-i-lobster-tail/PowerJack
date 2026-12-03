//
//  EnteredMaxUpgradeTests.swift
//  PowerJackTests
//
//  Stores saved before a lifter could set their own max load with none set, and a max set afterwards
//  is still there when the store opens again.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct EnteredMaxUpgradeTests {
    @Test("Old stores load with no entered max, then keep one once it's set", arguments: UpgradeFixture.bundled)
    func oldStoreKeepsEnteredMax(from fixture: UpgradeFixture) throws {
        let url = try copyStore(of: fixture)

        do {
            let container = try open(url, keep: false)
            let context = container.mainContext
            try ExerciseCatalog.seed(in: context)
            let exercises = try context.fetch(FetchDescriptor<Exercise>())
            #expect(!exercises.isEmpty && exercises.allSatisfy { $0.enteredMaxPoundsValue == nil && $0.enteredMaxAtValue == nil }, "\(fixture.version)")
            let deadlift = try #require(exercises.first { $0.catalogID == "barbell-deadlift" }, "\(fixture.version)")
            deadlift.changeMax(to: 405, in: context)
        }

        let context = try open(url).mainContext
        let deadlift = try #require(try context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.catalogID == "barbell-deadlift" })).first)
        #expect(deadlift.enteredMaxPoundsValue == 405, "\(fixture.version)")
        #expect(LiftMax.entered(for: deadlift) == 405, "\(fixture.version)")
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
        let folder = URL.temporaryDirectory.appending(path: "EnteredMaxUpgradeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "default.store")
        try FileManager.default.copyItem(at: fixture.store, to: url)
        return url
    }
}
