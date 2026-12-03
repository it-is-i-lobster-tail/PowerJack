//
//  TimedUpgradeTests.swift
//  PowerJackTests
//
//  Stores saved before timed sets open with every exercise counting reps.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct TimedUpgradeTests {
    @Test("Old stores open with no exercise timed", arguments: UpgradeFixture.bundled)
    func oldStoreHasNoTimedExercises(from fixture: UpgradeFixture) throws {
        let folder = URL.temporaryDirectory.appending(path: "TimedUpgradeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "default.store")
        try FileManager.default.copyItem(at: fixture.store, to: url)

        let configuration = ModelConfiguration(schema: PowerJackSchema.schema, url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: PowerJackSchema.schema, configurations: [configuration])
        Self.kept.append(container)
        let exercises = try container.mainContext.fetch(FetchDescriptor<Exercise>())
        #expect(!exercises.isEmpty, "\(fixture.version)")
        #expect(exercises.allSatisfy { !$0.isTimed && $0.syncState?.timed == nil }, "\(fixture.version)")
    }

    /// Stores stay open for the whole run, like `PowerJackSeed.makeInMemoryContainer()`.
    private static var kept: [ModelContainer] = []
}
