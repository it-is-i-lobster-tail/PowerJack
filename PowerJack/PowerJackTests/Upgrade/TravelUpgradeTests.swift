//
//  TravelUpgradeTests.swift
//  PowerJackTests
//
//  Stores saved before Travel Mode existed load with no trips, and the program running in each one can
//  then take a break trip, or train on a travel plan, keep it across a relaunch, and pick up again when it ends.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct TravelUpgradeTests {
    @Test("Old stores load with no trips, then pause for a trip and pick up again", arguments: UpgradeFixture.bundled)
    func oldStoreTakesATrip(from fixture: UpgradeFixture) throws {
        let url = try copyStore(of: fixture)
        let end = Calendar.current.date(byAdding: .day, value: 5, to: .now) ?? .now

        do {
            let container = try open(url, keep: false)
            let context = container.mainContext
            try ExerciseCatalog.seed(in: context)
            try TemplateCatalog.seed(in: context)
            #expect(try context.fetchCount(FetchDescriptor<Trip>()) == 0, "\(fixture.version)")
            let programs = try context.fetch(FetchDescriptor<Program>())
            #expect(programs.allSatisfy { $0.trips.isEmpty && $0.travelPausedUntilValue == nil }, "\(fixture.version)")

            let program = try #require(programs.active, "\(fixture.version)")
            // The fixture stops mid-workout, and a trip starts between workouts.
            if let workout = program.nextWorkout, workout.status == .active {
                program.skipWorkout(workout)
            }
            #expect(program.startTrip(until: end, skipRestOfWeek: false) != nil, "\(fixture.version)")
            try context.save()
        }

        let container = try open(url)
        let context = container.mainContext
        let program = try #require(try context.fetch(FetchDescriptor<Program>()).active, "\(fixture.version)")
        let next = try #require(program.nextWorkout, "\(fixture.version)")
        let trip = try #require(program.currentTrip(), "\(fixture.version)")
        #expect(program.isOnTrip() && program.workoutToStart() == nil && program.status == .active, "\(fixture.version)")

        trip.endEarly()
        program.endFinishedTrips()
        try context.save()
        #expect(program.workoutToStart() === next && next.status == .planned, "\(fixture.version)")
        #expect(program.trips.count == 1, "\(fixture.version)")
    }

    @Test("Old stores load with no travel plans, then train on one for a trip and drop it at the end", arguments: UpgradeFixture.bundled)
    func oldStoreTrainsOnATrip(from fixture: UpgradeFixture) throws {
        let url = try copyStore(of: fixture)
        let end = Calendar.current.date(byAdding: .day, value: 9, to: .now) ?? .now

        do {
            let container = try open(url, keep: false)
            let context = container.mainContext
            try ExerciseCatalog.seed(in: context)
            try TemplateCatalog.seed(in: context)
            let programs = try context.fetch(FetchDescriptor<Program>())
            #expect(programs.allSatisfy { !$0.isTravel && $0.travelTripValue == nil }, "\(fixture.version)")

            let program = try #require(programs.active, "\(fixture.version)")
            if let workout = program.nextWorkout, workout.status == .active {
                program.skipWorkout(workout)
            }
            let builder = TravelPlanBuilder(program: program, equipment: .dumbbells, minutes: 30, daysPerWeek: 2,
                                            exercises: try context.fetch(FetchDescriptor<Exercise>()))
            let plan = try #require(builder.build(), "\(fixture.version)")
            #expect(program.startTrainingTrip(until: end, skipRestOfWeek: false, plan: plan, equipment: .dumbbells, minutes: 30) != nil,
                    "\(fixture.version)")
            try context.save()
        }

        let container = try open(url)
        let context = container.mainContext
        let programs = try context.fetch(FetchDescriptor<Program>())
        let program = try #require(programs.active, "\(fixture.version)")
        let paused = try #require(program.ownNextWorkout, "\(fixture.version)")
        let trip = try #require(program.currentTrip(), "\(fixture.version)")
        let travel = try #require(trip.travelProgram, "\(fixture.version)")
        #expect(travel.isTravel && travel.status == .active && trip.trains, "\(fixture.version)")
        #expect(program.workoutToStart() === travel.ownNextWorkout, "\(fixture.version)")
        #expect(try context.fetch(FetchDescriptor<Program>(predicate: Program.ownRows)).allSatisfy { !$0.isTravel }, "\(fixture.version)")

        program.endTripNow(trip)
        try context.save()
        #expect(travel.status == .stopped, "\(fixture.version)")
        #expect(program.workoutToStart() === paused && paused.status == .planned, "\(fixture.version)")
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
        let folder = URL.temporaryDirectory.appending(path: "TravelUpgradeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "default.store")
        try FileManager.default.copyItem(at: fixture.store, to: url)
        return url
    }
}
