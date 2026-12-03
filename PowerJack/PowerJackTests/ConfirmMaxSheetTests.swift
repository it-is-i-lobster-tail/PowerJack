//
//  ConfirmMaxSheetTests.swift
//  PowerJackTests
//
//  The sheet a strength lift shows the first time a program reaches it: confirm the max, or work up by feel.
//

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import PowerJack

@MainActor
@Suite(.serialized)
struct ConfirmMaxSheetTests {
    private let container = PowerJackSeed.makeInMemoryContainer()
    private var context: ModelContext { container.mainContext }

    init() throws {
        UserDefaults.standard.set(WeightUnit.pounds.rawValue, forKey: AppSettings.Key.weightUnit)
        UserDefaults.standard.removeObject(forKey: AppSettings.Key.healthStrengthSince)
        LiftingLevel.choose(.intermediate)
        try ExerciseCatalog.seed(in: context)
    }

    @Test("With no lifting history, it asks how long they've lifted once, then shows the max")
    func asksLevelFirst() async throws {
        UserDefaults.standard.removeObject(forKey: AppSettings.Key.liftingSince)
        defer { LiftingLevel.choose(.intermediate) }
        let deadlift = try startedDeadlift(recordPounds: 300)
        let screen = try await HostedView(ConfirmMaxSheet(workoutExercise: deadlift, onConfirmed: {}).modelContainer(container))
        defer { screen.close() }

        #expect(screen.contains("How long have you been lifting?"), "\(screen.labels)")
        #expect(await screen.tap("3+ years"), "\(screen.labels)")
        #expect(await screen.waitUntil { screen.contains("Use 300 lb") }, "\(screen.labels)")
        #expect(LiftingLevel.current(in: context) == .advanced)
        #expect(LiftingLevel.isKnown(in: context))
    }

    @Test("Use confirms the max on screen, and a step up replans today's sets")
    func confirmMax() async throws {
        let deadlift = try startedDeadlift(recordPounds: 300)
        let screen = try await HostedView(ConfirmMaxSheet(workoutExercise: deadlift, onConfirmed: {}).modelContainer(container))
        defer { screen.close() }

        #expect(!screen.labels.contains { $0.hasPrefix("Today") }, "\(screen.labels)")
        #expect(screen.contains("Use 300 lb"), "\(screen.labels)")
        #expect(await screen.waitUntil { screen.hasAdjustable }, "\(screen.labels)")
        #expect(await screen.adjust(at: 0, increment: true), "\(screen.labels)")
        #expect(await screen.tap("Use 305 lb"), "\(screen.labels)")
        #expect(deadlift.liftMaxPounds == 305)
        #expect(deadlift.workingSets.map(\.weightTenthsPounds) == [2600, 2600, 2600])
        #expect(!deadlift.needsLiftMaxConfirmation)
    }

    @Test("The wheel moves in the equipment's load step, starting from the max snapped to it")
    func wheelUsesLoadStep() async throws {
        try await StrengthLoadSteps.$pinned.withValue([.barbell: 10]) {
            let deadlift = try startedDeadlift(recordPounds: 296)
            let screen = try await HostedView(ConfirmMaxSheet(workoutExercise: deadlift, onConfirmed: {}).modelContainer(container))
            defer { screen.close() }

            #expect(screen.contains("Use 300 lb"), "\(screen.labels)")
            #expect(await screen.waitUntil { screen.hasAdjustable }, "\(screen.labels)")
            #expect(await screen.adjust(at: 0, increment: true), "\(screen.labels)")
            #expect(await screen.tap("Use 310 lb"), "\(screen.labels)")
            #expect(deadlift.liftMaxPounds == 310)
        }
    }

    @Test("I Don't Know explains how to work up, then plans the lift by feel")
    func byFeel() async throws {
        let deadlift = try startedDeadlift(recordPounds: 300)
        let screen = try await HostedView(ConfirmMaxSheet(workoutExercise: deadlift, onConfirmed: {}).modelContainer(container))
        defer { screen.close() }

        #expect(await screen.tap("I Don't Know"), "\(screen.labels)")
        #expect(screen.contains("Work up to it today"), "\(screen.labels)")
        #expect(await screen.tap("Work Up by Feel"), "\(screen.labels)")
        #expect(deadlift.progressionCode == WorkoutExercise.LiftCode.feel)
        #expect(deadlift.workingSets.allSatisfy { $0.weightTenthsPounds == nil })
    }

    /// A started strength program's deadlift, waiting for its max to be confirmed.
    private func startedDeadlift(recordPounds: Double) throws -> WorkoutExercise {
        var record = StrengthLiftRecord(e1rmKg: recordPounds * WeightUnit.kilogramsPerPound, calibrationWeeksLeft: 0)
        record.lastTrained = .now.addingTimeInterval(-3 * 86_400)
        var state = StrengthState()
        state["barbell-deadlift"] = record
        context.insert(StrengthLog(date: .now.addingTimeInterval(-86_400), state: state))
        let deadlift = try #require(try context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.catalogID == "barbell-deadlift" })).first)
        let template = TemplateProgram(templateName: "Pull", workoutsPerWeek: 1, templateMuscleFocus: [], templateType: .strength)
        template.addTemplateWorkout().addTemplateExercise(exercise: deadlift)
        context.insert(template)
        let program = Program(programLengthWeeks: 4, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        workout.startAndCascade()
        let slot = try #require(workout.workoutExercises.first)
        #expect(slot.needsLiftMaxConfirmation)
        return slot
    }
}

