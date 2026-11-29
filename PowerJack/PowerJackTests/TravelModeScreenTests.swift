//
//  TravelModeScreenTests.swift
//  PowerJackTests
//
//  The Travel Mode sheet turns a break trip on, and the program page then shows the break instead of
//  Start Workout.
//

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import PowerJack

@MainActor
@Suite(.serialized)
struct TravelModeScreenTests {
    @Test("Travel Mode asks one question per page, then Turn On pauses the program")
    func sheetTurnsOnABreak() async throws {
        let store = PowerJackStore(inMemory: true)
        let program = try makeStartedProgram(in: store)
        let container = try #require(store.container)

        let screen = try await HostedView(TravelModeSheet(program: program).modelContainer(container))
        defer { screen.close() }

        #expect(screen.contains("Traveling?"), "\(screen.labels)")
        #expect(await screen.tap("Continue"), "\(screen.labels)")
        #expect(screen.contains("When should your program start again?"), "\(screen.labels)")
        #expect(screen.contains("Pick the day you want to be back on your normal program, not the day you get home."), "\(screen.labels)")
        // Nothing is done yet this week, so there's nothing to skip.
        #expect(!screen.contains("When you're back"), "\(screen.labels)")
        #expect(await screen.tap("Continue"), "\(screen.labels)")
        #expect(screen.contains("Will you train while you're away?"), "\(screen.labels)")
        #expect(await screen.tap("No, I'll take a break"), "\(screen.labels)")
        let summary = try #require(screen.label(startingWith: "Program paused until"), "\(screen.labels)")
        #expect(await screen.tap("Turn On", settleFor: .milliseconds(600)), "\(screen.labels)")

        let trip = try #require(program.currentTrip())
        #expect(summary == "Program paused until \(trip.end.travelDay).")
        #expect(program.isOnTrip() && program.status == .active)
    }

    @Test("While on a break the program page shows the break and the band, with nothing to start")
    func pausedProgramPage() async throws {
        let store = PowerJackStore(inMemory: true)
        let program = try makeStartedProgram(in: store)
        let end = Calendar.current.date(byAdding: .day, value: 7, to: .now)!
        let trip = try #require(program.startTrip(until: end, skipRestOfWeek: false))
        try store.container!.mainContext.save()

        let screen = try await HostedView(programPage(program, in: store))
        defer { screen.close() }
        #expect(screen.contains("On a break until \(trip.end.travelDay)"), "\(screen.labels)")
        #expect(!screen.contains("Start Workout"), "\(screen.labels)")
        #expect(screen.contains("Travel until \(trip.end.travelShortDay)"), "\(screen.labels)")
        // The band comes before week 1, since none of it was done.
        let labels = screen.labels
        let band = try #require(labels.firstIndex { $0.hasPrefix("Travel, ") }, "\(labels)")
        #expect(band < (labels.firstIndex(of: "Wk 1") ?? 0), "\(labels)")
    }

    private func programPage(_ program: Program, in store: PowerJackStore) -> some View {
        NavigationPreviewHost(modelContainer: store.container!) {
            ProgramDetailView(program: program)
        }
    }

    private func makeStartedProgram(in store: PowerJackStore) throws -> Program {
        let context = try #require(store.container?.mainContext)
        let exercise = Exercise(exerciseName: "Bench", exerciseEquipment: .barbell, primaryMuscleFocus: .chest)
        context.insert(exercise)
        let template = TemplateProgram(templateName: "Travel Test", workoutsPerWeek: 2, templateMuscleFocus: [.chest])
        template.addTemplateWorkout().addTemplateExercise(exercise: exercise)
        template.addTemplateWorkout().addTemplateExercise(exercise: exercise)
        context.insert(template)
        let program = Program(programLengthWeeks: 3, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        try context.save()
        return program
    }
}
