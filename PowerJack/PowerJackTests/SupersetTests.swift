//
//  SupersetTests.swift
//  PowerJackTests
//
//  Exercises stacked in the template are done one set of each in turn, and rest once each round is done.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct SupersetTests {
    /// Held by the suite instance so models stay valid for the whole test.
    private let container = PowerJackSeed.makeInMemoryContainer()
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    // MARK: Workout

    @Test("A superset takes one set of each exercise in turn, warmups first")
    func roundOrder() throws {
        let workout = try makeSupersetWorkout()
        let a = workout.workoutExercises[0]
        let b = workout.workoutExercises[1]

        var order: [String] = []
        var time = start
        // Up to C, which comes after the superset.
        while let current = workout.currentSet, current.workoutExercise !== workout.workoutExercises[2] {
            order.append(label(current.workoutSet, in: current.workoutExercise, a: a))
            current.workoutExercise.completeSet(current.workoutSet, at: time)
            time += 60
        }

        #expect(order == [
            "A W1", "B W1",
            "A W2", "B W2",
            "A W3",
            "A 1", "B 1",
            "A 2", "B 2",
            "B 3",
        ])
    }

    @Test("A superset rests once each round is done, for the longer of the two rests")
    func restAfterRound() throws {
        let workout = try makeSupersetWorkout()
        let a = workout.workoutExercises[0]
        let b = workout.workoutExercises[1]

        // A then B: no rest between them, then the longer rest (A's high fatigue, 2:30).
        a.completeSet(a.warmupSets[0], at: start)
        #expect(workout.currentRest == nil)
        #expect(workout.currentSet?.workoutExercise === b)

        b.completeSet(b.warmupSets[0], at: start + 30)
        let rest = try #require(workout.currentRest)
        #expect(rest.startedAt == start + 30)
        #expect(rest.duration == 150)
        #expect(rest.exerciseName == "A")
        #expect(rest.isWarmup)
        #expect(rest.setNumber == 2)

        // A's third warmup is a round on its own, so it rests for A's rest alone.
        a.completeSet(a.warmupSets[1], at: start + 300)
        b.completeSet(b.warmupSets[1], at: start + 330)
        a.completeSet(a.warmupSets[2], at: start + 600)
        #expect(workout.currentRest?.duration == 150)
        #expect(workout.currentSet?.workoutSet === a.workingSets[0])
    }

    @Test("A round of B alone rests for B's own rest, and the superset's last set starts no rest")
    func loneRoundUsesItsOwnRest() throws {
        let workout = try makeSupersetWorkout(bWorkingSets: 4)
        let a = workout.workoutExercises[0]
        let b = workout.workoutExercises[1]
        a.skipWarmups()
        b.skipWarmups()

        var time = start
        for workoutSet in [a.workingSets[0], b.workingSets[0], a.workingSets[1], b.workingSets[1], b.workingSets[2]] {
            let workoutExercise = workoutSet.workoutExerciseValue
            workoutExercise?.completeSet(workoutSet, at: time)
            time += 60
        }
        // B (low fatigue) rests 0:45 on its own.
        #expect(workout.currentRest?.duration == 45)

        b.completeSet(b.workingSets[3], at: time)
        #expect(workout.currentRest == nil)
        #expect(workout.currentSet?.workoutExercise === workout.workoutExercises[2])
    }

    @Test("Every exercise in a superset shows the rest after its round, and other exercises don't")
    func restShowsAcrossTheSuperset() throws {
        let workout = try makeSupersetWorkout()
        let a = workout.workoutExercises[0]
        let b = workout.workoutExercises[1]
        let c = workout.workoutExercises[2]
        a.skipWarmups()
        b.skipWarmups()

        // Mid-round there's no rest on either screen.
        a.completeSet(a.workingSets[0], at: start)
        #expect(workout.rest(shownOn: a) == nil)
        #expect(workout.rest(shownOn: b) == nil)

        // The round ends on B, where the lifter still is, so B shows the rest as well as A.
        b.completeSet(b.workingSets[0], at: start + 30)
        let rest = try #require(workout.currentRest)
        #expect(workout.rest(shownOn: a) == rest)
        #expect(workout.rest(shownOn: b) == rest)
        #expect(workout.rest(shownOn: c) == nil)
        #expect(workout.currentExerciseIndex == 0)
    }

    @Test("Going straight to A's first working set moves on to B's warmups with no rest until B's round is done")
    func noRestBeforePartnerWarmups() throws {
        let workout = try makeSupersetWorkout()
        let a = workout.workoutExercises[0]
        let b = workout.workoutExercises[1]

        // A's first working set skips A's warmups, but B still has its own to do.
        a.completeSet(a.workingSets[0], at: start)
        #expect(workout.currentSet?.workoutSet === b.warmupSets[0])
        #expect(workout.currentRest == nil)

        // Skipping B's warmups too, the round still waits for B's first working set.
        b.skipWarmups()
        #expect(workout.currentSet?.workoutSet === b.workingSets[0])
        #expect(workout.currentRest == nil)

        b.completeSet(b.workingSets[0], at: start + 30)
        #expect(workout.currentRest?.duration == 150)
    }

    @Test("Mid-round, the workout opens on the exercise whose turn it is")
    func currentExerciseFollowsTheRound() throws {
        let workout = try makeSupersetWorkout()
        let a = workout.workoutExercises[0]
        #expect(workout.currentExerciseIndex == 0)

        a.completeSet(a.warmupSets[0], at: start)

        #expect(workout.currentExerciseIndex == 1)
    }

    @Test("The Lock Screen logs the selected superset member after reopening and rejects the old check")
    func activityCheckAfterSwitching() throws {
        let workout = try makeSupersetWorkout()
        let exercises = workout.workoutExercises
        let c = exercises[2]
        c.completeSet(c.workingSets[0], at: start)
        let oldActivity = try #require(workout.activityState(at: start))
        let b = exercises[1]
        workout.focusExercise(b)
        try container.mainContext.save()

        let reopenedContext = ModelContext(container)
        let reopened = try #require(reopenedContext.model(for: workout.persistentModelID) as? Workout)
        let activity = try #require(reopened.activityState(at: start + 30))
        #expect(reopened.currentExerciseIndex == b.order)
        #expect(activity.exerciseOrder == b.order)
        #expect(activity.rest == nil)
        #expect(!reopened.completeCurrentSet(exerciseOrder: oldActivity.exerciseOrder, setOrder: oldActivity.setOrder))
        #expect(reopened.completeCurrentSet(exerciseOrder: activity.exerciseOrder, setOrder: activity.setOrder, at: start + 30))
        #expect(reopened.currentSet?.workoutExercise.order == exercises[0].order)
        #expect(reopened.workoutExercises[2].workingSets[1].status == .active)
    }

    @Test("Exercises only form a superset next to each other")
    func groupsNeedNeighbors() throws {
        let workout = try makeSupersetWorkout()
        let a = workout.workoutExercises[0]
        let b = workout.workoutExercises[1]
        let c = workout.workoutExercises[2]
        #expect(a.supersetPartners.map(\.exercise?.exerciseName) == ["B"])
        #expect(c.supersetPartners.isEmpty)

        workout.applyLayout([a, c, b].map { ($0, $0.exercise!, $0.supersetID) })

        #expect(a.supersetPartners.isEmpty)
        #expect(b.supersetPartners.isEmpty)
        #expect(workout.exerciseGroups.count == 3)
    }

    // MARK: Template builder

    @Test("Swiping starts superset A, and later exercises join it at its end or start B")
    func supersetting() throws {
        var day = makeDay(["A", "B", "C", "D"])
        #expect(day.supersets.isEmpty)

        day.startSuperset(with: day.blocks[1])
        #expect(day.blocks.map(\.isSuperset) == [false, true, false, false])
        #expect(day.supersetLetter(for: day.blocks[1]) == "A")

        // An exercise above the superset moves down into it.
        day.add(day.blocks[0], to: day.supersets[0])
        #expect(day.blocks.map { $0.exercises.map(\.exercise.exerciseName) } == [["B", "A"], ["C"], ["D"]])

        day.startSuperset(with: day.blocks[2])
        #expect(day.supersets.map { day.supersetLetter(for: $0) } == ["A", "B"])
        day.add(day.blocks[1], to: day.supersets[1])
        #expect(day.blocks.map { $0.exercises.map(\.exercise.exerciseName) } == [["B", "A"], ["D", "C"]])
    }

    @Test("Letters follow the supersets' order, and new ones stop at E")
    func supersetLetters() throws {
        var day = makeDay(["A", "B", "C"])
        day.startSuperset(with: day.blocks[0])
        day.startSuperset(with: day.blocks[2])
        day.moveBlocks(from: IndexSet(integer: 2), to: 0)
        #expect(day.blocks.map { $0.exercises.map(\.exercise.exerciseName) } == [["C"], ["A"], ["B"]])
        #expect(day.supersetLetter(for: day.blocks[0]) == "A")
        #expect(day.supersetLetter(for: day.blocks[1]) == "B")

        var full = makeDay((0..<7).map(String.init))
        for _ in 0..<7 {
            if let lone = full.blocks.first(where: { !$0.isSuperset }) {
                full.startSuperset(with: lone)
            }
        }
        #expect(full.supersets.count == 5)
        #expect(full.supersets.map { full.supersetLetter(for: $0) } == ["A", "B", "C", "D", "E"])
        #expect(!full.canStartSuperset)
        // Joining one of the five still works.
        let lone = try #require(full.blocks.first { !$0.isSuperset })
        full.add(lone, to: full.supersets[0])
        #expect(full.supersets[0].exercises.count == 2)
    }

    @Test("Moving a superset moves its exercises together, and removing a neighbor keeps it intact")
    func movingSupersets() throws {
        var day = makeDay(["A", "B", "C"])
        day.startSuperset(with: day.blocks[0])
        day.add(day.blocks[1], to: day.supersets[0])

        day.moveBlocks(from: IndexSet(integer: 0), to: 2)
        #expect(day.templateExerciseDrafts.map(\.exercise.exerciseName) == ["C", "A", "B"])
        #expect(day.blocks.map(\.isSuperset) == [false, true])

        day.removeTemplateExercises(at: IndexSet(integer: 0))
        #expect(day.blocks.map(\.isSuperset) == [true])
    }

    @Test("Exercises reorder inside their superset, and the rest of the day stays put")
    func reorderingInsideSuperset() throws {
        var day = makeDay(["A", "B", "C", "D", "E"])
        day.startSuperset(with: day.blocks[1])
        day.add(day.blocks[2], to: day.supersets[0])
        day.add(day.blocks[2], to: day.supersets[0])
        let supersetID = try #require(day.supersets[0].exercises[0].supersetID)
        #expect(names(day) == [["A"], ["B", "C", "D"], ["E"]])

        // Drag D to the top of the superset.
        day.moveExercises(inSuperset: supersetID, from: IndexSet(integer: 2), to: 0)
        #expect(names(day) == [["A"], ["D", "B", "C"], ["E"]])
        #expect(day.templateExerciseDrafts.map(\.order) == Array(0..<5))
        #expect(day.blocks.map(\.isSuperset) == [false, true, false])

        // Out-of-range moves change nothing.
        day.moveExercises(inSuperset: supersetID, from: IndexSet(integer: 5), to: 0)
        day.moveExercises(inSuperset: UUID(), from: IndexSet(integer: 0), to: 2)
        #expect(names(day) == [["A"], ["D", "B", "C"], ["E"]])
    }

    @Test("Taking one exercise out leaves the rest stacked, with it on its own just below")
    func removingOneFromSuperset() throws {
        var day = makeDay(["A", "B", "C", "D"])
        day.startSuperset(with: day.blocks[0])
        day.add(day.blocks[1], to: day.supersets[0])
        day.add(day.blocks[1], to: day.supersets[0])
        let supersetID = try #require(day.supersets[0].exercises[0].supersetID)
        #expect(names(day) == [["A", "B", "C"], ["D"]])

        // The first one out moves below the two left.
        day.removeFromSuperset(day.supersets[0].exercises[0].id)
        #expect(names(day) == [["B", "C"], ["A"], ["D"]])
        #expect(day.blocks.map(\.isSuperset) == [true, false, false])

        // Down to one, it ends, so the builder, the workout and the export all show it on its own.
        day.removeFromSuperset(day.supersets[0].exercises[1].id)
        #expect(names(day) == [["B"], ["C"], ["A"], ["D"]])
        #expect(day.superset(supersetID) == nil)
        #expect(day.supersets.isEmpty)
        #expect(day.templateExerciseDrafts.map(\.order) == Array(0..<4))
    }

    @Test("Changing an exercise keeps its spot, and its superset when it's in one")
    func changingKeepsSpot() throws {
        var day = makeDay(["A", "B", "C", "D"])
        day.startSuperset(with: day.blocks[1])
        day.add(day.blocks[2], to: day.supersets[0])
        let supersetID = try #require(day.supersets[0].exercises[0].supersetID)
        let e = makeDay(["E"]).templateExerciseDrafts[0].exercise
        let f = makeDay(["F"]).templateExerciseDrafts[0].exercise

        // In a superset, the new one takes the old one's place in it.
        let b = day.supersets[0].exercises[0]
        day.changeExercise(b.id, to: e)
        #expect(names(day) == [["A"], ["E", "C"], ["D"]])
        #expect(day.superset(supersetID)?.exercises.map(\.exercise.exerciseName) == ["E", "C"])
        #expect(!day.templateExerciseDrafts.contains { $0.id == b.id }, "A new ID, so a running day gives it its own sets")

        // On its own, it stays on its own in the same spot.
        let a = day.templateExerciseDrafts[0]
        day.changeExercise(a.id, to: f)
        #expect(names(day) == [["F"], ["E", "C"], ["D"]])
        #expect(day.templateExerciseDrafts[0].supersetID == nil)
        #expect(day.templateExerciseDrafts.map(\.order) == Array(0..<4))

        // Picking the same exercise, or one no longer on the day, changes nothing.
        let unchanged = day.templateExerciseDrafts
        day.changeExercise(unchanged[3].id, to: unchanged[3].exercise)
        day.changeExercise(UUID(), to: e)
        #expect(day.templateExerciseDrafts == unchanged)
    }

    @Test("Removing a superset's partner ends it, but one just started waits for others")
    func supersetLeftAloneEnds() throws {
        var day = makeDay(["A", "B", "C"])
        day.startSuperset(with: day.blocks[0])
        #expect(day.blocks.map(\.isSuperset) == [true, false, false])

        day.add(day.blocks[1], to: day.supersets[0])
        day.removeTemplateExercises(at: IndexSet(integer: 1))
        #expect(names(day) == [["A"], ["C"]])
        #expect(day.supersets.isEmpty)
    }

    @Test("A reordered superset saves and reaches the program in its new order")
    func reorderedSupersetSaves() throws {
        let program = try makeProgram(templateType: .hypertrophy, weeks: 1)
        let template = try #require(program.templateProgram)
        var draft = TemplateProgramDraft(templateProgram: template)
        let supersetID = try #require(draft.templateWorkoutDraftsValue[0].supersets[0].exercises[0].supersetID)
        draft.templateWorkoutDraftsValue[0].moveExercises(inSuperset: supersetID, from: IndexSet(integer: 1), to: 0)

        draft.apply(to: template)

        let saved = template.templateWorkouts[0].templateExercises
        #expect(saved.map { $0.exercise?.exerciseName } == ["Superset Row", "Superset Bench", "Superset Curl"])
        #expect(saved[0].supersetID == saved[1].supersetID)
        #expect(saved[0].supersetID != nil)
        #expect(saved[2].supersetID == nil)
    }

    @Test("A saved superset reaches the program's first week", arguments: TemplateType.allCases)
    func supersetReachesProgram(templateType: TemplateType) throws {
        let program = try makeProgram(templateType: templateType, weeks: 1)
        let exercises = try #require(program.programWeeks.first?.workouts.first?.workoutExercises)

        #expect(exercises[0].supersetPartners.map { $0 === exercises[1] } == [true])
        #expect(exercises[2].supersetPartners.isEmpty)
    }

    @Test("Editing only the stacking still saves it")
    func applyingStackingSaves() throws {
        let program = try makeProgram(templateType: .hypertrophy, weeks: 1)
        let template = try #require(program.templateProgram)
        var draft = TemplateProgramDraft(templateProgram: template)
        // The draft reads the saved superset back in.
        #expect(draft.templateWorkoutDraftsValue[0].blocks.map(\.isSuperset) == [true, false])
        draft.templateWorkoutDraftsValue[0].unstack(draft.templateWorkoutDraftsValue[0].blocks[0])

        draft.apply(to: template)

        #expect(template.templateWorkouts[0].templateExercises.allSatisfy { $0.supersetID == nil })
    }

    @Test("Next week keeps the superset", arguments: TemplateType.allCases)
    func nextWeekKeepsSuperset(templateType: TemplateType) throws {
        let program = try makeProgram(templateType: templateType, weeks: 2)
        // Both days of week one.
        var next = try #require(program.nextWorkout)
        for _ in 0..<2 {
            next.startAndCascade()
            for workoutExercise in next.workoutExercises {
                for workoutSet in workoutExercise.workoutSets {
                    workoutSet.reps = workoutSet.repsPlanned ?? 10
                    workoutSet.weightTenthsPounds = workoutSet.weightTenthsPlannedPounds ?? 1000
                    workoutSet.complete()
                }
                workoutExercise.addFeedback(feedback: ExerciseFeedback(levelOfEffort: .challenge, levelOfPain: .none))
            }
            next = try #require(program.finishWorkout(next))
        }
        #expect(program.programWeeks[1].workouts.first === next)

        let exercises = next.workoutExercises
        #expect(exercises.count == 3)
        #expect(exercises[0].supersetPartners.map { $0 === exercises[1] } == [true])
        #expect(exercises[2].supersetPartners.isEmpty)
    }

    // MARK: Helpers

    /// A (high fatigue) with 3 warmups and 2 working sets, superset with B (low fatigue) with 2 warmups
    /// and 3 working sets, then C on its own.
    private func makeSupersetWorkout(bWorkingSets: Int = 3) throws -> Workout {
        let workout = Workout(order: 0)
        let supersetID = UUID()
        let plan: [(name: String, fatigue: FatigueLevel, warmups: Int, sets: Int, superset: UUID?)] = [
            ("A", .high, 3, 2, supersetID),
            ("B", .low, 2, bWorkingSets, supersetID),
            ("C", .moderate, 0, 2, nil),
        ]
        for entry in plan {
            let exercise = Exercise(
                exerciseName: entry.name,
                exerciseEquipment: .dumbbell,
                primaryMuscleFocus: .biceps,
                fatigueLevel: entry.fatigue
            )
            let workoutExercise = try #require(workout.addWorkoutExercise(exercise: exercise))
            workoutExercise.setSuperset(entry.superset)
            for _ in 0..<entry.warmups {
                _ = workoutExercise.addSet(type: .warmup, plannedReps: 8, plannedWeightTenthsPounds: 200)
            }
            for _ in 0..<entry.sets {
                _ = workoutExercise.addSet(plannedReps: 10, plannedWeightTenthsPounds: 300)
            }
        }
        container.mainContext.insert(workout)
        workout.startAndCascade()
        return workout
    }

    private func label(_ workoutSet: WorkoutSet, in workoutExercise: WorkoutExercise, a: WorkoutExercise) -> String {
        let name = workoutExercise === a ? "A" : "B"
        let number = workoutExercise.number(of: workoutSet)
        return workoutSet.isWarmup ? "\(name) W\(number)" : "\(name) \(number)"
    }

    private func names(_ day: TemplateWorkoutDraft) -> [[String]] {
        day.blocks.map { $0.exercises.map(\.exercise.exerciseName) }
    }

    private func makeDay(_ names: [String]) -> TemplateWorkoutDraft {
        var day = TemplateWorkoutDraft(enabled: true, order: 0, templateExercises: nil)
        for name in names {
            let exercise = Exercise(exerciseName: name, exerciseEquipment: .dumbbell, primaryMuscleFocus: .biceps)
            container.mainContext.insert(exercise)
            day.addTemplateExerciseDraft(exercise: exercise)
        }
        return day
    }

    /// One day: Bench and Row stacked into a superset, then Curl on its own.
    private func makeTemplate(_ templateType: TemplateType) throws -> TemplateProgram {
        var draft = TemplateProgramDraft(templateType: templateType)
        draft.templateName = "Superset"
        draft.workoutsPerWeek = 2
        draft.templateMuscleFocus = [.chest]
        let lifts: [(String, Muscle, FatigueLevel)] = [
            ("Superset Bench", .chest, .high),
            ("Superset Row", .back, .moderate),
            ("Superset Curl", .biceps, .low),
        ]
        for (name, muscle, fatigue) in lifts {
            let exercise = Exercise(
                exerciseName: name,
                exerciseEquipment: .barbell,
                primaryMuscleFocus: muscle,
                minReps: 6,
                maxReps: 12,
                fatigueLevel: fatigue
            )
            container.mainContext.insert(exercise)
            draft.templateWorkoutDraftsValue[0].addTemplateExerciseDraft(exercise: exercise)
            draft.templateWorkoutDraftsValue[1].addTemplateExerciseDraft(exercise: exercise)
        }
        draft.templateWorkoutDraftsValue[0].startSuperset(with: draft.templateWorkoutDraftsValue[0].blocks[0])
        draft.templateWorkoutDraftsValue[0].add(
            draft.templateWorkoutDraftsValue[0].blocks[1],
            to: draft.templateWorkoutDraftsValue[0].supersets[0]
        )
        let template = try #require(draft.makeTemplate())
        container.mainContext.insert(template)
        return template
    }

    private func makeProgram(templateType: TemplateType, weeks: Int) throws -> Program {
        let program = Program(programLengthWeeks: weeks, templateProgram: try makeTemplate(templateType))
        try container.mainContext.insertAndSave(program)
        program.start()
        return program
    }
}
