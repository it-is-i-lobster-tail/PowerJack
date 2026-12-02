//
//  RulesVersionUpgradeTests.swift
//  PowerJackTests
//
//  Stores saved before rules versions existed read as version 1. A program behind the current rules is
//  updated on launch without losing anything the lifter logged, and training carries on.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct RulesVersionUpgradeTests {
    @Test("Old stores read as rules version 1 and nothing is marked changed by hand", arguments: UpgradeFixture.bundled)
    func oldStoreReadsVersionOne(from fixture: UpgradeFixture) throws {
        let container = try open(fixture)
        let context = container.mainContext
        let programs = try context.fetch(FetchDescriptor<Program>())
        #expect(programs.allSatisfy { $0.rulesVersionValue == nil && $0.rulesVersion == 1 }, "\(fixture.version)")
        let rows = try context.fetch(FetchDescriptor<WorkoutExercise>())
        let kept = WorkoutExercise.$keepingHandChanges.withValue(true) { rows.filter(\.keepsHandChanges).count }
        #expect(kept == 0, "\(fixture.version)")
    }

    @Test("A program behind the rules is updated on launch, keeping every logged set", arguments: UpgradeFixture.bundled)
    func behindProgramUpdatesSafely(from fixture: UpgradeFixture) throws {
        let container = try open(fixture)
        let context = container.mainContext
        let program = try #require(try context.fetch(FetchDescriptor<Program>()).active, "\(fixture.version)")
        let started = program.programWeeks.flatMap(\.workouts).filter { $0.status != .planned }
        let startedPlans = started.map(\.planSummary)
        program.rulesVersionValue = 0

        Program.updateAllToCurrentRules(in: context)

        #expect(program.rulesVersion == ProgressionRulesVersion.current, "\(fixture.version)")
        #expect(started.map(\.planSummary) == startedPlans, "\(fixture.version)")
        let saved = try JSONDecoder().decode(UpgradeManifest.self, from: Data(contentsOf: fixture.manifest))
        try UpgradeCheck.verify(container, against: saved, from: fixture.version)
    }

    /// Stores stay open for the whole run, like `PowerJackSeed.makeInMemoryContainer()`.
    private static var kept: [ModelContainer] = []

    /// Opens a copy of the fixture's store, so the fixture never changes, and seeds it like the app's launch.
    private func open(_ fixture: UpgradeFixture) throws -> ModelContainer {
        let folder = URL.temporaryDirectory.appending(path: "RulesVersionUpgradeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "default.store")
        try FileManager.default.copyItem(at: fixture.store, to: url)
        let configuration = ModelConfiguration(schema: PowerJackSchema.schema, url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: PowerJackSchema.schema, configurations: [configuration])
        Self.kept.append(container)
        try ExerciseCatalog.adoptSameNameCopies(in: container.mainContext, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        try ExerciseCatalog.seed(in: container.mainContext)
        try TemplateCatalog.seed(in: container.mainContext)
        BandList.seed(in: container.mainContext, oncePerDevice: nil)
        return container
    }
}
