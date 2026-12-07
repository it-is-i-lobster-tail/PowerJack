//
//  TemplateProgramDraft.swift
//  PowerJack
//
//  Created by trogdor on 7/19/26.
//

import Foundation
import SwiftData
import SwiftUI

struct TemplateProgramDraft {
    static let maximumNameLength = 50
    static let minimumWorkoutsPerWeek = 2
    static let maximumWorkoutsPerWeek = 6
    static let maximumFocusMuscles = 4
    /// Saved in place of an empty name, so an unnamed template still has one.
    static let defaultName = "New"

    var templateName: String
    var workoutsPerWeekValue: Int?
    var templateMuscleFocusValue: [Muscle]
    var templateWorkoutDraftsValue: [TemplateWorkoutDraft]
    var templateType: TemplateType

    /// A new template takes `templateType`, the section it was created in.
    init(
        templateProgram: TemplateProgram? = nil,
        templateType: TemplateType = .hypertrophy
    ) {
        self.templateName = templateProgram?.templateName ?? ""
        self.templateType = templateProgram?.templateType ?? templateType
        // Drafts store 0 when no count was picked yet.
        self.workoutsPerWeekValue = templateProgram.flatMap { $0.workoutsPerWeek > 0 ? $0.workoutsPerWeek : nil }
        self.templateMuscleFocusValue = templateProgram?.templateMuscleFocus ?? []
        self.templateWorkoutDraftsValue = []
        
        if let templateWorkouts = templateProgram?.templateWorkouts {
            for templateWorkout in templateWorkouts {
                addTemplateWorkoutDraft(
                    enabled: false,
                    templateExercises: templateWorkout.templateExercises
                )
            }
        }
    
        if templateWorkoutDraftsValue.count < TemplateProgramDraft.maximumWorkoutsPerWeek {
            let delta = TemplateProgramDraft.maximumWorkoutsPerWeek - templateWorkoutDraftsValue.count
            for _ in 0..<delta {
                addTemplateWorkoutDraft(enabled: false)
            }
        }
        if let workoutsPerWeekValue {
            updateWorkoutsPerWeek(newValue: workoutsPerWeekValue)
        }
    }

    /// Unfinished templates still save, as drafts. Only an empty form has nothing to keep.
    var canSave: Bool {
        trimmedName.count <= Self.maximumNameLength && hasContent
    }

    /// Matches `TemplateProgram.draft` for the template this would save.
    var isDraft: Bool {
        TemplateProgram.isDraft(
            name: savedName,
            muscleFocus: templateMuscleFocus,
            workoutsPerWeek: workoutsPerWeek ?? 0,
            exerciseCounts: templateWorkoutDrafts.map(\.templateExerciseDrafts.count)
        )
    }

    private var hasContent: Bool {
        !trimmedName.isEmpty ||
        !templateMuscleFocus.isEmpty ||
        workoutsPerWeek != nil
    }

    private var trimmedName: String {
        templateName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var savedName: String {
        trimmedName.isEmpty ? Self.defaultName : trimmedName
    }
    
    func makeTemplate() -> TemplateProgram? {
        guard canSave else { return nil }

        let newTemplateProgram = TemplateProgram(
            templateName: savedName,
            workoutsPerWeek: workoutsPerWeek ?? 0,
            templateMuscleFocus: templateMuscleFocus,
            templateType: templateType
        )

        for templateWorkoutDraft in templateWorkoutDrafts {
            let newTemplateWorkout = newTemplateProgram.addTemplateWorkout()
            for templateExerciseDraft in templateWorkoutDraft.templateExerciseDrafts {
                newTemplateWorkout.addTemplateExercise(
                    exercise: templateExerciseDraft.exercise,
                    supersetID: templateExerciseDraft.supersetID
                ).cardioPlan = templateExerciseDraft.cardio
            }
        }
        return newTemplateProgram
    }
    
    /// Inserts and saves a new template. A new "New" replaces the old one, so unnamed
    /// templates don't pile up.
    func insertNewTemplate(into context: ModelContext) throws -> TemplateProgram? {
        guard let newTemplateProgram = makeTemplate() else { return nil }

        if newTemplateProgram.templateName == Self.defaultName {
            let name = Self.defaultName
            let replaced = try context.fetch(FetchDescriptor<TemplateProgram>(
                predicate: #Predicate { $0.templateName == name && !$0.hiddenValue }
            ))
            for templateProgram in replaced where templateProgram.catalogID == nil {
                templateProgram.delete()
            }
        }

        try context.insertAndSave(newTemplateProgram)
        return newTemplateProgram
    }

    @discardableResult
    func apply(to templateProgram: TemplateProgram) -> Bool {
        guard canSave else { return false }

        templateProgram.templateName = savedName
        templateProgram.workoutsPerWeek = workoutsPerWeek ?? 0
        templateProgram.templateMuscleFocus = templateMuscleFocus
        templateProgram.templateType = templateType
        // Rebuild the workouts only when their exercises changed, so renaming stays cheap.
        guard workoutLayout != Self.workoutLayout(of: templateProgram) else { return true }
        templateProgram.clearAllTemplateWorkoutsValue()

        for templateWorkoutDraft in templateWorkoutDrafts {
            let newTemplateWorkout = templateProgram.addTemplateWorkout()
            for templateExerciseDraft in templateWorkoutDraft.templateExerciseDrafts {
                newTemplateWorkout.addTemplateExercise(
                    exercise: templateExerciseDraft.exercise,
                    supersetID: templateExerciseDraft.supersetID
                ).cardioPlan = templateExerciseDraft.cardio
            }
        }

        return true
    }
}

//
// Workout Layout
//
extension TemplateProgramDraft {
    private struct LayoutEntry: Equatable {
        let exerciseID: PersistentIdentifier
        let supersetID: UUID?
        let cardio: CardioPlan?
    }

    /// The exercises in each enabled workout, in order, and the supersets they're stacked in.
    private var workoutLayout: [[LayoutEntry]] {
        templateWorkoutDrafts.map { workout in
            workout.templateExerciseDrafts.map {
                LayoutEntry(exerciseID: $0.exercise.persistentModelID, supersetID: $0.supersetID, cardio: $0.cardio)
            }
        }
    }

    private static func workoutLayout(of templateProgram: TemplateProgram) -> [[LayoutEntry]] {
        templateProgram.templateWorkouts.map { workout in
            workout.templateExercises.compactMap { templateExercise in
                templateExercise.exercise.map {
                    LayoutEntry(exerciseID: $0.persistentModelID, supersetID: templateExercise.supersetID, cardio: templateExercise.cardioPlan)
                }
            }
        }
    }
}

//
// Public Accessors
//
extension TemplateProgramDraft {
    var templateWorkoutDrafts: [TemplateWorkoutDraft] {
        templateWorkoutDraftsValue.filter(\.enabled).sorted { $0.order < $1.order }
    }

    var templateMuscleFocus: [Muscle] {
        get {
            templateMuscleFocusValue.sorted {
                $0.rawValue.localizedCaseInsensitiveCompare($1.rawValue) == .orderedAscending
            }
        }
        set {
            guard newValue.count <= Self.maximumFocusMuscles else { return }
            templateMuscleFocusValue = newValue
        }
    }
    
    var workoutsPerWeek: Int? {
        get {
            workoutsPerWeekValue
        }
        
        set {
            guard let value = newValue else {
                workoutsPerWeekValue = nil
                return
            }

            // A travel plan's Edit Days can have one day; the forms offer two or more.
            guard (
                TemplateRequest.minimumWorkoutsPerWeek...Self.maximumWorkoutsPerWeek
            ).contains(value) else {
                return
            }

            updateWorkoutsPerWeek(newValue: value)
            workoutsPerWeekValue = value
        }
    }
}

//
// Mutations
//
extension TemplateProgramDraft {

    /// Copies one day's exercises onto another day. Days are indexes into `templateWorkoutDraftsValue`.
    mutating func copyTemplateWorkout(from source: Int, to destination: Int, replacing: Bool) {
        guard source != destination,
              templateWorkoutDraftsValue.indices.contains(source),
              templateWorkoutDraftsValue.indices.contains(destination)
        else {
            return
        }

        let sourceWorkout = templateWorkoutDraftsValue[source]
        templateWorkoutDraftsValue[destination].copyTemplateExercises(
            from: sourceWorkout,
            replacing: replacing
        )
    }

    /// Trades two days' exercises exactly as written: order, supersets, cardio runs and all.
    /// Each day keeps its own place, so swapping the same two again puts them back.
    mutating func swapTemplateWorkouts(_ first: Int, _ second: Int) {
        guard first != second,
              templateWorkoutDraftsValue.indices.contains(first),
              templateWorkoutDraftsValue.indices.contains(second)
        else {
            return
        }

        let firstExercises = templateWorkoutDraftsValue[first].templateExerciseDraftsValue
        templateWorkoutDraftsValue[first].templateExerciseDraftsValue = templateWorkoutDraftsValue[second].templateExerciseDraftsValue
        templateWorkoutDraftsValue[second].templateExerciseDraftsValue = firstExercises
    }

    private mutating func updateWorkoutsPerWeek(newValue: Int) {
        for index in templateWorkoutDraftsValue.indices {
            templateWorkoutDraftsValue[index].enabled = templateWorkoutDraftsValue[index].order < newValue
        }
    }

    @discardableResult
    private mutating func addTemplateWorkoutDraft(
        enabled: Bool,
        templateExercises: [TemplateExercise]? = nil
    ) -> TemplateWorkoutDraft {
        let newTemplateWorkoutDraft = TemplateWorkoutDraft(
            enabled: enabled,
            order: templateWorkoutDraftsValue.count,
            templateExercises: templateExercises
        )
        templateWorkoutDraftsValue.append(newTemplateWorkoutDraft)
        return newTemplateWorkoutDraft
    }
}
