//
//  StartingWeightsTests.swift
//  PowerJackTests
//
//  Hypertrophy lifts new to a program get weights suggested from their max: the weight for the bottom of the
//  rep range, then 85%, with warmups at 50% and 75%. With no history they only get the "pick weights" line.
//  Weights are in pounds on 5 lb barbell steps.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct StartingWeightsTests {
    private let container = PowerJackSeed.makeInMemoryContainer()
    private var context: ModelContext { container.mainContext }

    init() throws {
        UserDefaults.standard.set(WeightUnit.pounds.rawValue, forKey: AppSettings.Key.weightUnit)
        try ExerciseCatalog.seed(in: container.mainContext)
    }

    @Test("A 234 lb max at 8 reps is 185 lb; 85% of that is about 157 lb")
    func formula() {
        let max = LiftRules.oneRepMax(pounds: 185, reps: 8) ?? 0
        #expect(abs(StartingWeights.workingPounds(maxPounds: max, reps: 8) - 157.25) < 0.01)
    }

    @Test("Weights land on the exercise's steps, with warmups lighter and in order")
    func plannedOnSteps() throws {
        let row = try exercise("barbell-row")
        let plan = StartingWeights.plan(maxPounds: 250, exercise: row)
        let expected = (StartingWeights.workingPounds(maxPounds: 250, reps: row.repRange.lowerBound) / 5).rounded() * 5
        #expect(plan.working == Int(expected * 10))
        let warmups = plan.warmups.compactMap { $0 }
        #expect(warmups.count == 2)
        #expect(warmups == warmups.sorted() && warmups.allSatisfy { $0 < plan.working && $0 % 50 == 0 })
    }

    @Test("A 10 lb barbell load step: working and warmups land on 45 lb plus whole 10 lb steps")
    func plannedOnTenPoundSteps() throws {
        let row = try exercise("barbell-row")
        try StrengthLoadSteps.$pinned.withValue([.barbell: 10]) {
            let plan = StartingWeights.plan(maxPounds: 250, exercise: row)
            let raw = StartingWeights.workingPounds(maxPounds: 250, reps: row.repRange.lowerBound)
            #expect(plan.working == Int((45 + ((raw - 45) / 10).rounded() * 10) * 10))
            let weights = plan.warmups.compactMap { $0 } + [plan.working]
            #expect(weights.count == 3)
            #expect(weights.allSatisfy { ($0 - 450) % 100 == 0 })

            // The same rule on the program's own week 1.
            try importSet("barbell-row", pounds: 185, reps: 8)
            let slot = try slot("barbell-row", in: try makeProgram(.hypertrophy))
            let planned = (slot.warmupSets + slot.workingSets).compactMap(\.weightTenthsPlannedPounds)
            #expect(!planned.isEmpty && planned.allSatisfy { ($0 - 450) % 100 == 0 })
        }
    }

    @Test("Only the dumbbells listed in My Gym: the working weight is the nearest, warmups the one at or under")
    func plannedOnOwnedWeights() throws {
        let curl = try exercise("dumbbell-curl")
        let owned = [15.0, 25, 35, 50]
        OwnedLoads.$pinned.withValue([.dumbbell: owned]) {
            let raw = StartingWeights.workingPounds(maxPounds: 70, reps: curl.repRange.lowerBound)
            let plan = StartingWeights.plan(maxPounds: 70, exercise: curl)
            let nearest = owned.min { abs($0 - raw) < abs($1 - raw) } ?? 0
            #expect(plan.working == Int(nearest * 10))
            let warmups = plan.warmups.compactMap { $0 }
            #expect(!warmups.isEmpty)
            #expect(warmups.allSatisfy { owned.contains(Double($0) / 10) && $0 < plan.working })
        }
    }

    @Test("Lifting in kilograms: suggestions land on the 2.5 kg barbell step")
    func plannedOnKilogramSteps() throws {
        let row = try exercise("barbell-row")
        WeightUnit.$pinned.withValue(.kilograms) {
            let plan = StartingWeights.plan(maxPounds: 250, exercise: row)
            let weights = plan.warmups.compactMap { $0 } + [plan.working]
            #expect(weights.count == 3)
            for tenths in weights {
                let kilograms = WeightUnit.kilograms(fromTenthsPounds: tenths)
                #expect(abs((kilograms / 2.5).rounded() * 2.5 - kilograms) < 0.05)
            }
        }
    }

    @Test("Week 1 of a strength program: hypertrophy lifts with history get weights, the rest only the line")
    func strengthProgramWeekOne() throws {
        try importSet("barbell-row", pounds: 185, reps: 8)
        let program = try makeProgram(.strength)
        let row = try slot("barbell-row", in: program)
        let plan = try #require(StartingWeights.plan(for: try exercise("barbell-row"), excluding: row))
        #expect(row.workingSets.allSatisfy { $0.weightTenthsPlannedPounds == plan.working })
        #expect(row.warmupSets.map(\.weightTenthsPlannedPounds) == plan.warmups)
        #expect(row.progressionNote == StartingWeights.estimatedNote)

        let curl = try slot("dumbbell-curl", in: program)
        #expect(curl.workingSets.allSatisfy { $0.weightTenthsPlannedPounds == nil })
        #expect(curl.progressionNote == StartingWeights.feelNote)

        // The strength lift keeps its own plan and line.
        let deadlift = try slot("barbell-deadlift", in: program)
        #expect(deadlift.liftKind == .strength)
        #expect(deadlift.progressionNote != StartingWeights.feelNote)
    }

    @Test("Week 1 of a Build program gets the same suggestions")
    func buildProgramWeekOne() throws {
        try importSet("barbell-row", pounds: 185, reps: 8)
        let program = try makeProgram(.hypertrophy)
        let row = try slot("barbell-row", in: program)
        #expect(row.workingSets.allSatisfy { $0.weightTenthsPlannedPounds != nil })
        #expect(row.progressionNote == StartingWeights.estimatedNote)
        #expect(try slot("dumbbell-curl", in: program).progressionNote == StartingWeights.feelNote)
    }

    @Test("Bodyweight lifts get no weights and no line")
    func bodyweight() throws {
        let program = try makeProgram(.hypertrophy, ids: ["pull-up"])
        let pullUp = try slot("pull-up", in: program)
        #expect(pullUp.progressionNote == nil)
        #expect(pullUp.workingSets.allSatisfy { $0.weightTenthsPlannedPounds == nil })
    }

    @Test("Changing an exercise mid-program suggests the new one's weights")
    func changeExercise() throws {
        try importSet("barbell-row", pounds: 185, reps: 8)
        let program = try makeProgram(.hypertrophy)
        let curl = try slot("dumbbell-curl", in: program)
        curl.changeExercise(newExercise: try exercise("barbell-row"))
        #expect(curl.workingSets.count == WorkoutExercise.initialSets)
        #expect(curl.workingSets.allSatisfy { $0.weightTenthsPlannedPounds != nil })
        #expect(curl.progressionNote == StartingWeights.estimatedNote)
    }

    @Test("An exercise added to a workout in progress gets weights ready to log")
    func addedDuringWorkout() throws {
        try importSet("barbell-row", pounds: 185, reps: 8)
        let program = try makeProgram(.hypertrophy, ids: ["dumbbell-curl"])
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        workout.startAndCascade()
        let curl = try #require(workout.workoutExercises.first)
        let added = workout.applyLayout([(curl, try exercise("dumbbell-curl"), nil), (nil, try exercise("barbell-row"), nil)])
        let row = try #require(added.last)
        #expect(row.workingSets.allSatisfy { $0.status == .active && $0.weightTenthsPounds != nil })
        #expect(row.progressionNote == StartingWeights.estimatedNote)
    }

    @Test("A one-time substitute never logged in the app, but imported, takes the suggested weights")
    func substitute() throws {
        try importSet("barbell-row", pounds: 185, reps: 8)
        let program = try makeProgram(.hypertrophy, ids: ["dumbbell-curl"])
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        workout.startAndCascade()
        let curl = try #require(workout.workoutExercises.first)
        let barbellRow = try exercise("barbell-row")
        curl.substitute(with: barbellRow)
        let plan = try #require(StartingWeights.plan(for: barbellRow, excluding: curl))
        #expect(curl.workingSets.allSatisfy { $0.weightTenthsPounds == plan.working })
    }

    // MARK: Helpers

    private func makeProgram(_ type: TemplateType, ids: [String] = ["barbell-deadlift", "barbell-row", "dumbbell-curl"]) throws -> Program {
        let template = TemplateProgram(templateName: "Pull", workoutsPerWeek: 1, templateMuscleFocus: [], templateType: type)
        let day = template.addTemplateWorkout()
        for id in ids {
            day.addTemplateExercise(exercise: try exercise(id))
        }
        context.insert(template)
        let program = Program(programLengthWeeks: 4, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        return program
    }

    private func importSet(_ id: String, pounds: Int, reps: Int) throws {
        let imported = ImportedSet()
        imported.exerciseKey = try #require(try exercise(id).syncKey)
        let date = Date.now.addingTimeInterval(-14 * 86_400)
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        imported.trainingDay = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        imported.reps = reps
        imported.weightTenthsPounds = pounds * 10
        context.insert(imported)
    }

    private func exercise(_ id: String) throws -> Exercise {
        try #require(try context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.catalogID == id })).first)
    }

    private func slot(_ id: String, in program: Program) throws -> WorkoutExercise {
        let workout = try #require(program.programWeeks[0].workouts.first)
        return try #require(workout.workoutExercises.first { $0.exercise?.catalogID == id })
    }
}
