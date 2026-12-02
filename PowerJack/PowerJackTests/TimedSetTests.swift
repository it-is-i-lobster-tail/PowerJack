//
//  TimedSetTests.swift
//  PowerJackTests
//
//  Timed sets store reps, and one rep is 5 seconds: the formatter, typing a time on the number pad,
//  the engine's steps read as time, and the flag carried through sync, sharing and the export.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct TimedSetTests {
    // MARK: Formatter

    @Test("Reps show as minutes and seconds, 5 seconds a rep")
    func formatter() {
        #expect(HoldTime.text(reps: 1) == "0:05")
        #expect(HoldTime.text(reps: 9) == "0:45")
        #expect(HoldTime.text(reps: 12) == "1:00")
        #expect(HoldTime.text(reps: 18) == "1:30")
        #expect(HoldTime.text(reps: WorkoutSet.maxReps) == "4:10")
        #expect(HoldTime.text(range: Exercise.minRepsAllowed...Exercise.maxRepsAllowed) == "0:25–2:30")
        #expect(HoldTime.repsText(9, timed: false) == "9")
        #expect(HoldTime.countText(1, timed: false) == "1 rep")
        #expect(HoldTime.countText(2, timed: true) == "0:10")
    }

    @Test("A time is typed like a microwave and rounds to the nearest 5 seconds")
    func typedTime() {
        #expect(HoldTime.seconds(typed: "130") == 90)
        #expect(HoldTime.seconds(typed: "45") == 45)
        #expect(HoldTime.seconds(typed: "90") == 90)
        #expect(HoldTime.seconds(typed: "") == nil)
        #expect(HoldTime.reps(typed: "130") == 18)
        #expect(HoldTime.reps(typed: "47") == 9)
        #expect(HoldTime.reps(typed: "48") == 10)
        #expect(HoldTime.reps(typed: "2") == 0)
        #expect(HoldTime.reps(typed: "410") == WorkoutSet.maxReps)
        #expect(HoldTime.typedDigits(reps: 18) == "130")
        #expect(HoldTime.typedDigits(reps: 9) == "45")
    }

    @Test("The time box keeps digits up to 4:10 and reads its shown time back")
    func timeBox() {
        #expect(WorkoutSetView.timeInput("130", previous: "13") == "130")
        #expect(WorkoutSetView.timeInput("0:45", previous: "") == "0:45")
        #expect(WorkoutSetView.timeInput("415", previous: "41") == "41")
        #expect(WorkoutSetView.timeInput("1300", previous: "130") == "130")
        #expect(WorkoutSetView.timeInput("1a", previous: "1") == "1")
        #expect(WorkoutSetView.timeInput("", previous: "1") == "")
        #expect(WorkoutSetView.enteredReps("0:45", timed: true) == 9)
        #expect(WorkoutSetView.enteredReps("130", timed: true) == 18)
        #expect(WorkoutSetView.enteredReps("9", timed: false) == 9)
    }

    @Test("A hold stopped early logs what was held, rounded down")
    func heldTime() {
        #expect(HoldTime.reps(held: 49.9) == 9)
        #expect(HoldTime.reps(held: 45) == 9)
        #expect(HoldTime.reps(held: 4.9) == 0)
    }

    // MARK: Model

    @Test("The timed flag syncs to the watch and shares, and old states read as reps")
    func flagTravels() throws {
        let container = PowerJackSeed.makeInMemoryContainer()
        let context = container.mainContext
        let plank = Exercise(exerciseName: "Front Plank", exerciseEquipment: .bodyweight, primaryMuscleFocus: .abs, userCreated: true)
        plank.isTimed = true
        plank.assignSyncID()
        context.insert(plank)

        let state = try #require(plank.syncState)
        #expect(state.timed == true)
        let copy = Exercise(snapshot: state)
        #expect(copy.isTimed)

        var older = state
        older.timed = nil
        copy.apply(older)
        #expect(!copy.isTimed)

        #expect(SharedExercise(plank).timed == true)
        #expect(try SharedImport.draft(for: SharedExercise(plank)).isTimed)
        #expect(ExerciseDraft(exercise: plank).makeExercise()?.isTimed == true)
    }

    @Test("A timed exercise starts with no warmups and can't add one")
    func noWarmups() throws {
        let container = PowerJackSeed.makeInMemoryContainer()
        let context = container.mainContext
        let plank = Exercise(exerciseName: "Front Plank", exerciseEquipment: .bodyweight, primaryMuscleFocus: .abs, userCreated: true)
        plank.isTimed = true
        context.insert(plank)
        let workout = Workout(order: 0)
        context.insert(workout)
        let row = try #require(workout.addWorkoutExercise(exercise: plank))
        row.addInitialSets()
        #expect(row.warmupSets.isEmpty)
        #expect(!row.workingSets.isEmpty)
        #expect(!row.canAddSet(type: .warmup))
        #expect(!row.showsWarmups)
    }

    @Test("The export gives a timed set's time in seconds")
    func exportSeconds() throws {
        let scenario = PowerJackSeed.weekOneProgress()
        let program = scenario.program
        let row = try #require(program.programWeeks.first?.workouts.first?.workoutExercises.first)
        let exercise = try #require(row.shownExercise)
        let key = exercise.syncKey ?? exercise.exerciseName
        let lines = HistoryExport.csv(for: [program], unit: .pounds, timedKeys: [key])
            .split(separator: "\r\n").map { $0.components(separatedBy: ",") }
        let header = try #require(lines.first)
        let seconds = try #require(header.firstIndex(of: "Seconds"))
        let reps = try #require(header.firstIndex(of: "Reps"))
        let exerciseColumn = try #require(header.firstIndex(of: "Exercise"))
        let logged = lines.dropFirst().filter { $0[exerciseColumn] == exercise.exerciseName && !$0[reps].isEmpty }
        #expect(!logged.isEmpty)
        for line in logged {
            #expect(Int(line[seconds]) == Int(line[reps]).map { $0 * HoldTime.secondsPerRep })
        }
        let untimed = HistoryExport.csv(for: [program], unit: .pounds).split(separator: "\r\n").dropFirst()
        #expect(untimed.allSatisfy { $0.hasSuffix(",,") })
    }
}

// MARK: Engine

extension PowerJackEngineTests {
    var plank: PowerJackExercise { exercise("plank", nil, multiJoint: false, repsOnly: true, fatigue: .low, primary: .abs) }

    @Test("A hold steps +5 seconds after a good week and +10 after an easy one")
    func holdSteps() throws {
        // 1:00 a set, inside a low-fatigue accessory's 1:00–1:40, aiming for 2 reps (0:10) left.
        let good = weekLog([[entry(plank, sets: [(12, 0), (12, 0)], target: 2, tap: 2)]], column: 1)
        let afterGood = try #require(PowerJackEngine.nextWeek(after: [good], context: context()))
        #expect(afterGood.workouts[0][0].sets.map { HoldTime.text(reps: $0.reps ?? 0) } == ["1:05", "1:05"])

        let easy = weekLog([[entry(plank, sets: [(12, 0), (12, 0)], target: 2, tap: 5)]], column: 1)
        let afterEasy = try #require(PowerJackEngine.nextWeek(after: [easy], context: context()))
        #expect(afterEasy.workouts[0][0].sets.map { HoldTime.text(reps: $0.reps ?? 0) } == ["1:10", "1:10"])
    }
}
