//
//  ExerciseNoteTests.swift
//  PowerJackTests
//
//  A note belongs to one exercise on one day of a program: it shows on that day every week, hides while
//  the day has another exercise or a one-time substitute, never shows on a travel plan, and a new program
//  starts without it.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct ExerciseNoteTests {
    private let container = PowerJackSeed.makeInMemoryContainer()
    private var context: ModelContext { container.mainContext }

    init() throws {
        UserDefaults.standard.set(WeightUnit.pounds.rawValue, forKey: AppSettings.Key.weightUnit)
        try ExerciseCatalog.seed(in: container.mainContext)
    }

    @Test("A note on Day 2's squat shows only on Day 2, not on the other days' squats")
    func onlyItsDay() throws {
        let program = try makeProgram()
        try squat(onDay: 1, week: 0, in: program).setNote("Belt on")

        #expect(try squat(onDay: 0, week: 0, in: program).note == nil)
        #expect(try squat(onDay: 1, week: 0, in: program).note == "Belt on")
        #expect(try squat(onDay: 2, week: 0, in: program).note == nil)
        // Only the squat has it, not the bench on the same day.
        #expect(try #require(day(1, week: 0, in: program).workoutExercises.last).note == nil)
    }

    @Test("The note shows on the same day the next week")
    func everyWeek() throws {
        let program = try makeProgram()
        try squat(onDay: 1, week: 0, in: program).setNote("Belt on")
        for _ in 0..<3 { try finishNext(in: program) }

        #expect(try squat(onDay: 1, week: 1, in: program).note == "Belt on")
        #expect(try squat(onDay: 0, week: 1, in: program).note == nil)
    }

    @Test("A new program starts with no notes")
    func newProgram() throws {
        let program = try makeProgram()
        try squat(onDay: 1, week: 0, in: program).setNote("Belt on")
        program.stop()

        let next = Program(programLengthWeeks: 4, templateProgram: try #require(program.templateProgram))
        try context.insertAndSave(next)
        next.start()

        #expect(try squat(onDay: 1, week: 0, in: next).note == nil)
    }

    @Test("Changing the exercise hides the note, and changing back shows it again")
    func changeAndChangeBack() throws {
        let program = try makeProgram()
        let row = try squat(onDay: 1, week: 0, in: program)
        row.setNote("Belt on")

        row.changeExercise(newExercise: try exercise("barbell-front-squat"))
        #expect(row.note == nil)
        #expect(row.canEditNote)

        row.changeExercise(newExercise: try exercise("barbell-back-squat"))
        #expect(row.note == "Belt on")
    }

    @Test("A one-time substitute hides the note for that workout, and it's back the next week")
    func substitute() throws {
        let program = try makeProgram()
        try squat(onDay: 1, week: 0, in: program).setNote("Belt on")
        try finishNext(in: program)

        let workout = try day(1, week: 0, in: program)
        workout.startAndCascade()
        let row = try squat(onDay: 1, week: 0, in: program)
        row.substitute(with: try exercise("leg-press"))
        try #require(row.substitute != nil)
        #expect(row.note == nil)
        #expect(!row.canEditNote)
        try logAndFinish(workout, in: program)
        try finishNext(in: program)

        #expect(try squat(onDay: 1, week: 1, in: program).note == "Belt on")
    }

    @Test("A travel plan shows no notes, and they're all back once the trip ends")
    func travel() throws {
        let program = try makeProgram()
        try squat(onDay: 1, week: 0, in: program).setNote("Belt on")
        let end = Calendar.current.date(byAdding: .day, value: 9, to: .now) ?? .now
        let builder = TravelPlanBuilder(program: program, equipment: .fullGym, minutes: 45, daysPerWeek: 3,
                                        exercises: try context.fetch(FetchDescriptor<Exercise>()))
        let plan = try #require(builder.build())
        let trip = try #require(program.startTrainingTrip(until: end, skipRestOfWeek: false, plan: plan,
                                                          equipment: .fullGym, minutes: 45))

        let travel = try #require(trip.travelProgram)
        let travelRows = travel.programWeeks.flatMap(\.workouts).flatMap(\.workoutExercises)
        #expect(!travelRows.isEmpty)
        #expect(travelRows.allSatisfy { $0.note == nil && !$0.canEditNote })

        program.endTripNow(trip)
        #expect(try squat(onDay: 1, week: 0, in: program).note == "Belt on")
    }

    @Test("Saving an empty note deletes it, and deleting the program deletes its notes")
    func deleting() throws {
        let program = try makeProgram()
        let row = try squat(onDay: 1, week: 0, in: program)
        row.setNote("  Belt on \n")
        #expect(row.note == "Belt on")
        row.setNote("Belt on, pause")
        #expect(try context.fetchCount(FetchDescriptor<ExerciseNote>()) == 1)

        row.setNote("   ")
        try context.save()
        #expect(row.note == nil)
        #expect(try context.fetchCount(FetchDescriptor<ExerciseNote>()) == 0)

        row.setNote("Belt on")
        try context.save()
        context.delete(program)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<ExerciseNote>()) == 0)
    }

    @Test("A note keeps to its length limit")
    func lengthLimit() throws {
        let row = try squat(onDay: 0, week: 0, in: try makeProgram())
        row.setNote(String(repeating: "a", count: ExerciseNote.maxLength + 50))
        #expect(row.note?.count == ExerciseNote.maxLength)
    }

    // MARK: - Helpers

    private func exercise(_ id: String) throws -> Exercise {
        try #require(try context.fetch(FetchDescriptor<Exercise>()).first { $0.catalogID == id })
    }

    /// Three days, each a back squat then a bench press.
    private func makeProgram() throws -> Program {
        let template = TemplateProgram(templateName: "Squat Days", workoutsPerWeek: 3, templateMuscleFocus: [.quads])
        for _ in 0..<3 {
            let day = template.addTemplateWorkout()
            day.addTemplateExercise(exercise: try exercise("barbell-back-squat"))
            day.addTemplateExercise(exercise: try exercise("barbell-bench-press"))
        }
        context.insert(template)
        let program = Program(programLengthWeeks: 4, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        return program
    }

    private func day(_ day: Int, week: Int, in program: Program) throws -> Workout {
        let weeks = program.programWeeks
        try #require(weeks.indices.contains(week))
        let workouts = weeks[week].workouts
        try #require(workouts.indices.contains(day))
        return workouts[day]
    }

    private func squat(onDay day: Int, week: Int, in program: Program) throws -> WorkoutExercise {
        try #require(try self.day(day, week: week, in: program).workoutExercises.first)
    }

    private func finishNext(in program: Program) throws {
        let workout = try #require(program.nextWorkout)
        workout.startAndCascade()
        try logAndFinish(workout, in: program)
    }

    private func logAndFinish(_ workout: Workout, in program: Program) throws {
        for exercise in workout.workoutExercises {
            for set in exercise.workoutSets {
                set.reps = 10
                set.weightTenthsPounds = 1000
                set.complete()
            }
            exercise.addFeedback(feedback: ExerciseFeedback(levelOfEffort: .challenge, levelOfPain: .none))
            exercise.completeAndCascade()
        }
        program.finishWorkout(workout)
    }
}
