//
//  ProgramLayoutTests.swift
//  PowerJackTests
//
//  A running program's days can be edited in the template builder. Workouts not started yet and the one in
//  progress change now (keeping anything logged), days already done change from next week, and later weeks
//  follow the edit.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct ProgramLayoutTests {
    @Test("Every day opens with its exercises; days already started say their changes start next week")
    func startedDaysOpen() throws {
        let (container, template) = try makeTemplate("Full Body")
        let program = try startProgram(template, in: container)
        try finishNextWorkout(of: program)

        let draft = ProgramLayoutDraft(program: program)

        #expect(draft.lockedDays.isEmpty)
        #expect(draft.dayNotes == [0: "Day 1 is done for this week. Changes start next week."])
        let week = try #require(program.programWeeks.first)
        for (index, workout) in week.workouts.enumerated() {
            #expect(
                draft.days.templateWorkoutDraftsValue[index].templateExerciseDrafts.map(\.exercise.exerciseName)
                    == workout.workoutExercises.compactMap(\.exercise?.exerciseName)
            )
        }
        #expect(draft.days.workoutsPerWeek == template.workoutsPerWeek)
    }

    @Test("Editing a day already done leaves this week alone and changes it from next week on",
          arguments: TemplateCatalog.entries.map(\.name))
    func doneDayChangesNextWeek(templateName: String) throws {
        let (container, template) = try makeTemplate(templateName)
        let program = try startProgram(template, in: container)
        try finishNextWorkout(of: program)
        let dayOne = try #require(program.programWeeks.first?.workouts[0])
        let loggedThisWeek = dayOne.workoutExercises.compactMap(\.exercise?.exerciseName)
        let curl = try #require(try container.mainContext.fetch(FetchDescriptor<Exercise>()).first {
            $0.exerciseName == "Dumbbell Curl"
        })

        var draft = ProgramLayoutDraft(program: program)
        var day = draft.days.templateWorkoutDraftsValue[0]
        day.removeTemplateExercises(at: IndexSet(integer: 0))
        day.addTemplateExerciseDraft(exercise: curl)
        day.startSuperset(with: day.blocks[0])
        day.add(day.blocks[1], to: day.supersets[0])
        draft.days.templateWorkoutDraftsValue[0] = day
        draft.apply()
        try container.mainContext.save()

        let expected = day.templateExerciseDrafts.map(\.exercise.exerciseName)
        #expect(dayOne.workoutExercises.compactMap(\.exercise?.exerciseName) == loggedThisWeek)
        #expect(dayOne.nextWeekLayout?.compactMap(\.exercise?.exerciseName) == expected)
        // Opening Edit Days again shows the saved edit.
        #expect(
            ProgramLayoutDraft(program: program).days.templateWorkoutDraftsValue[0].templateExerciseDrafts
                .map(\.exercise.exerciseName) == expected
        )

        // Every later week's day one has the edit, with its sets planned.
        while let workout = program.nextWorkout {
            try finishNextWorkout(of: program)
            guard let week = program.programWeek(containing: workout), week.order > 0, workout.order == 0 else { continue }
            #expect(workout.workoutExercises.compactMap(\.exercise?.exerciseName) == expected, "\(templateName) week \(week.order + 1)")
            #expect(workout.workoutExercises[0].supersetPartners.first === workout.workoutExercises[1])
            #expect(workout.workoutExercises.allSatisfy { !$0.workingSets.isEmpty }, "\(templateName) week \(week.order + 1)")
        }
        #expect(dayOne.nextWeekLayout == nil)
    }

    @Test("Undoing a done day's edit leaves nothing waiting for next week")
    func undoneEditClears() throws {
        let (container, template) = try makeTemplate("Full Body")
        let program = try startProgram(template, in: container)
        try finishNextWorkout(of: program)
        let dayOne = try #require(program.programWeeks.first?.workouts[0])

        var draft = ProgramLayoutDraft(program: program)
        let original = draft.days.templateWorkoutDraftsValue[0]
        draft.days.templateWorkoutDraftsValue[0].removeTemplateExercises(at: IndexSet(integer: 0))
        draft.apply()
        #expect(dayOne.nextWeekLayout != nil)

        draft.days.templateWorkoutDraftsValue[0] = original
        draft.apply()
        #expect(dayOne.nextWeekLayout == nil)
    }

    @Test("Removing, moving, adding and stacking change the open day and every later week",
          arguments: TemplateCatalog.entries.map(\.name))
    func editsCarryForward(templateName: String) throws {
        let (container, template) = try makeTemplate(templateName)
        let program = try startProgram(template, in: container)
        try finishNextWorkout(of: program)
        let dayTwo = try #require(program.programWeeks.first?.workouts[1])
        let curl = try #require(try container.mainContext.fetch(FetchDescriptor<Exercise>()).first {
            $0.exerciseName == "Dumbbell Curl"
        })

        var draft = ProgramLayoutDraft(program: program)
        var day = draft.days.templateWorkoutDraftsValue[1]
        day.removeTemplateExercises(at: IndexSet(integer: 0))
        day.moveTemplateExercises(from: IndexSet(integer: day.templateExerciseDrafts.count - 1), to: 0)
        day.addTemplateExerciseDraft(exercise: curl)
        day.startSuperset(with: day.blocks[0])
        day.add(day.blocks[1], to: day.supersets[0])
        draft.days.templateWorkoutDraftsValue[1] = day
        draft.apply()
        try container.mainContext.save()

        let expected = day.templateExerciseDrafts.map(\.exercise.exerciseName)
        #expect(dayTwo.workoutExercises.compactMap(\.exercise?.exerciseName) == expected)
        #expect(dayTwo.workoutExercises[0].supersetPartners.first === dayTwo.workoutExercises[1])
        let added = try #require(dayTwo.workoutExercises.last)
        #expect(added.exercise === curl)
        #expect(added.workingSets.count == WorkoutExercise.initialSets)

        // Applying again changes nothing.
        let before = dayTwo.workoutExercises.map(ObjectIdentifier.init)
        draft.apply()
        #expect(dayTwo.workoutExercises.map(ObjectIdentifier.init) == before)

        // Every later week keeps the edit, and its engine plans every exercise.
        while let workout = program.nextWorkout {
            try finishNextWorkout(of: program)
            guard let week = program.programWeek(containing: workout), week.order > 0, workout.order == 1 else { continue }
            #expect(workout.workoutExercises.compactMap(\.exercise?.exerciseName) == expected, "\(templateName) week \(week.order + 1)")
            #expect(workout.workoutExercises[0].supersetPartners.first === workout.workoutExercises[1])
            #expect(workout.workoutExercises.allSatisfy { !$0.workingSets.isEmpty }, "\(templateName) week \(week.order + 1)")
        }
        #expect(program.status == .complete)
    }

    @Test("In the program's last week, a finished day is locked")
    func lockedMessages() throws {
        let (container, template) = try makeTemplate("Full Body")
        let program = try startProgram(template, in: container, weeks: 1)
        try finishNextWorkout(of: program)

        let draft = ProgramLayoutDraft(program: program)

        #expect(draft.lockedDays[0]?.title == "Day 1 is done for this week")
        #expect(draft.lockedDays[0]?.detail == nil)
    }

    @Test("The day in progress changes now: logged exercises keep their sets, new ones are ready to log, and later weeks follow",
          arguments: TemplateCatalog.entries.map(\.name))
    func liveDayChangesNow(templateName: String) throws {
        let (container, template) = try makeTemplate(templateName)
        let program = try startProgram(template, in: container)
        let dayOne = try startNextWorkout(of: program)
        let logged = try #require(dayOne.workoutExercises.first)
        try logSets(of: logged)
        let loggedSets = logged.workoutSets.map { ($0.status, $0.reps, $0.weightTenthsPounds) }
        let untouched = try #require(dayOne.workoutExercises.last)
        let curl = try #require(try container.mainContext.fetch(FetchDescriptor<Exercise>()).first {
            $0.exerciseName == "Dumbbell Curl"
        })

        var draft = ProgramLayoutDraft(program: program)
        #expect(draft.lockedDays.isEmpty)
        #expect(draft.dayNotes == [0: "Day 1 is in progress. Changes start now, and logged exercises stay."])
        let loggedDraft = try #require(draft.days.templateWorkoutDraftsValue[0].templateExerciseDrafts.first)
        #expect(draft.loggedExercises == [loggedDraft.id])

        var day = draft.days.templateWorkoutDraftsValue[0]
        day.removeTemplateExercises(at: IndexSet(integer: day.templateExerciseDrafts.count - 1))
        day.addTemplateExerciseDraft(exercise: curl)
        day.moveTemplateExercises(from: IndexSet(integer: day.templateExerciseDrafts.count - 1), to: 1)
        draft.days.templateWorkoutDraftsValue[0] = day
        draft.apply()
        try container.mainContext.save()

        let expected = day.templateExerciseDrafts.map(\.exercise.exerciseName)
        #expect(dayOne.status == .active)
        #expect(dayOne.workoutExercises.compactMap(\.exercise?.exerciseName) == expected)
        #expect(!dayOne.workoutExercises.contains { $0 === untouched })
        #expect(dayOne.workoutExercises[0] === logged)
        #expect(logged.workoutSets.map { ($0.status, $0.reps, $0.weightTenthsPounds) }.elementsEqual(loggedSets) { $0 == $1 })
        let added = dayOne.workoutExercises[1]
        #expect(added.exercise === curl)
        #expect(added.status == .active)
        #expect(added.workingSets.count == WorkoutExercise.initialSets)
        #expect(added.workoutSets.allSatisfy { $0.status == .active })

        // Applying again changes nothing.
        let before = dayOne.workoutExercises.map(ObjectIdentifier.init)
        draft.apply()
        #expect(dayOne.workoutExercises.map(ObjectIdentifier.init) == before)

        // Finishing the day, then every later week's day one, keeps the edit.
        for workoutExercise in dayOne.workoutExercises {
            try logSets(of: workoutExercise)
        }
        program.finishWorkout(dayOne)
        try container.mainContext.save()
        #expect(dayOne.workoutExercises[0].workoutSets.map { ($0.status, $0.reps, $0.weightTenthsPounds) }
            .elementsEqual(loggedSets) { $0 == $1 })
        while let workout = program.nextWorkout {
            try finishNextWorkout(of: program)
            guard let week = program.programWeek(containing: workout), week.order > 0, workout.order == 0 else { continue }
            #expect(workout.workoutExercises.compactMap(\.exercise?.exerciseName) == expected, "\(templateName) week \(week.order + 1)")
            #expect(workout.workoutExercises.allSatisfy { !$0.workingSets.isEmpty }, "\(templateName) week \(week.order + 1)")
        }
        #expect(program.status == .complete)
    }

    @Test("An exercise with logged sets stays in the day in progress, even when an edit leaves it out")
    func loggedExerciseStays() throws {
        let (container, template) = try makeTemplate("Full Body")
        let program = try startProgram(template, in: container)
        let dayOne = try startNextWorkout(of: program)
        let logged = try #require(dayOne.workoutExercises.dropFirst().first)
        try logSets(of: logged)
        let names = dayOne.workoutExercises.compactMap(\.exercise?.exerciseName)
        let setCount = logged.workoutSets.count

        // Like copying an empty day over it with Replace.
        var draft = ProgramLayoutDraft(program: program)
        let all = IndexSet(draft.days.templateWorkoutDraftsValue[0].templateExerciseDrafts.indices)
        draft.days.templateWorkoutDraftsValue[0].removeTemplateExercises(at: all)
        draft.apply()
        try container.mainContext.save()

        #expect(dayOne.workoutExercises.count == 1)
        #expect(dayOne.workoutExercises.first === logged)
        #expect(logged.workoutSets.count == setCount)
        #expect(logged.completedWorkingSets == logged.workingSets.count)
        // The builder shows what the workout kept.
        let shown = draft.days.templateWorkoutDraftsValue[0].templateExerciseDrafts
        #expect(shown.map(\.exercise.exerciseName) == [names[1]])
        #expect(draft.loggedExercises == Set(shown.map(\.id)))
    }

    @Test("Changing an exercise in the day in progress swaps it in the same spot, ready to log, and later weeks follow")
    func liveDayChange() throws {
        let (container, template) = try makeTemplate("Full Body")
        let program = try startProgram(template, in: container)
        let dayOne = try startNextWorkout(of: program)
        let logged = try #require(dayOne.workoutExercises.first)
        try logSets(of: logged)
        let changed = try #require(dayOne.workoutExercises.dropFirst().first)
        let curl = try #require(try container.mainContext.fetch(FetchDescriptor<Exercise>()).first {
            $0.exerciseName == "Dumbbell Curl"
        })

        var draft = ProgramLayoutDraft(program: program)
        var day = draft.days.templateWorkoutDraftsValue[0]
        let count = day.templateExerciseDrafts.count
        day.changeExercise(day.templateExerciseDrafts[1].id, to: curl)
        draft.days.templateWorkoutDraftsValue[0] = day
        draft.apply()
        try container.mainContext.save()

        let expected = day.templateExerciseDrafts.map(\.exercise.exerciseName)
        #expect(dayOne.workoutExercises.count == count)
        #expect(dayOne.workoutExercises[0] === logged)
        #expect(!dayOne.workoutExercises.contains { $0 === changed })
        let added = dayOne.workoutExercises[1]
        #expect(added.exercise === curl)
        #expect(added.status == .active)
        #expect(added.workingSets.count == WorkoutExercise.initialSets)
        #expect(dayOne.workoutExercises.compactMap(\.exercise?.exerciseName) == expected)

        for workoutExercise in dayOne.workoutExercises {
            try logSets(of: workoutExercise)
        }
        program.finishWorkout(dayOne)
        try container.mainContext.save()
        while let workout = program.nextWorkout {
            try finishNextWorkout(of: program)
            guard let week = program.programWeek(containing: workout), week.order > 0, workout.order == 0 else { continue }
            #expect(workout.workoutExercises.compactMap(\.exercise?.exerciseName) == expected, "week \(week.order + 1)")
        }
    }

    @Test("A skipped exercise in the day in progress stays too")
    func skippedExerciseStays() throws {
        let (container, template) = try makeTemplate("Full Body")
        let program = try startProgram(template, in: container)
        let dayOne = try startNextWorkout(of: program)
        let skipped = try #require(dayOne.workoutExercises.first)
        skipped.skipAndCascade()

        var draft = ProgramLayoutDraft(program: program)
        draft.days.templateWorkoutDraftsValue[0].removeTemplateExercises(at: IndexSet(integer: 0))
        draft.apply()

        #expect(dayOne.workoutExercises.first === skipped)
    }

    @Test("A stacked superset in the day in progress takes effect now")
    func liveDaySupersets() throws {
        let (container, template) = try makeTemplate("Full Body")
        let program = try startProgram(template, in: container)
        let dayOne = try startNextWorkout(of: program)

        var draft = ProgramLayoutDraft(program: program)
        var day = draft.days.templateWorkoutDraftsValue[0]
        day.startSuperset(with: day.blocks[0])
        day.add(day.blocks[1], to: day.supersets[0])
        draft.days.templateWorkoutDraftsValue[0] = day
        draft.apply()
        try container.mainContext.save()

        #expect(dayOne.workoutExercises[0].supersetPartners.first === dayOne.workoutExercises[1])
    }

    @Test("An edit to the day in progress replaces one saved for next week before it started")
    func liveEditClearsNextWeekEdit() throws {
        let (container, template) = try makeTemplate("Full Body")
        let program = try startProgram(template, in: container)
        let dayOne = try startNextWorkout(of: program)
        let first = try #require(dayOne.workoutExercises.first?.exercise)
        dayOne.setNextWeekLayout([(exercise: first, supersetID: nil)])

        var draft = ProgramLayoutDraft(program: program)
        draft.apply()
        #expect(dayOne.nextWeekLayout != nil, "Opening and saving without a change keeps it")

        draft.days.templateWorkoutDraftsValue[0].removeTemplateExercises(at: IndexSet(integer: 0))
        draft.apply()
        #expect(dayOne.nextWeekLayout == nil)
    }

    @Test("In the program's last week, the day in progress can still be edited")
    func lastWeekLiveDayOpens() throws {
        let (container, template) = try makeTemplate("Full Body")
        let program = try startProgram(template, in: container, weeks: 1)
        try finishNextWorkout(of: program)
        _ = try startNextWorkout(of: program)

        let draft = ProgramLayoutDraft(program: program)

        #expect(draft.lockedDays.keys.sorted() == [0])
        #expect(draft.dayNotes[1] == "Day 2 is in progress. Changes start now, and logged exercises stay.")
    }

    @Test("A day emptied in Edit Days keeps its exercises, so its workout never runs empty")
    func emptiedDayKeepsExercises() throws {
        let (container, template) = try makeTemplate(TemplateCatalog.entries[0].name)
        let program = try startProgram(template, in: container)
        let dayOne = try #require(program.programWeeks.first?.workouts.first)
        let before = dayOne.workoutExercises.map(ObjectIdentifier.init)

        var draft = ProgramLayoutDraft(program: program)
        var day = draft.days.templateWorkoutDraftsValue[0]
        day.removeTemplateExercises(at: IndexSet(day.templateExerciseDrafts.indices))
        draft.days.templateWorkoutDraftsValue[0] = day
        draft.apply()

        #expect(!before.isEmpty)
        #expect(dayOne.workoutExercises.map(ObjectIdentifier.init) == before)
    }

    @Test("Swapping two planned days moves their exercises, sets exactly as written, and deletes nothing")
    func swapPlannedDays() throws {
        let (container, template) = try makeTemplate("Full Body")
        let program = try startProgram(template, in: container)
        let week = try #require(program.programWeeks.first)
        let (dayOne, dayTwo) = (week.workouts[0], week.workouts[1])
        func written(_ workout: Workout) -> [[String]] {
            workout.workoutExercises.map { exercise in
                exercise.workoutSets.map { "\($0.repsPlanned ?? -1)x\($0.weightTenthsPlannedPounds ?? -1)" }
            }
        }
        let oneRows = dayOne.workoutExercises.map(\.persistentModelID)
        let twoRows = dayTwo.workoutExercises.map(\.persistentModelID)
        let (oneSets, twoSets) = (written(dayOne), written(dayTwo))
        let rowCount = try container.mainContext.fetchCount(FetchDescriptor<WorkoutExercise>())

        var draft = ProgramLayoutDraft(program: program)
        #expect(draft.daysWithLoggedSets.isEmpty)
        draft.days.swapTemplateWorkouts(0, 1)
        draft.apply()
        try container.mainContext.save()

        #expect(dayOne.workoutExercises.map(\.persistentModelID) == twoRows)
        #expect(dayTwo.workoutExercises.map(\.persistentModelID) == oneRows)
        #expect(written(dayOne) == twoSets)
        #expect(written(dayTwo) == oneSets)
        #expect(dayTwo.workoutExercises.allSatisfy { $0.status == .planned && $0.workoutValue === dayTwo })
        #expect(try container.mainContext.fetchCount(FetchDescriptor<WorkoutExercise>()) == rowCount)

        // Swapping back puts every exercise home again.
        draft.days.swapTemplateWorkouts(0, 1)
        draft.apply()
        #expect(dayOne.workoutExercises.map(\.persistentModelID) == oneRows)
        #expect(dayTwo.workoutExercises.map(\.persistentModelID) == twoRows)
        #expect(written(dayOne) == oneSets)
    }

    @Test("A day in progress with logged sets can't be swapped, and its logged sets never leave it")
    func loggedDayStays() throws {
        let (container, template) = try makeTemplate("Full Body")
        let program = try startProgram(template, in: container)
        let dayOne = try startNextWorkout(of: program)
        let logged = try #require(dayOne.workoutExercises.first)
        try logSets(of: logged)
        let dayTwo = try #require(program.programWeeks.first?.workouts[1])
        let twoRows = dayTwo.workoutExercises.map(\.persistentModelID)

        var draft = ProgramLayoutDraft(program: program)
        #expect(draft.daysWithLoggedSets == [0])

        // Even if a swap got through, the logged exercise stays on day 1 and day 2's planned ones join it.
        draft.days.swapTemplateWorkouts(0, 1)
        draft.apply()
        try container.mainContext.save()

        #expect(dayOne.workoutExercises.contains { $0.persistentModelID == logged.persistentModelID })
        #expect(logged.completedWorkingSets == logged.workingSets.count)
        #expect(!dayTwo.workoutExercises.contains { $0.persistentModelID == logged.persistentModelID })
        #expect(twoRows.allSatisfy { row in dayOne.workoutExercises.contains { $0.persistentModelID == row } })
        #expect(dayOne.workoutExercises.allSatisfy { $0.status == .active || $0.hasLoggedWork })
        #expect(!dayTwo.workoutExercises.isEmpty)
        #expect(dayTwo.workoutExercises.allSatisfy { $0.status == .planned })
    }

    // MARK: Do Workout Now

    @Test("Only a later planned day of this week can be done now, and only while no workout is underway")
    func whichDaysCanBeDoneNow() throws {
        let (container, template) = try makeTemplate("Full Body")
        let program = try startProgram(template, in: container)
        let week = try #require(program.programWeeks.first)
        #expect(program.upNext(before: week.workouts[0]) == nil, "Day 1 is already up next")
        #expect(program.upNext(before: week.workouts[2]) === week.workouts[0])

        _ = try startNextWorkout(of: program)
        #expect(program.upNext(before: week.workouts[2]) == nil, "Day 1 is in progress")
        #expect(program.swapForGood(week.workouts[2]) == nil)
    }

    @Test("Just this week: day 3 runs in day 1's place, day 1 in day 3's, and next week is back to normal with the same plan",
          arguments: ["Full Body", "Big Three", "Power Full Body"])
    func doDayNowJustThisWeek(templateName: String) throws {
        let (container, template) = try makeTemplate(templateName)
        let program = try startProgram(template, in: container)
        let week = try #require(program.programWeeks.first)
        let (dayOne, dayTwo, dayThree) = (week.workouts[0], week.workouts[1], week.workouts[2])
        let weekOne = week.workouts.map(Self.plan)

        let started = try #require(program.swapForThisWeek(dayThree))
        try container.mainContext.save()
        #expect(started.persistentModelID == dayThree.persistentModelID)
        #expect(week.workouts.map(\.persistentModelID) == [dayThree, dayTwo, dayOne].map(\.persistentModelID))
        #expect(week.workouts.map(\.homeOrder) == [2, 1, 0])
        #expect(week.workouts.map(Self.plan).map(\.names) == [weekOne[2].names, weekOne[1].names, weekOne[0].names],
                "Each workout keeps its own exercises and sets")
        #expect(week.workouts.map(Self.plan).map(\.sets) == [weekOne[2].sets, weekOne[1].sets, weekOne[0].sets])
        // Edit Days still shows each day's own exercises.
        #expect(ProgramLayoutDraft(program: program).days.templateWorkoutDraftsValue[0].templateExerciseDrafts
            .map(\.exercise.exerciseName) == weekOne[0].names)

        // This week runs day 3, then day 2, then day 1.
        var done: [Workout] = []
        var lifted: [Int: DayPlan] = [:]
        while let workout = program.nextWorkout, program.programWeek(containing: workout) === week {
            done.append(workout)
            lifted[workout.homeOrder] = try finishNextWorkout(of: program)
        }
        #expect(done.map(\.persistentModelID) == [dayThree, dayTwo, dayOne].map(\.persistentModelID))
        // Once the week is done every day is back in its own place.
        #expect(week.workouts.map(\.persistentModelID) == [dayOne, dayTwo, dayThree].map(\.persistentModelID))
        #expect(week.workouts.allSatisfy { $0.homeOrder == $0.order })

        let control = try playWeekOne(templateName)
        // Day 1 and day 2 lift what they would have in order. Day 3 is lifted first, so it can only differ where a
        // lift it shares with an earlier day would have built on that day's session.
        #expect(lifted[0]?.sets == control.lifted[0].sets, "Day 1, done last, plans as if done first")
        #expect(lifted[1]?.sets == control.lifted[1].sets)
        let nextWeek = try #require(program.programWeeks.dropFirst().first).workouts.map(Self.plan)
        #expect(nextWeek.map(\.names) == control.nextWeek.map(\.names), "Next week is back to normal")
        #expect(nextWeek.allSatisfy { $0.sets.allSatisfy { !$0.isEmpty } })
        #expect(nextWeek.map(\.sets) == control.nextWeek.map(\.sets), "Each day progresses from its own session")
    }

    @Test("Stopping a program mid-week puts days moved for this week back in their own place")
    func stoppingReturnsDaysHome() throws {
        let (container, template) = try makeTemplate("Full Body")
        let program = try startProgram(template, in: container)
        let week = try #require(program.programWeeks.first)
        let dayOne = week.workouts[0]
        program.swapForThisWeek(week.workouts[2])
        try finishNextWorkout(of: program)
        program.stop()
        #expect(week.workouts.first?.persistentModelID == dayOne.persistentModelID)
        #expect(week.workouts.allSatisfy { $0.homeOrder == $0.order })
    }

    @Test("Swap for good: day 3's exercises move to day 1 with their sets and run now, and later weeks keep the swap",
          arguments: ["Full Body", "Big Three", "Power Full Body"])
    func doDayNowForGood(templateName: String) throws {
        let (container, template) = try makeTemplate(templateName)
        let program = try startProgram(template, in: container)
        let week = try #require(program.programWeeks.first)
        let (dayOne, dayThree) = (week.workouts[0], week.workouts[2])
        let oneRows = dayOne.workoutExercises.map(\.persistentModelID)
        let threeRows = dayThree.workoutExercises.map(\.persistentModelID)
        let before = week.workouts.map(Self.plan)

        let started = try #require(program.swapForGood(dayThree))
        try container.mainContext.save()

        #expect(started.persistentModelID == dayOne.persistentModelID)
        #expect(dayOne.workoutExercises.map(\.persistentModelID) == threeRows)
        #expect(dayThree.workoutExercises.map(\.persistentModelID) == oneRows)
        #expect(Self.plan(dayOne).sets == before[2].sets && Self.plan(dayThree).sets == before[0].sets)
        #expect(program.nextWorkout === dayOne)

        let control = try playWeekOne(templateName)
        for _ in 0..<3 { try finishNextWorkout(of: program) }
        let nextWeek = try #require(program.programWeeks.dropFirst().first).workouts.map(Self.plan)
        #expect(nextWeek.map(\.names) == [control.nextWeek[2].names, control.nextWeek[1].names, control.nextWeek[0].names])
        // PowerJack plans each day by its place in the week, so a day moved to Day 1 takes Day 1's lift roles.
        guard templateName != "Power Full Body" else { return }
        #expect(nextWeek.map(\.sets) == [control.nextWeek[2].sets, control.nextWeek[1].sets, control.nextWeek[0].sets],
                "The moved days progress as they would have on their old days")
    }

    private struct DayPlan {
        var names: [String]
        var sets: [[String]]
    }

    private static func plan(_ workout: Workout) -> DayPlan {
        DayPlan(
            names: workout.workoutExercises.compactMap(\.exercise?.exerciseName),
            sets: workout.workoutExercises.map { exercise in
                exercise.workingSets.map { "\($0.repsPlanned ?? -1)x\($0.weightTenthsPlannedPounds ?? -1)" }
            }
        )
    }

    /// Plays week one in order, logging every set at its target, and returns both weeks' plans.
    private func playWeekOne(_ templateName: String) throws -> (weekOne: [DayPlan], lifted: [DayPlan], nextWeek: [DayPlan]) {
        let (container, template) = try makeTemplate(templateName)
        let program = try startProgram(template, in: container)
        let week = try #require(program.programWeeks.first)
        let weekOne = week.workouts.map(Self.plan)
        var lifted: [DayPlan] = []
        for _ in week.workouts {
            lifted.append(try finishNextWorkout(of: program))
        }
        try container.mainContext.save()
        let nextWeek = try #require(program.programWeeks.dropFirst().first)
        return (weekOne, lifted, nextWeek.workouts.map(Self.plan))
    }

    // MARK: Helpers

    private func makeTemplate(_ name: String) throws -> (ModelContainer, TemplateProgram) {
        let container = try PowerJackSchema.makeModelContainer(inMemory: true)
        try ExerciseCatalog.seed(in: container.mainContext)
        try TemplateCatalog.seed(in: container.mainContext)
        let template = try #require(try container.mainContext.fetch(FetchDescriptor<TemplateProgram>()).first {
            $0.templateName == name
        })
        return (container, template)
    }

    private func startProgram(_ template: TemplateProgram, in container: ModelContainer, weeks: Int = 3) throws -> Program {
        let program = Program(programLengthWeeks: weeks, templateProgram: template)
        try container.mainContext.insertAndSave(program)
        program.start()
        return program
    }

    /// Starts the next workout, as Start Workout does.
    private func startNextWorkout(of program: Program) throws -> Workout {
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        workout.startAndCascade()
        try program.modelContext?.save()
        return workout
    }

    /// Logs every set still to do at its target, and rates the exercise.
    private func logSets(of workoutExercise: WorkoutExercise) throws {
        if workoutExercise.checkInPending {
            workoutExercise.resolveCheckIn(.continue)
        }
        for workoutSet in workoutExercise.workoutSets where workoutSet.status == .active {
            workoutSet.reps = workoutSet.repsPlanned ?? 8
            if workoutExercise.exercise?.repsOnly == false {
                workoutSet.weightTenthsPounds = workoutSet.weightTenthsPlannedPounds ?? 1000
            }
            workoutExercise.completeSet(workoutSet)
        }
        if workoutExercise.feedback == nil {
            workoutExercise.addFeedback(feedback: ExerciseFeedback(levelOfEffort: .challenge, levelOfPain: .none))
        }
    }

    /// Logs every set of the next workout at its target, rates each exercise, and finishes it.
    /// Returns the plan the workout had once started, which is what was lifted.
    @discardableResult
    private func finishNextWorkout(of program: Program) throws -> DayPlan {
        let workout = try startNextWorkout(of: program)
        let started = Self.plan(workout)
        for workoutExercise in workout.workoutExercises {
            try logSets(of: workoutExercise)
        }
        program.finishWorkout(workout)
        try program.modelContext?.save()
        return started
    }
}
