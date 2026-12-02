//
//  ProgramResumeTests.swift
//  PowerJackTests
//
//  Resume Program (Developer Tools): a stopped program runs again from where it stopped, with every
//  logged set kept, nothing logged twice, and its progression carrying on.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct ProgramResumeTests {
    /// Held by the suite instance so models stay valid for the whole test.
    private let container = PowerJackSeed.makeInMemoryContainer()
    private var context: ModelContext { container.mainContext }

    @Test("A program stopped partway picks up where it stopped, and its next week still builds")
    func resumePicksUpWhereItStopped() throws {
        let program = try makeStartedProgram()
        let week = program.programWeeks[0]
        let dayOne = week.workouts[0]
        let dayTwo = week.workouts[1]
        let dayThree = week.workouts[2]
        dayOne.startAndCascade()
        logAll(dayOne)
        program.finishWorkout(dayOne)
        dayTwo.startAndCascade()
        let bench = dayTwo.workoutExercises[0]
        let loggedSet = try #require(bench.workingSets.first)
        loggedSet.reps = 8
        loggedSet.weightTenthsPounds = 1350
        bench.completeSet(loggedSet)
        let plannedReps = dayThree.workoutExercises.flatMap(\.workoutSets).map(\.repsPlanned)

        program.stop()
        program.stopAndCascade()
        let stoppedAt = try #require(dayTwo.endedAt)
        #expect(program.canResume)

        program.resume()

        #expect(program.status == .active)
        #expect(week.status == .active)
        #expect(program.programWeeks[1].status == .planned)
        #expect(dayOne.status == .complete)
        // The workout left partway is in progress, paused since the stop, with its logged set kept.
        #expect(dayTwo.status == .active && !dayTwo.locked && dayTwo.endedAt == nil)
        #expect(dayTwo.isPaused)
        #expect(dayTwo.pausedAt == stoppedAt)
        #expect(program.nextWorkout === dayTwo)
        #expect(loggedSet.status == .complete && loggedSet.reps == 8 && loggedSet.weightTenthsPounds == 1350)
        #expect(bench.status == .active && bench.workingSets.dropFirst().allSatisfy { $0.status == .active })
        // The day not started yet is planned again, with its plan.
        #expect(dayThree.status == .planned && dayThree.locked && dayThree.endedAt == nil)
        #expect(dayThree.workoutExercises.allSatisfy { $0.status == .planned })
        #expect(dayThree.workoutExercises.flatMap(\.workoutSets).allSatisfy { $0.status == .planned })
        #expect(dayThree.workoutExercises.flatMap(\.workoutSets).map(\.repsPlanned) == plannedReps)

        logAll(dayTwo)
        program.finishWorkout(dayTwo)
        dayThree.startAndCascade()
        logAll(dayThree)
        program.finishWorkout(dayThree)

        // Each workout is in the training history once, and week 2 is built from week 1.
        #expect(try context.fetchCount(FetchDescriptor<WorkoutLog>()) == 3)
        #expect(week.status == .complete)
        #expect(program.programWeeks[1].status == .active)
        #expect(program.programWeeks[1].workouts.count == 3)
    }

    @Test("Resuming clears the saved history its stop wrote, and its next end saves every set")
    func resumeResavesHistory() throws {
        let program = try makeStartedProgram()
        let dayOne = program.programWeeks[0].workouts[0]
        dayOne.startAndCascade()
        logAll(dayOne)
        program.finishWorkout(dayOne)
        program.stop()
        program.stopAndCascade()
        let savedAtStop = try loggedArchivedRows()
        #expect(savedAtStop > 0)

        program.resume()
        #expect(try HistoryArchive.records(in: context).isEmpty)

        let dayTwo = program.programWeeks[0].workouts[1]
        dayTwo.startAndCascade()
        logAll(dayTwo)
        program.finishWorkout(dayTwo)
        program.stop()
        program.stopAndCascade()
        #expect(try loggedArchivedRows() == savedAtStop * 2)
    }

    @Test("Only a stopped program with days left can resume")
    func onlyStoppedProgramsResume() throws {
        let running = try makeStartedProgram()
        #expect(!running.canResume)
        running.stop()
        running.stopAndCascade()
        #expect(running.canResume)

        let finished = try makeStartedProgram(weeks: 1, workouts: 1)
        let workout = finished.programWeeks[0].workouts[0]
        workout.startAndCascade()
        logAll(workout)
        finished.finishWorkout(workout)
        #expect(finished.status == .complete)
        #expect(!finished.canResume)
        finished.resume()
        #expect(finished.status == .complete)
    }

    // MARK: Helpers

    private func makeStartedProgram(weeks: Int = 4, workouts: Int = 3) throws -> Program {
        let exercise = Exercise(
            exerciseName: "Bench",
            exerciseEquipment: .barbell,
            primaryMuscleFocus: .chest,
            minReps: 6,
            maxReps: 12
        )
        context.insert(exercise)
        let template = TemplateProgram(templateName: "Test", workoutsPerWeek: workouts, templateMuscleFocus: [.chest])
        template.templateWorkoutsValue = (0..<workouts).map { order in
            let workout = TemplateWorkout(order: order)
            workout.templateExercisesValue = (0..<2).map { TemplateExercise(exercise: exercise, order: $0) }
            return workout
        }
        context.insert(template)
        let program = Program(programLengthWeeks: weeks, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        return program
    }

    private func logAll(_ workout: Workout) {
        for exercise in workout.workoutExercises {
            for set in exercise.workingSets where set.status == .active {
                set.reps = 10
                set.weightTenthsPounds = 1350
                exercise.completeSet(set)
            }
            exercise.addFeedback(feedback: ExerciseFeedback(levelOfEffort: .challenge, levelOfPain: .none))
        }
    }

    private func loggedArchivedRows() throws -> Int {
        try HistoryArchive.records(in: context).count { $0.row.setLogged != nil }
    }
}
