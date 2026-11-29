//
//  FillTheRest.swift
//  PowerJack
//
//  Build for Me on a template the lifter has partly built. Every day that has exercises stays
//  exactly as it is; only the empty days are built, in the style of the lifter's own.
//

import Foundation

struct FillTheRest {
    /// The template as the form holds it.
    let template: TemplateProgramDraft

    /// Offered once the template has workouts per week, and among those days at least one with
    /// exercises and one without.
    static func isOffered(for draft: TemplateProgramDraft) -> Bool {
        guard draft.workoutsPerWeek != nil else { return false }
        let counts = draft.templateWorkoutDrafts.map(\.templateExerciseDrafts.count)
        return counts.contains { $0 > 0 } && counts.contains(0)
    }

    var workoutsPerWeek: Int { template.templateWorkoutDrafts.count }

    /// The lifter's days, by index, as the builder reads them. A superset of three or more reads as
    /// neighboring pairs.
    var pinnedDays: [Int: TemplatePlan.Day] {
        var pinned: [Int: TemplatePlan.Day] = [:]
        for (index, workout) in template.templateWorkoutDrafts.enumerated() where !workout.templateExerciseDrafts.isEmpty {
            let exercises = workout.templateExerciseDrafts
            var day = TemplatePlan.Day(exerciseIDs: exercises.map { StrengthLifts.key(for: $0.exercise) })
            for (first, second) in zip(exercises, exercises.dropFirst())
            where first.supersetID != nil && first.supersetID == second.supersetID {
                day.supersets.append(.init(first: StrengthLifts.key(for: first.exercise), second: StrengthLifts.key(for: second.exercise)))
            }
            pinned[index] = day
        }
        return pinned
    }

    var emptyDays: [Int] {
        template.templateWorkoutDrafts.indices.filter { template.templateWorkoutDrafts[$0].templateExerciseDrafts.isEmpty }
    }

    /// The form's starting choices: type and days fixed from the template, focus from it, and the
    /// lean and supersets the lifter's own days use.
    func choices(equipment: EquipmentChoice) -> BuildForMeChoices {
        var choices = BuildForMeChoices(type: template.templateType)
        choices.workoutsPerWeek = workoutsPerWeek
        choices.focus = template.templateMuscleFocus
        choices.equipment = equipment
        if let style {
            choices.lean = style.lean
            choices.supersets = style.usesSupersets
        }
        return choices
    }

    /// How the lifter's days are built.
    var style: BuilderStyle? {
        let exercises = template.templateWorkoutDrafts.flatMap(\.templateExerciseDrafts).map { BuilderExercise($0.exercise) }
        let byID = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return BuilderStyle(days: Array(pinnedDays.values), exercises: byID)
    }

    /// The template with the plan's days in its empty ones, and the lifter's days untouched.
    func review(_ plan: TemplatePlan, request: TemplateRequest, exercises: [Exercise]) -> TemplateProgramDraft {
        filling(from: plan.makeDraft(for: request, exercises: exercises))
    }

    /// The template with only its empty days taken from `built`. The builder never touches the
    /// lifter's days; only the lifter can, on the review.
    func filling(from built: TemplateProgramDraft) -> TemplateProgramDraft {
        var filled = template
        for day in emptyDays {
            guard let source = built.templateWorkoutDraftsValue.first(where: { $0.order == day }),
                  let index = filled.templateWorkoutDraftsValue.firstIndex(where: { $0.order == day }) else { continue }
            filled.templateWorkoutDraftsValue[index].copyTemplateExercises(from: source, replacing: true)
        }
        return filled
    }
}
