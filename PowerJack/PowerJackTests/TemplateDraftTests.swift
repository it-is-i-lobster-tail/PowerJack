//
//  TemplateDraftTests.swift
//  PowerJackTests
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct TemplateDraftTests {
    @Test("A template is a draft until it has a name, focus, workouts per week and exercises every day")
    func draftRule() {
        let row = makeExercise()
        let template = makeTemplate(exercise: row)
        #expect(!template.draft)
        #expect(template.displayName == "Pull Days")

        template.templateName = "  "
        #expect(template.draft)
        #expect(template.displayName == "(Draft) Untitled")
        template.templateName = "Pull Days"

        template.templateMuscleFocus = []
        #expect(template.draft)
        template.templateMuscleFocus = [.back]

        template.workoutsPerWeek = 0
        #expect(template.draft)
        template.workoutsPerWeek = 2

        // An empty day is exactly what used to leave a program with nothing to do.
        template.templateWorkouts[1].templateExercisesValue = []
        #expect(template.draft)
        #expect(template.displayName == "(Draft) Pull Days")
        template.templateWorkouts[1].addTemplateExercise(exercise: row)
        #expect(!template.draft)

        // More days than workouts is a draft too.
        template.workoutsPerWeek = 3
        #expect(template.draft)
    }

    @Test("An unfinished template still saves, as a draft, and the form agrees")
    func unfinishedTemplateSavesAsDraft() throws {
        let container = PowerJackSeed.makeInMemoryContainer()
        let context = container.mainContext

        var draft = TemplateProgramDraft()
        #expect(!draft.canSave, "An empty form has nothing to keep")

        draft.templateName = "Push"
        #expect(draft.canSave)
        #expect(draft.isDraft)

        let template = try #require(draft.makeTemplate())
        try context.insertAndSave(template)
        #expect(template.draft)
        #expect(template.workoutsPerWeek == 0)
        #expect(template.displayName == "(Draft) Push")

        // Reopening it keeps "workouts per week" unpicked rather than 0.
        #expect(TemplateProgramDraft(templateProgram: template).workoutsPerWeek == nil)
    }

    @Test("Editing saves an empty day, and finishing it clears the draft")
    func editingClearsDraftOnceComplete() throws {
        let container = PowerJackSeed.makeInMemoryContainer()
        let context = container.mainContext
        let row = makeExercise()
        context.insert(row)
        let template = makeTemplate(exercise: row)
        try context.insertAndSave(template)

        var draft = TemplateProgramDraft(templateProgram: template)
        draft.workoutsPerWeek = 3
        #expect(draft.isDraft)
        #expect(draft.apply(to: template))
        try context.save()
        #expect(template.workoutsPerWeek == 3)
        #expect(template.draft)

        _ = draft.templateWorkoutDraftsValue[2].addTemplateExerciseDraft(exercise: row)
        #expect(!draft.isDraft)
        #expect(draft.apply(to: template))
        try context.save()
        #expect(!template.draft)
        #expect(template.displayName == "Pull Days")
    }

    @Test("Exercise rows that lost their exercise don't count, so the template is a draft")
    func missingExercisesMakeADraft() throws {
        let container = PowerJackSeed.makeInMemoryContainer()
        let context = container.mainContext
        let row = makeExercise()
        context.insert(row)
        let template = makeTemplate(exercise: row)
        try context.insertAndSave(template)
        #expect(!template.draft)

        // Rows stay behind (nullify) but would build a program with no exercises.
        context.delete(row)
        try context.save()
        #expect(template.templateWorkouts.allSatisfy { $0.templateExercises.count == 1 })
        #expect(template.draft)
        #expect(!ProgramDraft(programLengthWeeks: 4, templateProgram: template).canSave)
    }

    @Test("A template saved without a name is called New")
    func unnamedTemplateIsCalledNew() throws {
        let container = PowerJackSeed.makeInMemoryContainer()
        let context = container.mainContext

        var draft = TemplateProgramDraft()
        draft.workoutsPerWeek = 3
        let template = try #require(try draft.insertNewTemplate(into: context))
        #expect(template.templateName == TemplateProgramDraft.defaultName)
        #expect(template.displayName == "(Draft) New")

        // Clearing the name while editing falls back to New too.
        var edit = TemplateProgramDraft(templateProgram: template)
        edit.templateName = "Legs"
        #expect(edit.apply(to: template))
        edit.templateName = "  "
        #expect(edit.apply(to: template))
        #expect(template.templateName == "New")
    }

    @Test("A new New template replaces the old one, but other names are kept")
    func newTemplateReplacesOldNew() throws {
        let container = PowerJackSeed.makeInMemoryContainer()
        let context = container.mainContext

        var unnamed = TemplateProgramDraft()
        unnamed.workoutsPerWeek = 2
        let first = try #require(try unnamed.insertNewTemplate(into: context))

        var named = TemplateProgramDraft()
        named.templateName = "Push"
        let push = try #require(try named.insertNewTemplate(into: context))

        let second = try #require(try unnamed.insertNewTemplate(into: context))

        let visible = try context.fetch(FetchDescriptor<TemplateProgram>(
            predicate: #Predicate { !$0.hiddenValue }
        ))
        #expect(Set(visible.map(\.persistentModelID)) == [push.persistentModelID, second.persistentModelID])
        #expect(first.modelContext == nil || first.hiddenValue)

        // A second Push is the user's own name, so the first one stays.
        _ = try named.insertNewTemplate(into: context)
        let pushes = try context.fetch(FetchDescriptor<TemplateProgram>(
            predicate: #Predicate { $0.templateName == "Push" }
        ))
        #expect(pushes.count == 2)
    }

    @Test("Draft templates can't start a program")
    func draftTemplateCantStartProgram() {
        let template = makeTemplate(exercise: makeExercise())
        template.templateWorkouts[0].templateExercisesValue = []

        let draft = ProgramDraft(programLengthWeeks: 4, templateProgram: template)
        #expect(!draft.canSave)
        #expect(draft.makeProgram() == nil)
    }

    @Test("Copying a day fills an empty day with the same exercises in the same order")
    func copyDayIntoEmptyDay() {
        let row = makeExercise()
        let curl = Exercise(exerciseName: "Curl", exerciseEquipment: .dumbbell, primaryMuscleFocus: .biceps)
        var draft = TemplateProgramDraft()
        draft.workoutsPerWeek = 3
        draft.templateWorkoutDraftsValue[0].addTemplateExerciseDraft(exercise: row)
        draft.templateWorkoutDraftsValue[0].addTemplateExerciseDraft(exercise: curl)

        draft.copyTemplateWorkout(from: 0, to: 2, replacing: true)

        let source = draft.templateWorkoutDraftsValue[0].templateExerciseDrafts
        let copied = draft.templateWorkoutDraftsValue[2].templateExerciseDrafts
        #expect(copied.map(\.exercise.exerciseName) == ["Row", "Curl"])
        #expect(copied.map(\.order) == [0, 1])
        #expect(source.count == 2, "The day copied from keeps its exercises")
        // Copies are their own rows, so editing one day leaves the other alone.
        #expect(Set(copied.map(\.id)).isDisjoint(with: source.map(\.id)))
        #expect(draft.templateWorkoutDraftsValue[1].templateExerciseDrafts.isEmpty)
    }

    @Test("Copying onto a day with exercises replaces them or adds to the end")
    func copyDayOntoFilledDay() {
        let row = makeExercise()
        let curl = Exercise(exerciseName: "Curl", exerciseEquipment: .dumbbell, primaryMuscleFocus: .biceps)
        var draft = TemplateProgramDraft()
        draft.workoutsPerWeek = 2
        draft.templateWorkoutDraftsValue[0].addTemplateExerciseDraft(exercise: row)
        draft.templateWorkoutDraftsValue[1].addTemplateExerciseDraft(exercise: curl)

        var added = draft
        added.copyTemplateWorkout(from: 0, to: 1, replacing: false)
        let addedDay = added.templateWorkoutDraftsValue[1].templateExerciseDrafts
        #expect(addedDay.map(\.exercise.exerciseName) == ["Curl", "Row"])
        #expect(addedDay.map(\.order) == [0, 1])

        draft.copyTemplateWorkout(from: 0, to: 1, replacing: true)
        #expect(draft.templateWorkoutDraftsValue[1].templateExerciseDrafts.map(\.exercise.exerciseName) == ["Row"])
    }

    @Test("Copying a day keeps its supersets, each under an ID of its own")
    func copyDayKeepsSupersets() throws {
        let row = makeExercise()
        let curl = Exercise(exerciseName: "Curl", exerciseEquipment: .dumbbell, primaryMuscleFocus: .biceps)
        let press = Exercise(exerciseName: "Press", exerciseEquipment: .dumbbell, primaryMuscleFocus: .shoulders)
        var draft = TemplateProgramDraft()
        draft.workoutsPerWeek = 2
        var day = draft.templateWorkoutDraftsValue[0]
        for exercise in [row, curl, press] {
            day.addTemplateExerciseDraft(exercise: exercise)
        }
        day.startSuperset(with: day.blocks[0])
        day.add(day.blocks[1], to: day.supersets[0])
        draft.templateWorkoutDraftsValue[0] = day

        draft.copyTemplateWorkout(from: 0, to: 1, replacing: true)
        let copied = draft.templateWorkoutDraftsValue[1]
        #expect(copied.blocks.map { $0.exercises.map(\.exercise.exerciseName) } == [["Row", "Curl"], ["Press"]])
        let sourceID = try #require(day.templateExerciseDrafts[0].supersetID)
        #expect(copied.templateExerciseDrafts[0].supersetID != sourceID)

        // Added to the end again, the second copy is a superset of its own.
        draft.copyTemplateWorkout(from: 0, to: 1, replacing: false)
        #expect(draft.templateWorkoutDraftsValue[1].supersets.count == 2)
    }

    @Test("Copying a day onto itself or a missing day changes nothing")
    func copyDayIgnoresBadDays() {
        var draft = TemplateProgramDraft()
        draft.workoutsPerWeek = 2
        draft.templateWorkoutDraftsValue[0].addTemplateExerciseDraft(exercise: makeExercise())

        draft.copyTemplateWorkout(from: 0, to: 0, replacing: false)
        draft.copyTemplateWorkout(from: 0, to: 9, replacing: false)
        draft.copyTemplateWorkout(from: -1, to: 1, replacing: true)

        #expect(draft.templateWorkoutDraftsValue[0].templateExerciseDrafts.count == 1)
        #expect(draft.templateWorkoutDraftsValue[1].templateExerciseDrafts.isEmpty)
    }

    @Test("Swapping two days trades their exercises exactly as written, supersets and all")
    func swapDays() throws {
        let row = makeExercise()
        let curl = Exercise(exerciseName: "Curl", exerciseEquipment: .dumbbell, primaryMuscleFocus: .biceps)
        let press = Exercise(exerciseName: "Press", exerciseEquipment: .dumbbell, primaryMuscleFocus: .shoulders)
        var draft = TemplateProgramDraft()
        draft.workoutsPerWeek = 4
        var day = draft.templateWorkoutDraftsValue[0]
        for exercise in [row, curl, press] {
            day.addTemplateExerciseDraft(exercise: exercise)
        }
        day.startSuperset(with: day.blocks[0])
        day.add(day.blocks[1], to: day.supersets[0])
        draft.templateWorkoutDraftsValue[0] = day
        draft.templateWorkoutDraftsValue[3].addTemplateExerciseDraft(exercise: press)
        let original = draft
        let dayOne = draft.templateWorkoutDraftsValue[0]
        let dayFour = draft.templateWorkoutDraftsValue[3]

        draft.swapTemplateWorkouts(0, 3)

        let movedToFour = draft.templateWorkoutDraftsValue[3]
        #expect(movedToFour.templateExerciseDrafts == dayOne.templateExerciseDrafts, "Same drafts, same ids, same order")
        #expect(movedToFour.blocks.map { $0.exercises.map(\.exercise.exerciseName) } == [["Row", "Curl"], ["Press"]])
        let supersetID = try #require(dayOne.templateExerciseDrafts[0].supersetID)
        #expect(movedToFour.templateExerciseDrafts[0].supersetID == supersetID)
        #expect(draft.templateWorkoutDraftsValue[0].templateExerciseDrafts == dayFour.templateExerciseDrafts)
        // Each day keeps its own place.
        #expect(draft.templateWorkoutDraftsValue[0].id == dayOne.id && draft.templateWorkoutDraftsValue[0].order == 0)
        #expect(movedToFour.id == dayFour.id && movedToFour.order == 3 && movedToFour.enabled)
        #expect(draft.templateWorkoutDraftsValue[1].templateExerciseDrafts.isEmpty)

        // Swapping again puts them back.
        draft.swapTemplateWorkouts(3, 0)
        for (after, before) in zip(draft.templateWorkoutDraftsValue, original.templateWorkoutDraftsValue) {
            #expect(after.id == before.id)
            #expect(after.templateExerciseDrafts == before.templateExerciseDrafts)
        }
    }

    @Test("Swapping a day with itself or a missing day changes nothing")
    func swapDaysIgnoresBadDays() {
        var draft = TemplateProgramDraft()
        draft.workoutsPerWeek = 2
        draft.templateWorkoutDraftsValue[0].addTemplateExerciseDraft(exercise: makeExercise())
        let before = draft.templateWorkoutDraftsValue.map(\.templateExerciseDrafts)

        draft.swapTemplateWorkouts(0, 0)
        draft.swapTemplateWorkouts(0, 9)
        draft.swapTemplateWorkouts(-1, 1)

        #expect(draft.templateWorkoutDraftsValue.map(\.templateExerciseDrafts) == before)
    }

    private func makeExercise() -> Exercise {
        Exercise(exerciseName: "Row", exerciseEquipment: .cable, primaryMuscleFocus: .back)
    }

    private func makeTemplate(exercise: Exercise) -> TemplateProgram {
        let template = TemplateProgram(
            templateName: "Pull Days",
            workoutsPerWeek: 2,
            templateMuscleFocus: [.back]
        )
        for _ in 0..<2 {
            template.addTemplateWorkout().addTemplateExercise(exercise: exercise)
        }
        return template
    }
}
