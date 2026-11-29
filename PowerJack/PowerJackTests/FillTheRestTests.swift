//
//  FillTheRestTests.swift
//  PowerJackTests
//
//  Fill the Rest from the template form: when its row shows, the choices it starts with, and the
//  flow from the row to the review and back, where Save keeps the built days and the lifter's edits.
//

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import PowerJack

@MainActor
@Suite(.serialized)
struct FillTheRestTests {
    private let container: ModelContainer

    init() throws {
        container = PowerJackSeed.makeInMemoryContainer()
        try ExerciseCatalog.seed(in: container.mainContext)
        UserDefaults.standard.removeObject(forKey: TemplateType.selectionKey)
        UserDefaults.standard.removeObject(forKey: EquipmentChoice.storageKey)
    }

    private func exercise(_ catalogID: String) throws -> Exercise {
        let id = catalogID
        return try #require(try container.mainContext.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.catalogID == id })).first)
    }

    /// Days 1 and 3 of four built, 2 and 4 empty.
    private func partlyBuilt() throws -> TemplateProgram {
        let template = TemplateProgram(templateName: "Mine", workoutsPerWeek: 4, templateMuscleFocus: [.chest, .back])
        let days = [["barbell-back-squat", "barbell-bench-press", "barbell-row"], [], ["leg-press", "lat-pulldown", "dumbbell-lateral-raise"], []]
        for ids in days {
            let workout = template.addTemplateWorkout()
            for id in ids { workout.addTemplateExercise(exercise: try exercise(id)) }
        }
        try container.mainContext.insertAndSave(template)
        return template
    }

    private func layout(_ template: TemplateProgram) -> [[String]] {
        template.templateWorkouts.map { $0.templateExercises.compactMap { $0.exercise?.catalogID ?? $0.exercise?.exerciseName } }
    }

    // MARK: - The row

    @Test("The row shows once the template has days per week, a day with exercises and an empty one")
    func whenOffered() throws {
        var draft = TemplateProgramDraft(templateType: .strength)
        #expect(!FillTheRest.isOffered(for: draft))
        draft.workoutsPerWeek = 3
        #expect(!FillTheRest.isOffered(for: draft), "every day empty")
        draft.templateWorkoutDraftsValue[0].addTemplateExerciseDraft(exercise: try exercise("barbell-back-squat"))
        #expect(FillTheRest.isOffered(for: draft))
        for day in 1..<3 { draft.templateWorkoutDraftsValue[day].addTemplateExerciseDraft(exercise: try exercise("barbell-bench-press")) }
        #expect(!FillTheRest.isOffered(for: draft), "every day built")
        // A fourth day is empty, and a day beyond the week doesn't count.
        draft.workoutsPerWeek = 4
        #expect(FillTheRest.isOffered(for: draft))
        draft.workoutsPerWeek = 3
        #expect(!FillTheRest.isOffered(for: draft))
    }

    @Test("The request keeps the template's type, days and focus, pins its built days, and takes their style")
    func request() throws {
        let fill = FillTheRest(template: TemplateProgramDraft(templateProgram: try partlyBuilt()))
        #expect(fill.emptyDays == [1, 3])
        #expect(fill.pinnedDays.keys.sorted() == [0, 2])
        #expect(fill.pinnedDays[0]?.exerciseIDs == ["barbell-back-squat", "barbell-bench-press", "barbell-row"])

        let choices = fill.choices(equipment: EquipmentChoice())
        #expect(choices.type == .hypertrophy)
        #expect(choices.workoutsPerWeek == 4)
        #expect(choices.focus == [.back, .chest])
        // Five of six on free weights, and no supersets.
        #expect(choices.lean == .freeWeights)
        #expect(!choices.supersets)
    }

    @Test("A machine and cable template with supersets leans to machines and pairs small lifts")
    func inferredDefaults() throws {
        var draft = TemplateProgramDraft(templateType: .hypertrophy)
        draft.workoutsPerWeek = 3
        let superset = UUID()
        draft.templateWorkoutDraftsValue[0].addTemplateExerciseDraft(exercise: try exercise("leg-press"))
        draft.templateWorkoutDraftsValue[0].addTemplateExerciseDraft(exercise: try exercise("cable-lateral-raise"), supersetID: superset)
        draft.templateWorkoutDraftsValue[0].addTemplateExerciseDraft(exercise: try exercise("cable-triceps-pushdown"), supersetID: superset)
        let choices = FillTheRest(template: draft).choices(equipment: EquipmentChoice())
        #expect(choices.lean == .machines)
        #expect(choices.supersets)
    }

    @Test("Filling copies only the empty days and leaves the lifter's as they were")
    func fillingKeepsOwnDays() throws {
        let template = TemplateProgramDraft(templateProgram: try partlyBuilt())
        let fill = FillTheRest(template: template)
        var reviewed = template
        for day in 0..<4 { reviewed.templateWorkoutDraftsValue[day].addTemplateExerciseDraft(exercise: try exercise("dumbbell-curl")) }

        let filled = fill.filling(from: reviewed)
        let days = filled.templateWorkoutDrafts.map { $0.templateExerciseDrafts.map(\.exercise.catalogID) }
        #expect(days[0] == template.templateWorkoutDrafts[0].templateExerciseDrafts.map(\.exercise.catalogID))
        #expect(days[1] == ["dumbbell-curl"])
        #expect(days[2] == template.templateWorkoutDrafts[2].templateExerciseDrafts.map(\.exercise.catalogID))
        #expect(days[3] == ["dumbbell-curl"])
    }

    // MARK: - The flow

    private func editScreen(_ template: TemplateProgram) async throws -> HostedView {
        try await HostedView(NavigationStack { TemplateProgramDetailView(templateProgram: template) }.modelContainer(container).environment(\.templateModel, MissingTemplateModel()))
    }

    @Test("Fill the Rest, Build, then Save fills only the empty days of the same template")
    func fillAndSave() async throws {
        let template = try partlyBuilt()
        let before = layout(template)
        let screen = try await editScreen(template)
        defer { screen.close() }

        let row = try #require(screen.label(startingWith: "Fill the Rest"), "\(screen.labels)")
        await screen.tap(row, settleFor: .milliseconds(800))
        #expect(await screen.waitUntil { screen.contains("Build") }, "\(screen.labels)")
        #expect(screen.contains("Build the empty days around yours"), "\(screen.labels)")

        #expect(await screen.tap("Build", settleFor: .milliseconds(800)), "\(screen.labels)")
        #expect(await screen.waitUntil { screen.contains("Save Template") }, "\(screen.labels)")
        // Nothing is stored while reviewing.
        #expect(layout(template) == before)

        await screen.tap("Save Template", settleFor: .milliseconds(800))
        #expect(await screen.waitUntil { !screen.contains("Save Template") && screen.label(startingWith: "Build Workouts") != nil },
                "\(screen.labels)")
        let after = layout(template)
        #expect(try container.mainContext.fetch(FetchDescriptor<TemplateProgram>()).count == 1)
        #expect(after[0] == before[0] && after[2] == before[2], "\(after)")
        #expect(after[1].count >= TemplateRules.minimumExercises && after[3].count >= TemplateRules.minimumExercises, "\(after)")
        // With every day built, the row goes.
        #expect(screen.label(startingWith: "Fill the Rest") == nil, "\(screen.labels)")
    }

    @Test("An edit to the lifter's own day on the review is kept by Save")
    func ownDayEditKept() async throws {
        let template = try partlyBuilt()
        let before = layout(template)
        let screen = try await editScreen(template)
        defer { screen.close() }

        let row = try #require(screen.label(startingWith: "Fill the Rest"), "\(screen.labels)")
        await screen.tap(row, settleFor: .milliseconds(800))
        #expect(await screen.tap("Build", settleFor: .milliseconds(800)), "\(screen.labels)")
        #expect(await screen.waitUntil { screen.contains("Save Template") }, "\(screen.labels)")

        // The review opens on day 2, the first it built, so switch to day 1 and add to it.
        #expect(await screen.selectSegment("Day 1"), "\(screen.labels)")
        #expect(await screen.tap("Add", settleFor: .milliseconds(800)), "\(screen.labels)")
        // The picker's rows read "Name, Equipment, |, Muscle", unlike the day's own rows.
        let squat = try #require(screen.label(startingWith: "Barbell Box Squat,"), "\(screen.labels)")
        await screen.tap(squat, settleFor: .milliseconds(800))
        #expect(await screen.waitUntil { !screen.contains("Close") }, "\(screen.labels)")

        await screen.tap("Save Template", settleFor: .milliseconds(800))
        #expect(await screen.waitUntil { !screen.contains("Save Template") }, "\(screen.labels)")
        let after = layout(template)
        #expect(after[0] == before[0] + ["barbell-box-squat"], "\(after)")
        #expect(after[2] == before[2], "\(after)")
        #expect(after[1].count >= TemplateRules.minimumExercises && after[3].count >= TemplateRules.minimumExercises, "\(after)")
    }

    @Test("Going back from the review and the form changes nothing")
    func goBackChangesNothing() async throws {
        let template = try partlyBuilt()
        let before = layout(template)
        let screen = try await editScreen(template)
        defer { screen.close() }

        let row = try #require(screen.label(startingWith: "Fill the Rest"), "\(screen.labels)")
        await screen.tap(row, settleFor: .milliseconds(800))
        #expect(await screen.tap("Build", settleFor: .milliseconds(800)), "\(screen.labels)")
        #expect(await screen.waitUntil { screen.contains("Save Template") }, "\(screen.labels)")

        #expect(await screen.goBack())
        #expect(await screen.waitUntil { screen.contains("Build") && !screen.contains("Save Template") }, "\(screen.labels)")
        #expect(!screen.contains("Discard These Changes?"))
        #expect(await screen.goBack())
        #expect(await screen.waitUntil { screen.label(startingWith: "Fill the Rest") != nil }, "\(screen.labels)")
        #expect(layout(template) == before)
        #expect(!container.mainContext.hasChanges)
    }
}
