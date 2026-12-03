//
//  WorkoutEstimateTests.swift
//  PowerJackTests
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct WorkoutEstimateTests {
    /// Held by the suite instance so models stay valid for the whole test.
    private let container = PowerJackSeed.makeInMemoryContainer()
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    init() {
        // Default rests: Short 0:45, Standard 1:30, Long 2:30.
        for length in RestLength.allCases {
            UserDefaults.standard.removeObject(forKey: length.secondsKey)
        }
    }

    @Test("A Full Body day of 2 warmups and 3 working sets per exercise comes to about 1 hr")
    func fullBodyDay() throws {
        let levels: [FatigueLevel] = [.high, .moderate, .moderate, .low, .low, .low, .low]
        let workout = try makeWorkout(levels.map { ($0, 2, 3) })

        // Squat 14 min, two Standard-rest lifts 10 min each, four Short-rest lifts 7 min each.
        #expect(workout.estimatedTimeLeft(pace: .defaults) == 3_720)
        #expect(Workout.durationText(3_720) == "1 hr")
    }

    @Test("A superset rests once per round, for the longest rest in it, and not after its last round")
    func supersetRests() throws {
        let supersetID = UUID()
        let workout = try makeWorkout([(.high, 3, 2), (.low, 2, 3), (.moderate, 0, 2)])
        workout.workoutExercises[0].setSuperset(supersetID)
        workout.workoutExercises[1].setSuperset(supersetID)

        let rests: [[TimeInterval]] = workout.steps.map { $0.map(\.restAfter) }
        // A W1 B W1 | A W2 B W2 | A W3 | A1 B1 | A2 B2 | B3, then C1 C2.
        let expected: [[TimeInterval]] = [[0, 150, 0, 150, 150, 0, 150, 0, 150, 0], [90, 0]]
        #expect(rests == expected)
        // Superset: setup 60 + 5 warmups + 5 working sets + 5 rests of 2:30. C: 60 + 2 sets + one 1:30 rest.
        #expect(workout.estimatedTimeLeft(pace: .defaults) == 1_390)
    }

    @Test("A workout under way counts only the sets left and the rests before them")
    func underWay() throws {
        let workout = try makeWorkout([(.low, 0, 3), (.moderate, 0, 3), (.low, 0, 2)], started: true)
        // Setup 60 + 3 sets of 40 + 2 rests of 0:45, setup 60 + 3 sets of 40 + 2 rests of 1:30,
        // setup 60 + 2 sets of 40 + 1 rest of 0:45.
        #expect(workout.estimatedTimeLeft(pace: .defaults) == 815)

        let first = workout.workoutExercises[0]
        for workoutSet in first.workingSets {
            first.completeSet(workoutSet, at: start.addingTimeInterval(60))
        }
        let second = workout.workoutExercises[1]
        second.completeSet(second.workingSets[0], at: start.addingTimeInterval(300))

        // The first exercise is done. The second is begun: no setup, 2 sets of 40 and the 2 rests of 1:30
        // before them. The third is untouched: 185.
        #expect(workout.estimatedTimeLeft(pace: .defaults) == 445)
    }

    @Test("A timed hold takes its planned length and the Get Set count, with no warmups")
    func timedHold() throws {
        let workout = try makeWorkout([(.low, 0, 2)])
        let workoutExercise = workout.workoutExercises[0]
        workoutExercise.exercise?.isTimed = true
        let step = try #require(workout.steps.first?.first)

        // 8 reps of 5 s, plus 3 s of Get Set.
        #expect(SetPace.defaults.seconds(for: step) == 43)
    }

    @Test("Cardio steps add their planned time, or a distance at the default pace")
    func cardio() {
        #expect(Workout.cardioSeconds(.time(minutes: 20)) == 1_200)
        #expect(Workout.cardioSeconds(.distance(meters: 5_000)) == 1_800)
        #expect(Workout.cardioSeconds(nil) == Workout.cardioDefaultSeconds)
    }

    @Test("Each set uses the most specific group with 25 logged sets")
    func paceFallsBack() throws {
        let workout = try makeWorkout([(.moderate, 1, 1)])
        let workoutExercise = workout.workoutExercises[0]
        let key = try #require(workoutExercise.exercise?.syncKey)
        let warmup = try #require(workout.steps.first?.first { $0.workoutSet.isWarmup })
        let working = try #require(workout.steps.first?.first { !$0.workoutSet.isWarmup })

        func samples(_ count: Int, key: String?, _ level: FatigueLevel, warmup: Bool = false, _ seconds: TimeInterval) -> [SetPace.Sample] {
            Array(repeating: SetPace.Sample(exerciseKey: key, fatigueLevel: level, isWarmup: warmup, seconds: seconds), count: count)
        }

        // Nothing logged: the defaults.
        #expect(SetPace.defaults.seconds(for: working) == 40)
        #expect(SetPace.defaults.seconds(for: warmup) == 30)

        // 25 working sets of any exercise.
        var pace = SetPace(samples: samples(25, key: "other", .high, 70))
        #expect(pace.seconds(for: working) == 70)
        #expect(pace.seconds(for: warmup) == 30)

        // 25 working sets at the exercise's fatigue level beat any exercise.
        pace = SetPace(samples: samples(25, key: "other", .high, 70) + samples(25, key: "other", .moderate, 50))
        #expect(pace.seconds(for: working) == 50)

        // 24 sets of this exercise aren't enough yet.
        pace = SetPace(samples: samples(25, key: "other", .moderate, 50) + samples(24, key: key, .moderate, 90))
        #expect(pace.seconds(for: working) == 50)

        // 25 sets of this exercise beat its fatigue level.
        pace = SetPace(samples: samples(25, key: "other", .moderate, 50) + samples(25, key: key, .moderate, 90))
        #expect(pace.seconds(for: working) == 90)
        #expect(pace.seconds(for: warmup) == 30)
    }

    @Test("The middle time is used, so one set left open doesn't drag the estimate")
    func paceUsesMedian() throws {
        let workout = try makeWorkout([(.moderate, 0, 1)])
        let step = try #require(workout.steps.first?.first)
        let times = Array(repeating: 40.0, count: 24) + [500]
        let pace = SetPace(samples: times.map { SetPace.Sample(exerciseKey: nil, fatigueLevel: .low, isWarmup: false, seconds: $0) })

        #expect(pace.seconds(for: step) == 40)
    }

    @Test("A logged set teaches its clock less the rest before it, leaving out the exercise's first set")
    func samplesFromLoggedSets() throws {
        let workout = try makeWorkout([(.low, 0, 4)], started: true)
        let workoutExercise = workout.workoutExercises[0]
        let sets = workoutExercise.workingSets
        workoutExercise.completeSet(sets[0], at: start.addingTimeInterval(120))
        workoutExercise.completeSet(sets[1], at: start.addingTimeInterval(220))
        workoutExercise.completeSet(sets[2], at: start.addingTimeInterval(310))
        // Left open for 15 minutes: not learned from.
        workoutExercise.completeSet(sets[3], at: start.addingTimeInterval(1_210))

        let seconds: [TimeInterval] = workout.setPaceSamples.map(\.seconds)
        #expect(seconds == [55, 45])
    }

    @Test("A template day is estimated as a program first runs it: 2 warmups and 2 working sets each")
    func templateDay() {
        var day = TemplateWorkoutDraft(enabled: true, order: 0, templateExercises: nil)
        #expect(day.estimatedDuration(pace: .defaults) == nil)

        let bench = Exercise(exerciseName: "Bench", exerciseEquipment: .dumbbell, primaryMuscleFocus: .chest, fatigueLevel: .moderate)
        _ = day.addTemplateExerciseDraft(exercise: bench)
        // Setup 60 + 2 warmups of 30 + 2 sets of 40 + 3 rests of 1:30.
        #expect(day.estimatedDuration(pace: .defaults) == 470)

        let supersetID = UUID()
        var paired = TemplateWorkoutDraft(enabled: true, order: 0, templateExercises: nil)
        let squat = Exercise(exerciseName: "Squat", exerciseEquipment: .barbell, primaryMuscleFocus: .quads, fatigueLevel: .high)
        let curl = Exercise(exerciseName: "Curl", exerciseEquipment: .dumbbell, primaryMuscleFocus: .biceps, fatigueLevel: .low)
        _ = paired.addTemplateExerciseDraft(exercise: squat, supersetID: supersetID)
        _ = paired.addTemplateExerciseDraft(exercise: curl, supersetID: supersetID)
        // Setup 60 + 4 rounds of two sets (2 x 60 + 2 x 80) + 3 rests of 2:30.
        #expect(paired.estimatedDuration(pace: .defaults) == 790)
    }

    @Test("Estimates read as the nearest 5 minutes, never under 5")
    func durationText() {
        #expect(Workout.durationText(60) == "5 min")
        #expect(Workout.durationText(2_700) == "45 min")
        #expect(Workout.durationText(3_520) == "1 hr")
        #expect(Workout.durationText(4_500) == "1 hr 15 min")
    }

    private func makeWorkout(
        _ plan: [(fatigueLevel: FatigueLevel, warmups: Int, sets: Int)],
        started: Bool = false
    ) throws -> Workout {
        let workout = Workout(order: 0)
        for (index, entry) in plan.enumerated() {
            let exercise = Exercise(
                exerciseName: "Exercise \(index + 1)",
                exerciseEquipment: .dumbbell,
                primaryMuscleFocus: .chest,
                fatigueLevel: entry.fatigueLevel
            )
            exercise.assignSyncID()
            let workoutExercise = try #require(workout.addWorkoutExercise(exercise: exercise))
            for _ in 0..<entry.warmups {
                _ = workoutExercise.addSet(type: .warmup, plannedReps: 8, plannedWeightTenthsPounds: 200)
            }
            for _ in 0..<entry.sets {
                _ = workoutExercise.addSet(plannedReps: 8, plannedWeightTenthsPounds: 300)
            }
        }
        container.mainContext.insert(workout)
        if started {
            workout.startAndCascade(at: start)
        }
        return workout
    }
}
