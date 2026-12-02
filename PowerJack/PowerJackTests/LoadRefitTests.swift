//
//  LoadRefitTests.swift
//  PowerJackTests
//
//  Planned weights land on the loads picked in My Gym: strength lifts' warmups and working sets on the
//  load step or the owned weights, and weights already planned move when those loads change.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct LoadRefitTests {
    private let container = PowerJackSeed.makeInMemoryContainer()
    private var context: ModelContext { container.mainContext }
    private let firstWeek = LiftDay(block: 1, week: 1, deload: false)

    init() throws {
        UserDefaults.standard.set(WeightUnit.pounds.rawValue, forKey: AppSettings.Key.weightUnit)
        try ExerciseCatalog.seed(in: container.mainContext)
    }

    // MARK: Planning

    @Test("On a 10 lb barbell step every strength weight, warmups included, is the bar plus 10s")
    func tenPoundStep() throws {
        let deadlift = try exercise("barbell-deadlift")
        let plan = StrengthLoadSteps.$pinned.withValue([.barbell: 10]) {
            LiftPlanner.strengthPlan(maxPounds: 280, at: firstWeek, exercise: deadlift)
        }
        // 85% of 280 is 238: 235 on a 10 lb step (it'd be 240 on 5s).
        #expect(pounds(plan.working) == [235, 235, 235])
        #expect(pounds(plan.warmups) == [115, 165, 195])
        for weight in pounds(plan.warmups + plan.working) {
            #expect((weight - 45).truncatingRemainder(dividingBy: 10) == 0)
        }
    }

    @Test("On a 10 lb step the 3s at 90% and the deload at 70% land on the step too")
    func tenPoundStepHeavyAndDeload() throws {
        let deadlift = try exercise("barbell-deadlift")
        let (heavy, deload) = StrengthLoadSteps.$pinned.withValue([.barbell: 10]) {
            (LiftPlanner.strengthPlan(maxPounds: 280, at: LiftDay(block: 2, week: 2, deload: false), exercise: deadlift),
             LiftPlanner.strengthPlan(maxPounds: 280, at: LiftDay(block: 1, week: 4, deload: true), exercise: deadlift))
        }
        for weight in pounds(heavy.warmups + heavy.working + deload.warmups + deload.working) {
            #expect((weight - 45).truncatingRemainder(dividingBy: 10) == 0)
        }
    }

    @Test("With Only These Weights, strength sets use owned weights, and warmups never go over")
    func ownedWeights() throws {
        let deadlift = try exercise("barbell-deadlift")
        let plan = OwnedLoads.$pinned.withValue([.barbell: [135, 185, 225, 275]]) {
            LiftPlanner.strengthPlan(maxPounds: 280, at: firstWeek, exercise: deadlift)
        }
        // 238 is nearest 225. Warmups round down: 112.5 → 135 (the lightest), 157.5 → 135 again (left out), 191 → 185.
        #expect(pounds(plan.working) == [225, 225, 225])
        #expect(pounds(plan.warmups) == [135, 185])
    }

    @Test("Kilogram lifters get strength weights on their kilogram step")
    func kilogramStep() throws {
        let deadlift = try exercise("barbell-deadlift")
        let plan = WeightUnit.$pinned.withValue(.kilograms) {
            StrengthLoadSteps.$pinned.withValue([.barbell: 5]) {
                LiftPlanner.strengthPlan(maxPounds: 300, at: firstWeek, exercise: deadlift)
            }
        }
        for set in plan.warmups + plan.working {
            let kilograms = Double(try #require(set.weightTenthsPounds)) / 10 * WeightUnit.kilogramsPerPound
            let steps = (kilograms - 20) / 5
            #expect(abs(steps - steps.rounded()) < 0.01)
        }
    }

    // MARK: Refit

    @Test("Changing the load step moves a planned strength lift's weights onto the new step")
    func refitStrength() throws {
        logRecord("barbell-deadlift", pounds: 280)
        let program = try makeProgram()
        let deadlift = try slot("barbell-deadlift", in: program)
        #expect(pounds(deadlift.workingSets) == [240, 240, 240])

        StrengthLoadSteps.$pinned.withValue([.barbell: 10]) {
            Program.refitPlannedLoads(in: context)
        }
        #expect(pounds(deadlift.workingSets) == [235, 235, 235])
        #expect(pounds(deadlift.warmupSets) == [115, 165, 195])
        #expect(deadlift.warmupSets.map(\.repsPlanned) == [5, 3, 2])
        #expect(deadlift.liftMaxPounds == 280)
    }

    @Test("Changing the load step also moves suggested starting weights of hypertrophy lifts")
    func refitStartingWeights() throws {
        logRecord("barbell-row", pounds: 250)
        let program = try makeProgram()
        let row = try slot("barbell-row", in: program)
        #expect(row.progressionNote == StartingWeights.estimatedNote)

        let expected = try StrengthLoadSteps.$pinned.withValue([.barbell: 10]) {
            Program.refitPlannedLoads(in: context)
            return try #require(StartingWeights.plan(for: try exercise("barbell-row"), excluding: row))
        }
        #expect(row.workingSets.allSatisfy { $0.weightTenthsPlannedPounds == expected.working })
        for weight in pounds(row.warmupSets + row.workingSets) {
            #expect((weight - 45).truncatingRemainder(dividingBy: 10) == 0)
        }
    }

    @Test("A lift changed by hand keeps its weights")
    func refitLeavesHandChanges() throws {
        logRecord("barbell-deadlift", pounds: 280)
        let program = try makeProgram()
        let deadlift = try slot("barbell-deadlift", in: program)
        deadlift.noteHandChange()
        StrengthLoadSteps.$pinned.withValue([.barbell: 10]) {
            Program.refitPlannedLoads(in: context)
        }
        #expect(program.status == .active)
        #expect(pounds(deadlift.workingSets) == [240, 240, 240])
    }

    @Test("A workout already started keeps its weights")
    func refitLeavesStartedWorkouts() throws {
        logRecord("barbell-deadlift", pounds: 280)
        let program = try makeProgram()
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        workout.startAndCascade()
        let deadlift = try slot("barbell-deadlift", in: program)
        let before = deadlift.workingSets.map(\.weightTenthsPounds)
        StrengthLoadSteps.$pinned.withValue([.barbell: 10]) {
            Program.refitPlannedLoads(in: context)
        }
        #expect(deadlift.workingSets.map(\.weightTenthsPounds) == before)
        #expect(pounds(deadlift.workingSets) == [240, 240, 240])
    }

    // MARK: Helpers

    private func pounds(_ sets: [LiftPlanner.PlannedSet]) -> [Double] {
        sets.compactMap(\.weightTenthsPounds).map { Double($0) / 10 }
    }

    private func pounds(_ sets: [WorkoutSet]) -> [Double] {
        sets.compactMap(\.weightTenthsPlannedPounds).map { Double($0) / 10 }
    }

    private func makeProgram() throws -> Program {
        let template = TemplateProgram(templateName: "Pull", workoutsPerWeek: 1, templateMuscleFocus: [], templateType: .strength)
        let day = template.addTemplateWorkout()
        for id in ["barbell-deadlift", "barbell-row", "dumbbell-curl"] {
            day.addTemplateExercise(exercise: try exercise(id))
        }
        context.insert(template)
        let program = Program(programLengthWeeks: 4, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        return program
    }

    private func logRecord(_ id: String, pounds: Double) {
        var record = StrengthLiftRecord(e1rmKg: pounds * WeightUnit.kilogramsPerPound, calibrationWeeksLeft: 0)
        record.lastTrained = .now.addingTimeInterval(-3 * 86_400)
        var state = StrengthState()
        state[id] = record
        context.insert(StrengthLog(date: .now.addingTimeInterval(-86_400), state: state))
    }

    private func exercise(_ id: String) throws -> Exercise {
        try #require(try context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.catalogID == id })).first)
    }

    private func slot(_ id: String, in program: Program) throws -> WorkoutExercise {
        let workout = try #require(program.programWeeks[0].workouts.first)
        return try #require(workout.workoutExercises.first { $0.exercise?.catalogID == id })
    }
}
