//
//  AimLineTests.swift
//  PowerJackTests
//
//  The "Aim: 2 reps left on your last set" line shows for every lift in a program, even when no planner wrote it.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct AimLineTests {
    private let container = PowerJackSeed.makeInMemoryContainer()
    private var context: ModelContext { container.mainContext }

    init() throws {
        try ExerciseCatalog.seed(in: container.mainContext)
    }

    @Test("A planned aim is shown as the planner wrote it")
    func plannedAim() throws {
        let bench = try firstExercise(of: .powerJack)
        let target = try #require(bench.rirTarget)

        #expect(bench.aimText == "Aim: \(target) reps left on your last set")
    }

    @Test("Change Exercise keeps an aim: 2 reps left")
    func changedExercise() throws {
        let bench = try firstExercise(of: .powerJack)

        bench.changeExercise(newExercise: try exercise("dumbbell-bench-press"))

        #expect(bench.rirTarget == nil)
        #expect(bench.aimText == "Aim: 2 reps left on your last set")
    }

    @Test("An exercise added to a workout has an aim")
    func addedExercise() throws {
        let workout = try #require(try firstExercise(of: .strength).workoutValue)

        let added = try #require(workout.addWorkoutExercise(exercise: try exercise("dumbbell-bench-press")))

        #expect(added.aimText == "Aim: 2 reps left on your last set")
    }

    @Test("Build and travel days aim at 2 reps left on every set")
    func buildDay() throws {
        #expect(try firstExercise(of: .hypertrophy).aimText == "Aim: 2 reps left on every set")
    }

    @Test("A lighter week without a planned aim asks for at least 3 reps left")
    func lighterWeek() throws {
        let bench = try firstExercise(of: .hypertrophy)
        try #require(bench.programWeek).setBlock(kind: .deload, blockWeek: 1)

        #expect(bench.aimText == "Aim: at least 3 reps left on every set")
    }

    @Test("Outside a program, and for cardio, there's no aim")
    func noAim() throws {
        let loose = WorkoutExercise(exercise: try exercise("barbell-bench-press"), order: 0)
        context.insert(loose)
        #expect(loose.aimText == nil)

        let workout = try #require(try firstExercise(of: .hypertrophy).workoutValue)
        let cardio = try #require(workout.addWorkoutExercise(exercise: ExerciseCatalog.cardio(in: context)))
        #expect(cardio.aimText == nil)
    }

    // MARK: Helpers

    private func exercise(_ catalogID: String) throws -> Exercise {
        try #require(try context.fetch(FetchDescriptor<Exercise>()).first { $0.catalogID == catalogID })
    }

    /// The first exercise of week 1, day 1 in a started one-day program of `type`, still planned.
    private func firstExercise(of type: TemplateType) throws -> WorkoutExercise {
        let template = TemplateProgram(templateName: "Test", workoutsPerWeek: 1, templateMuscleFocus: [.chest], templateType: type)
        template.addTemplateWorkout().addTemplateExercise(exercise: try exercise("barbell-bench-press"))
        context.insert(template)
        let program = Program(programLengthWeeks: 4, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        try context.save()
        return try #require(program.nextWorkout?.workoutExercises.first)
    }
}
