//
//  EnteredMaxTests.swift
//  PowerJackTests
//
//  A max the lifter sets, on the confirm sheet or from the lift history sheet, is the lift's max until a
//  strength session started after it, and changing it plans every weight not yet lifted from it again.
//

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import PowerJack

@MainActor
@Suite(.serialized)
struct EnteredMaxTests {
    private let container = PowerJackSeed.makeInMemoryContainer()
    private var context: ModelContext { container.mainContext }

    init() throws {
        UserDefaults.standard.set(WeightUnit.pounds.rawValue, forKey: AppSettings.Key.weightUnit)
        try ExerciseCatalog.seed(in: context)
    }

    @Test("A confirmed max shows on the lift history sheet before any set is logged")
    func confirmedMaxShows() throws {
        let deadlift = try startedSlot()
        let exercise = try #require(deadlift.exercise)
        #expect(RepMaxes(for: exercise).rows.isEmpty)
        deadlift.confirmLiftMax(pounds: 315)
        let maxes = RepMaxes(for: exercise)
        #expect(maxes.oneRepMax == 315)
        #expect(maxes.isEntered)
        #expect(!maxes.rows.isEmpty && maxes.rows.allSatisfy(\.isEstimated))
    }

    @Test("I Don't Know forgets an entered max")
    func dontKnowClears() throws {
        let deadlift = try startedSlot()
        let exercise = try #require(deadlift.exercise)
        exercise.enterMax(pounds: 300)
        deadlift.confirmLiftMax(pounds: nil)
        #expect(exercise.enteredMaxPoundsValue == nil)
        #expect(LiftMax.entered(for: exercise) == nil)
    }

    @Test("An entered max beats history, and holds until a strength session started after it")
    func enteredBeatsHistory() throws {
        logRecord("barbell-deadlift", pounds: 400)
        let exercise = try self.exercise("barbell-deadlift")
        #expect(LiftMax.current(for: exercise) == 400)
        exercise.enterMax(pounds: 350, at: .now.addingTimeInterval(-60))
        #expect(LiftMax.current(for: exercise) == 350)

        let deadlift = try startedSlot()
        #expect(deadlift.liftMaxPounds == 350)
        deadlift.confirmLiftMax(pounds: 350)
        for set in deadlift.workingSets {
            set.weightTenthsPounds = 3100
            set.reps = 5
            deadlift.completeSet(set)
        }
        // The session started after the entry, so its sets move the max now.
        #expect(LiftMax.entered(for: exercise) == nil)
        #expect((LiftMax.current(for: exercise) ?? 0) > 350)
    }

    @Test("The sheet shows an entered max as set, even below a heavier logged single")
    func enteredIsPinned() {
        let maxes = RepMaxes(sets: [(320, 1)], oneRepMax: 300, isEntered: true, repRange: 1...3)
        #expect(maxes.oneRepMax == 300)
        #expect(maxes.isEntered)
        #expect(RepMaxes(sets: [(320, 1)], oneRepMax: 300, repRange: 1...3).oneRepMax == 320)
    }

    @Test("Changing the max replans today's unlogged lift and the weeks ahead, and keeps logged sets")
    func changeReplans() throws {
        let deadlift = try startedSlot()
        deadlift.confirmLiftMax(pounds: 300)
        let exercise = try #require(deadlift.exercise)
        exercise.changeMax(to: 400, in: context)
        #expect(deadlift.liftMaxPounds == 400)
        #expect(deadlift.workingSets.map(\.weightTenthsPounds) == [3400, 3400, 3400])
        #expect(LiftMax.current(for: exercise) == 400)

        // Once a set is logged, today's lift stays as it is.
        let first = try #require(deadlift.workingSets.first)
        first.reps = 5
        deadlift.completeSet(first)
        exercise.changeMax(to: 300, in: context)
        #expect(deadlift.liftMaxPounds == 400)
        #expect(deadlift.workingSets.map(\.weightTenthsPounds) == [3400, 3400, 3400])
    }

    @Test("Changing the max replans a lift that hasn't started and skips its question")
    func changeReplansPlanned() throws {
        let program = try makeProgram()
        let deadlift = try #require(program.programWeeks[0].workouts.first?.workoutExercises.first)
        #expect(deadlift.needsLiftMaxConfirmation)
        try #require(deadlift.exercise).changeMax(to: 400, in: context)
        #expect(!deadlift.needsLiftMaxConfirmation)
        #expect(deadlift.liftMaxPounds == 400)
        #expect(deadlift.workingSets.map(\.weightTenthsPlannedPounds) == [3400, 3400, 3400])
    }

    @Test("Edit on the lift history sheet sets the max on the wheel and replans today's weights")
    func editOnSheet() async throws {
        let deadlift = try startedSlot()
        deadlift.confirmLiftMax(pounds: 300)
        let exercise = try #require(deadlift.exercise)
        let screen = try await HostedView(RepMaxSheet(exercise: exercise).modelContainer(container))
        defer { screen.close() }

        #expect(await screen.waitUntil { screen.contains("Edit 1 Rep Max") }, "\(screen.labels)")
        #expect(await screen.tap("Edit 1 Rep Max"), "\(screen.labels)")
        #expect(await screen.waitUntil { screen.hasAdjustable }, "\(screen.labels)")
        #expect(screen.contains("Use 300 lb"), "\(screen.labels)")
        #expect(await screen.adjust(at: 0, increment: true), "\(screen.labels)")
        #expect(await screen.tap("Use 305 lb"), "\(screen.labels)")
        #expect(exercise.enteredMaxPoundsValue == 305)
        #expect(deadlift.liftMaxPounds == 305)
        #expect(await screen.waitUntil { screen.contains("305 lb 1 Rep Max") }, "\(screen.labels)")
    }

    @Test("With nothing logged, Set Your Max opens the wheel")
    func setFromEmpty() async throws {
        let exercise = try self.exercise("barbell-bench-press")
        let screen = try await HostedView(RepMaxSheet(exercise: exercise).modelContainer(container))
        defer { screen.close() }

        #expect(await screen.waitUntil { screen.contains("Set Your Max") }, "\(screen.labels)")
        #expect(await screen.tap("Set Your Max"), "\(screen.labels)")
        #expect(await screen.waitUntil { screen.hasAdjustable }, "\(screen.labels)")
        #expect(await screen.tap("Use 135 lb"), "\(screen.labels)")
        #expect(exercise.enteredMaxPoundsValue == 135)
    }

    // MARK: Helpers

    private func exercise(_ id: String) throws -> Exercise {
        try #require(try context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.catalogID == id })).first)
    }

    private func logRecord(_ id: String, pounds: Double) {
        var record = StrengthLiftRecord(e1rmKg: pounds * WeightUnit.kilogramsPerPound, calibrationWeeksLeft: 0)
        record.lastTrained = .now.addingTimeInterval(-3 * 86_400)
        var state = StrengthState()
        state[id] = record
        context.insert(StrengthLog(date: .now.addingTimeInterval(-86_400), state: state))
    }

    /// A strength program with a deadlift day, not started.
    private func makeProgram() throws -> Program {
        let template = TemplateProgram(templateName: "Pull", workoutsPerWeek: 1, templateMuscleFocus: [], templateType: .strength)
        template.addTemplateWorkout().addTemplateExercise(exercise: try exercise("barbell-deadlift"))
        context.insert(template)
        let program = Program(programLengthWeeks: 4, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        return program
    }

    /// The deadlift of a strength program's first workout, started and waiting for its max.
    private func startedSlot() throws -> WorkoutExercise {
        let program = try makeProgram()
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        workout.startAndCascade()
        return try #require(workout.workoutExercises.first)
    }
}
