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

    @Test("During a paused workout the sheet warns on its first and last pages, and Turn On skips the workout")
    func sheetDuringAWorkout() async throws {
        let store = PowerJackStore(inMemory: true)
        let program = try makeStartedProgram(in: store)
        let container = try #require(store.container)
        let underway = try #require(program.nextWorkout)
        underway.startAndCascade()
        let logged = try #require(underway.workoutExercises.first?.workoutSets.first)
        logged.reps = 8
        logged.weightTenthsPounds = 1350
        logged.complete()
        underway.pause()
        try container.mainContext.save()

        let screen = try await HostedView(TravelModeSheet(program: program).modelContainer(container))
        defer { screen.close() }

        #expect(screen.contains("Traveling?"), "\(screen.labels)")
        #expect(screen.contains(TravelModeSheet.skipWarningText), "\(screen.labels)")
        #expect(await screen.tap("Continue"), "\(screen.labels)")
        #expect(!screen.contains(TravelModeSheet.skipWarningText), "\(screen.labels)")
        #expect(await screen.tap("Continue"), "\(screen.labels)")
        // Day 1 is underway and will be skipped, so the rest of week 1 can be skipped too.
        #expect(screen.contains("When you're back"), "\(screen.labels)")
        #expect(screen.contains("Pick up at Week 1 · Day 2"), "\(screen.labels)")
        #expect(await screen.tap("Continue"), "\(screen.labels)")
        #expect(await screen.tap("No, I'll take a break"), "\(screen.labels)")
        #expect(screen.contains(TravelModeSheet.skipWarningText), "\(screen.labels)")
        #expect(await screen.tap("Turn On", settleFor: .milliseconds(600)), "\(screen.labels)")

        #expect(program.isOnTrip())
        #expect(underway.status == .skipped)
        #expect(logged.status == .complete && logged.reps == 8 && logged.weightTenthsPounds == 1350)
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

    @Test("A travel plan asks for equipment, time and days, shows the built days, and Turn On starts it")
    func sheetTurnsOnATravelPlan() async throws {
        let store = PowerJackStore(inMemory: true)
        let program = try makeStartedProgram(in: store, workoutsPerWeek: 3)
        let container = try #require(store.container)

        let screen = try await HostedView(TravelModeSheet(program: program).modelContainer(container))
        defer { screen.close() }

        #expect(await screen.tap("Continue"), "\(screen.labels)")
        #expect(await screen.tap("Continue"), "\(screen.labels)")
        #expect(await screen.tap("Yes, use a short travel plan"), "\(screen.labels)")
        #expect(screen.contains("What equipment will you have?"), "\(screen.labels)")
        for option in TravelEquipment.allCases {
            #expect(screen.label(startingWith: option.title) != nil, "\(screen.labels)")
        }
        let hotel = try #require(screen.label(startingWith: "Hotel gym"), "\(screen.labels)")
        #expect(await screen.tap(hotel), "\(screen.labels)")
        #expect(screen.contains("How long can you train?") && screen.contains("Days per week?"), "\(screen.labels)")
        #expect(screen.contains("20 min") && screen.contains("60 min"), "\(screen.labels)")
        #expect(await screen.tap("Continue", settleFor: .milliseconds(600)), "\(screen.labels)")

        #expect(screen.contains("Your travel plan"), "\(screen.labels)")
        // Each day is one card to tap, read as its day, exercises and sets.
        let dayOne = try #require(screen.label(startingWith: "Day 1, "), "\(screen.labels)")
        #expect(screen.label(startingWith: "Day 3, ") != nil && screen.contains("Rebuild"), "\(screen.labels)")
        #expect(dayOne.contains("\(WorkoutExercise.initialSets) sets"), "\(dayOne)")
        #expect(await screen.tap("Rebuild"), "\(screen.labels)")
        #expect(await screen.tap("Turn On", settleFor: .milliseconds(600)), "\(screen.labels)")

        let trip = try #require(program.currentTrip())
        let travel = try #require(trip.travelProgram)
        #expect(trip.trains && trip.equipment == .hotel && trip.minutes == 30 && trip.daysPerWeek == 3)
        #expect(travel.workoutsPerWeek == 3 && program.workoutToStart() === travel.ownNextWorkout)
    }

    @Test("Days a week stop at the program's own days, and Edit or a Day card opens that day in the template editor")
    func editTravelPlanDays() async throws {
        let store = PowerJackStore(inMemory: true)
        let program = try makeStartedProgram(in: store)
        let container = try #require(store.container)

        let screen = try await HostedView(TravelModeSheet(program: program, windRunInstalled: false).modelContainer(container))
        defer { screen.close() }

        #expect(await screen.tap("Continue"), "\(screen.labels)")
        #expect(await screen.tap("Continue"), "\(screen.labels)")
        #expect(await screen.tap("Yes, use a short travel plan"), "\(screen.labels)")
        let hotel = try #require(screen.label(startingWith: "Hotel gym"), "\(screen.labels)")
        #expect(await screen.tap(hotel), "\(screen.labels)")
        // A two-day program trains at most two days a week away.
        let three = await screen.selectSegment("3"), four = await screen.selectSegment("4")
        #expect(!three && !four)
        #expect(await screen.selectSegment("2"))
        #expect(await screen.tap("Continue", settleFor: .milliseconds(600)), "\(screen.labels)")

        let dayTwo = try #require(screen.label(startingWith: "Day 2"), "\(screen.labels)")
        #expect(screen.label(startingWith: "Day 3") == nil, "\(screen.labels)")
        #expect(screen.contains("Edit") && screen.contains("Rebuild"), "\(screen.labels)")
        let dayOne = try #require(screen.label(startingWith: "Day 1"), "\(screen.labels)")
        let firstOfDayOne = try #require(dayOne.components(separatedBy: ", ").dropFirst().first)
        let firstOfDayTwo = try #require(dayTwo.components(separatedBy: ", ").dropFirst().first)

        // A Day card opens the template editor on that day.
        #expect(await screen.tap(dayTwo, settleFor: .milliseconds(800)), "\(screen.labels)")
        #expect(screen.contains("Copy Day") && screen.contains("Add"), "\(screen.labels)")
        #expect(screen.contains(firstOfDayTwo) && !screen.contains(firstOfDayOne), "\(screen.labels)")
        #expect(await screen.goBack(), "\(screen.labels)")

        // Edit opens it on Day 1.
        #expect(await screen.tap("Edit", settleFor: .milliseconds(800)), "\(screen.labels)")
        #expect(screen.contains(firstOfDayOne) && !screen.contains(firstOfDayTwo), "\(screen.labels)")
    }

    @Test("Add a run? shows with Wind Run and 30 minutes or more, and the review ends run days with the run")
    func runToggle() async throws {
        let store = PowerJackStore(inMemory: true)
        let program = try makeStartedProgram(in: store, workoutsPerWeek: 3)
        let container = try #require(store.container)

        for installed in [false, true] {
            let screen = try await HostedView(TravelModeSheet(program: program, windRunInstalled: installed).modelContainer(container))
            defer { screen.close() }
            #expect(await screen.tap("Continue"), "\(screen.labels)")
            #expect(await screen.tap("Continue"), "\(screen.labels)")
            #expect(await screen.tap("Yes, use a short travel plan"), "\(screen.labels)")
            let hotel = try #require(screen.label(startingWith: "Hotel gym"), "\(screen.labels)")
            #expect(await screen.tap(hotel), "\(screen.labels)")
            #expect((screen.label(startingWith: "Add a run?") != nil) == installed, "\(screen.labels)")
            guard installed else { continue }

            #expect(await screen.tap("20 min"), "\(screen.labels)")
            #expect(screen.label(startingWith: "Add a run?") == nil, "\(screen.labels)")
            #expect(await screen.tap("45 min"), "\(screen.labels)")
            let toggle = try #require(screen.label(startingWith: "Add a run?"), "\(screen.labels)")
            #expect(toggle.contains("20 min in Wind Run at the end of 2 days a week"), "\(toggle)")
            #expect(await screen.tap(toggle), "\(screen.labels)")
            #expect(await screen.tap("Continue", settleFor: .milliseconds(600)), "\(screen.labels)")
            #expect(screen.labels.count { $0.hasPrefix("Day ") && $0.hasSuffix(", Run, 20 min") } == 2, "\(screen.labels)")
        }
    }

    @Test("On a training trip the program page shows the travel workout and the trip's weeks in the grid")
    func trainingTripPage() async throws {
        let store = PowerJackStore(inMemory: true)
        let program = try makeStartedProgram(in: store)
        let context = try #require(store.container?.mainContext)
        let end = Calendar.current.date(byAdding: .day, value: 10, to: .now)!
        let builder = TravelPlanBuilder(program: program, equipment: .dumbbells, minutes: 20, daysPerWeek: 2,
                                        exercises: try context.fetch(FetchDescriptor<Exercise>()))
        let plan = try #require(builder.build())
        let trip = try #require(program.startTrainingTrip(until: end, skipRestOfWeek: false, plan: plan, equipment: .dumbbells, minutes: 20))
        try context.save()

        let screen = try await HostedView(programPage(program, in: store))
        defer { screen.close() }
        let labels = screen.labels
        #expect(screen.contains("Travel Week 1 · Day 1"), "\(labels)")
        #expect(screen.contains("Start Workout"), "\(labels)")
        #expect(screen.contains("Travel until \(trip.end.travelShortDay)"), "\(labels)")
        // The band's header, then a row per travel week with its days, before week 1.
        let band = try #require(labels.firstIndex(of: "Travel, \(trip.start.travelShortDay) to \(trip.end.travelShortDay)"), "\(labels)")
        let weekOne = try #require(labels.firstIndex(of: "Travel week 1"), "\(labels)")
        let weekTwo = try #require(labels.firstIndex(of: "Travel week 2"), "\(labels)")
        #expect(band < weekOne && weekOne < weekTwo && weekTwo < (labels.firstIndex(of: "Wk 1") ?? 0), "\(labels)")
        #expect(labels.contains("Travel week 1, Day 1, up next") && labels.contains("Travel week 1, Day 2, planned"), "\(labels)")
        #expect(!labels.contains("Travel week 1, Day 3, planned"), "\(labels)")
    }

    private func programPage(_ program: Program, in store: PowerJackStore) -> some View {
        NavigationPreviewHost(modelContainer: store.container!) {
            ProgramDetailView(program: program)
        }
    }

    private func makeStartedProgram(in store: PowerJackStore, workoutsPerWeek: Int = 2) throws -> Program {
        let context = try #require(store.container?.mainContext)
        // Travel plans build from the built-in exercises.
        try ExerciseCatalog.seed(in: context)
        let exercise = Exercise(exerciseName: "Bench", exerciseEquipment: .barbell, primaryMuscleFocus: .chest)
        context.insert(exercise)
        let template = TemplateProgram(templateName: "Travel Test", workoutsPerWeek: workoutsPerWeek, templateMuscleFocus: [.chest])
        for _ in 0..<workoutsPerWeek {
            template.addTemplateWorkout().addTemplateExercise(exercise: exercise)
        }
        context.insert(template)
        let program = Program(programLengthWeeks: 3, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        try context.save()
        return program
    }
}
