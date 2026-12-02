//
//  RulesUpdateTests.swift
//  PowerJackTests
//
//  After an app update with new progression rules, a program's workouts that haven't started are planned
//  again with them. Started, finished and skipped workouts, logged sets and hand changes stay.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct RulesUpdateTests {
    private let container = PowerJackSeed.makeInMemoryContainer()

    @Test("A new program is written with the current rules and needs no update")
    func newProgramIsCurrent() throws {
        let program = try makeProgram(days: 1)
        #expect(program.rulesVersion == ProgressionRulesVersion.current)
        #expect(!program.needsRulesUpdate)
    }

    @Test("A program saved before rules versions reads as version 1")
    func missingVersionReadsAsOne() throws {
        let program = try makeProgram(days: 1)
        program.rulesVersionValue = nil
        #expect(program.rulesVersion == 1)
        #expect(program.needsRulesUpdate == (ProgressionRulesVersion.current > 1))
    }

    @Test("A program a newer app version updated is never rolled back")
    func newerVersionStays() throws {
        let program = try makeProgram(days: 1)
        program.rulesVersionValue = ProgressionRulesVersion.current + 1
        #expect(!program.needsRulesUpdate)
        Program.updateAllToCurrentRules(in: container.mainContext)
        #expect(program.rulesVersion == ProgressionRulesVersion.current + 1)
    }

    @Test("Days not started are planned again; finished and started days, and logged sets, stay")
    func updatesOnlyUnstartedDays() throws {
        let program = try makeProgram(days: 4)
        finishWeekOne(of: program)
        let week = program.programWeeks[1].workouts
        let fresh = week.map(\.planSummary)

        // Day 1 finished, day 2 underway with a set logged, days 3 and 4 not started.
        log(week[0], reps: [9, 8], weightTenthsPounds: 1050)
        program.finishWorkout(week[0])
        let finished = week[0].planSummary
        let finishedReps = week[0].workoutExercises.flatMap(\.workingSets).map(\.reps)
        week[1].startAndCascade()
        let loggedSet = try #require(week[1].workoutExercises.first?.workingSets.first)
        loggedSet.reps = 7
        loggedSet.weightTenthsPounds = 1234
        loggedSet.complete()
        let underway = week[1].planSummary

        // What older rules wrote on days 3 and 4.
        for workout in week[2...] { writeOldPlan(on: workout) }
        #expect(week[2].planSummary != fresh[2])
        program.rulesVersionValue = 0

        Program.updateAllToCurrentRules(in: container.mainContext)

        #expect(week[2].planSummary == fresh[2])
        #expect(week[3].planSummary == fresh[3])
        #expect(week[0].planSummary == finished)
        #expect(week[0].workoutExercises.flatMap(\.workingSets).map(\.reps) == finishedReps)
        #expect(week[1].planSummary == underway)
        #expect(loggedSet.reps == 7 && loggedSet.weightTenthsPounds == 1234 && loggedSet.status == .complete)
        #expect(program.rulesVersion == ProgressionRulesVersion.current)
        #expect(!container.mainContext.hasChanges)

        // Once is enough: a second launch changes nothing.
        writeOldPlan(on: week[3])
        let edited = week[3].planSummary
        Program.updateAllToCurrentRules(in: container.mainContext)
        #expect(week[3].planSummary == edited)
    }

    @Test("An exercise changed by hand keeps its sets; the rest of its day is planned again")
    func keepsHandChanges() throws {
        let program = try makeProgram(days: 1, exercisesPerDay: 2)
        finishWeekOne(of: program)
        let workout = try #require(program.programWeeks[1].workouts.first)
        let fresh = workout.planSummary
        writeOldPlan(on: workout)
        let changed = try #require(workout.workoutExercises.first)
        _ = changed.addSet()
        changed.noteHandChange()
        let handPlan = workout.planSummary[0]
        program.rulesVersionValue = 0

        program.updateToCurrentRules()

        #expect(workout.planSummary[0] == handPlan)
        #expect(workout.planSummary[1] == fresh[1])

        // Reset Progression still replans everything, hand changes included.
        program.resetProgression()
        #expect(workout.planSummary == fresh)
        // The reset plan is the planner's again, so a later update may change it.
        writeOldPlan(on: workout)
        program.rulesVersionValue = 0
        program.updateToCurrentRules()
        #expect(workout.planSummary == fresh)
    }

    @Test("A change to an exercise already started isn't a hand change to a plan")
    func handChangeOnlyBeforeStart() throws {
        let program = try makeProgram(days: 1)
        let exercise = try #require(program.nextWorkout?.workoutExercises.first)
        program.nextWorkout?.startAndCascade()
        exercise.noteHandChange()
        WorkoutExercise.$keepingHandChanges.withValue(true) {
            #expect(!exercise.keepsHandChanges)
        }
    }

    @Test("A stopped program isn't touched until it runs again")
    func leavesEndedPrograms() throws {
        let stopped = try makeProgram(days: 2)
        finishWeekOne(of: stopped)
        let workout = stopped.programWeeks[1].workouts[1]
        writeOldPlan(on: workout)
        let old = workout.planSummary
        stopped.stop()
        stopped.rulesVersionValue = 0

        Program.updateAllToCurrentRules(in: container.mainContext)

        #expect(workout.planSummary == old)
        #expect(stopped.rulesVersion == 0)
    }

    // MARK: Helpers

    /// A Build program, started, with `days` workouts of `exercisesPerDay` exercises each.
    private func makeProgram(days: Int, exercisesPerDay: Int = 1) throws -> Program {
        let context = container.mainContext
        let template = TemplateProgram(templateName: "Build", workoutsPerWeek: days, templateMuscleFocus: [.back])
        for day in 0..<days {
            let workout = template.addTemplateWorkout()
            for index in 0..<exercisesPerDay {
                let exercise = Exercise(
                    exerciseName: "Lift \(day)-\(index)",
                    exerciseEquipment: .barbell,
                    primaryMuscleFocus: .chest,
                    minReps: 6,
                    maxReps: 12,
                    fatigueLevel: .high
                )
                context.insert(exercise)
                workout.addTemplateExercise(exercise: exercise)
            }
        }
        context.insert(template)
        let program = Program(programLengthWeeks: 3, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        return program
    }

    private func finishWeekOne(of program: Program) {
        while let workout = program.nextWorkout, program.programWeek(containing: workout)?.order == 0 {
            log(workout, reps: [10, 8], weightTenthsPounds: 1000)
            program.finishWorkout(workout)
        }
    }

    /// Stands in for a plan older rules wrote: other sets, aim and reason on every exercise.
    private func writeOldPlan(on workout: Workout) {
        for exercise in workout.workoutExercises {
            exercise.replacePlannedWorkingSets([(reps: 3, weightTenthsPounds: 500)])
            exercise.setProgression(rirTarget: 4, code: "old", note: "Old rules")
        }
    }

    /// Logs each working set with its reps (the last repeating) at its planned weight, or
    /// `weightTenthsPounds` when none was planned, and completes the workout's exercises.
    private func log(_ workout: Workout, reps: [Int], weightTenthsPounds: Int) {
        if workout.status == .planned { workout.startAndCascade() }
        for exercise in workout.workoutExercises {
            exercise.skipWarmups()
            for (index, set) in exercise.workingSets.enumerated() {
                set.reps = reps[min(index, reps.count - 1)]
                set.weightTenthsPounds = set.weightTenthsPlannedPounds ?? weightTenthsPounds
                set.complete()
            }
            exercise.addFeedback(feedback: ExerciseFeedback(repsInReserve: .two, levelOfPain: .none))
            exercise.completeAndCascade()
        }
    }
}
