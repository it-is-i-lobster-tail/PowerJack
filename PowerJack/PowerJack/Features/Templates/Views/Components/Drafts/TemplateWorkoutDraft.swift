//
//  TemplateWorkoutDraft.swift
//  PowerJack
//
//  Created by trogdor on 7/19/26.
//

import Foundation
import SwiftUI

struct TemplateWorkoutDraft: Identifiable {
    let id: UUID
    var enabled: Bool
    let orderValue: Int
    var templateExerciseDraftsValue: [TemplateExerciseDraft]

    init(
        id: UUID = UUID(),
        enabled: Bool,
        order: Int,
        templateExercises: [TemplateExercise]?
    ) {
        self.id = id
        self.enabled = enabled
        self.orderValue = order
        self.templateExerciseDraftsValue = []
        
        if let templateExercises {
            for templateExercise in templateExercises {
                guard let exercise = templateExercise.exercise else { continue }
                addTemplateExerciseDraft(
                    exercise: exercise,
                    supersetID: templateExercise.supersetID,
                    cardio: templateExercise.cardioPlan
                )
            }
        }
    }
}

//
// Public Accessors
//
extension TemplateWorkoutDraft {
    var order: Int {
        get { orderValue }
    }

    var templateExerciseDrafts: [TemplateExerciseDraft] { templateExerciseDraftsValue.sorted { $0.order < $1.order} }

    /// The exercises in order, with each superset's exercises in one block.
    var blocks: [TemplateExerciseBlock] {
        var blocks: [TemplateExerciseBlock] = []
        for draft in templateExerciseDrafts {
            if let supersetID = draft.supersetID, blocks.last?.exercises.last?.supersetID == supersetID {
                blocks[blocks.count - 1].exercises.append(draft)
            } else {
                blocks.append(TemplateExerciseBlock(exercises: [draft]))
            }
        }
        return blocks
    }

    /// Each superset gets a letter by its place in the day: A for the first, then B, and so on. New ones stop at E,
    /// but older days with more keep their letters.
    static let supersetLetters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)

    var supersets: [TemplateExerciseBlock] { blocks.filter(\.isSuperset) }

    func supersetIndex(for block: TemplateExerciseBlock) -> Int {
        supersets.firstIndex { $0.id == block.id } ?? 0
    }

    func supersetLetter(for block: TemplateExerciseBlock) -> String {
        Self.supersetLetters[min(supersetIndex(for: block), Self.supersetLetters.count - 1)]
    }

    /// A day has at most five supersets, A to E.
    var canStartSuperset: Bool { supersets.count < SupersetStyle.maxPerWorkout }
}

//
// Mutations
//
extension TemplateWorkoutDraft {
//    func contains(_ exercise: Exercise) -> Bool {
//        templateExerciseDraftsValue.contains { draft in
//            guard let existingExercise = draft.exercise else { return false }
//            return existingExercise === exercise
//        }
//    }

    @discardableResult
    mutating func addTemplateExerciseDraft(exercise: Exercise, supersetID: UUID? = nil, cardio: CardioPlan? = nil) -> TemplateExerciseDraft? {
        // guard !contains(exercise) else { return nil }

        let newTemplateExerciseDraft = TemplateExerciseDraft(
            order: templateExerciseDraftsValue.count,
            exercise: exercise,
            // A cardio step stands alone.
            supersetID: exercise.isCardio ? nil : supersetID,
            cardio: cardio
        )
        templateExerciseDraftsValue.append(newTemplateExerciseDraft)
        return newTemplateExerciseDraft
    }

    /// Adds another workout's exercises in their order. Replacing clears this workout first.
    mutating func copyTemplateExercises(from source: TemplateWorkoutDraft, replacing: Bool) {
        if replacing {
            templateExerciseDraftsValue = []
        }

        // A copied superset stays a superset, under a new ID so it never joins one already on this day.
        var copiedSupersetIDs: [UUID: UUID] = [:]
        for templateExerciseDraft in source.templateExerciseDrafts {
            let supersetID = templateExerciseDraft.supersetID.map { sourceID in
                if let copiedID = copiedSupersetIDs[sourceID] { return copiedID }
                let copiedID = UUID()
                copiedSupersetIDs[sourceID] = copiedID
                return copiedID
            }
            addTemplateExerciseDraft(exercise: templateExerciseDraft.exercise, supersetID: supersetID, cardio: templateExerciseDraft.cardio)
        }
    }

    mutating func removeTemplateExercises(at offsets: IndexSet) {
        var ordered = templateExerciseDrafts
        let supersetIDs = Set(offsets.compactMap { ordered.indices.contains($0) ? ordered[$0].supersetID : nil })
        ordered.remove(atOffsets: offsets)
        Self.endSupersetsLeftAlone(supersetIDs, in: &ordered)
        reorder(&ordered)
        templateExerciseDraftsValue = ordered
    }

    mutating func moveTemplateExercises(from source: IndexSet, to destination: Int) {
        var ordered = templateExerciseDrafts

        guard destination >= 0, destination <= ordered.count else { return }
        guard source.allSatisfy({ ordered.indices.contains($0) }) else { return }

        ordered.move(fromOffsets: source, toOffset: destination)
        reorder(&ordered)
        templateExerciseDraftsValue = ordered
    }

    /// Moves whole blocks, so a superset's exercises stay together.
    mutating func moveBlocks(from source: IndexSet, to destination: Int) {
        var blocks = blocks

        guard destination >= 0, destination <= blocks.count else { return }
        guard source.allSatisfy({ blocks.indices.contains($0) }) else { return }

        blocks.move(fromOffsets: source, toOffset: destination)
        var ordered = blocks.flatMap(\.exercises)
        reorder(&ordered)
        templateExerciseDraftsValue = ordered
    }

    /// Turns an exercise on its own into a new superset, ready for others to join.
    mutating func startSuperset(with block: TemplateExerciseBlock) {
        guard !block.isSuperset, canStartSuperset else { return }
        let supersetID = UUID()
        let ids = Set(block.exercises.map(\.id))
        for index in templateExerciseDraftsValue.indices where ids.contains(templateExerciseDraftsValue[index].id) {
            templateExerciseDraftsValue[index].supersetID = supersetID
        }
    }

    /// Moves an exercise on its own to the end of `superset` and joins it.
    mutating func add(_ block: TemplateExerciseBlock, to superset: TemplateExerciseBlock) {
        guard
            !block.isSuperset,
            let supersetID = superset.exercises[0].supersetID,
            let last = superset.exercises.last
        else {
            return
        }

        var ordered = templateExerciseDrafts
        var joining = block.exercises[0]
        ordered.removeAll { $0.id == joining.id }
        guard let lastIndex = ordered.firstIndex(where: { $0.id == last.id }) else { return }

        joining.supersetID = supersetID
        ordered.insert(joining, at: lastIndex + 1)
        reorder(&ordered)
        templateExerciseDraftsValue = ordered
    }

    /// The superset's exercises in order, or nil once none are left.
    func superset(_ supersetID: UUID) -> TemplateExerciseBlock? {
        blocks.first { $0.exercises[0].supersetID == supersetID }
    }

    /// Reorders the exercises inside one superset. The rest of the day stays put.
    mutating func moveExercises(inSuperset supersetID: UUID, from source: IndexSet, to destination: Int) {
        guard let superset = superset(supersetID) else { return }
        var members = superset.exercises

        guard destination >= 0, destination <= members.count else { return }
        guard source.allSatisfy({ members.indices.contains($0) }) else { return }

        members.move(fromOffsets: source, toOffset: destination)
        var ordered = templateExerciseDrafts
        guard let start = ordered.firstIndex(where: { $0.supersetID == supersetID }) else { return }
        ordered.replaceSubrange(start..<(start + members.count), with: members)
        reorder(&ordered)
        templateExerciseDraftsValue = ordered
    }

    /// Takes one exercise out of its superset and puts it on its own just below what's left.
    mutating func removeFromSuperset(_ exerciseID: UUID) {
        var ordered = templateExerciseDrafts
        guard
            let index = ordered.firstIndex(where: { $0.id == exerciseID }),
            let supersetID = ordered[index].supersetID
        else {
            return
        }

        var leaving = ordered.remove(at: index)
        leaving.supersetID = nil
        let lastIndex = ordered.lastIndex { $0.supersetID == supersetID }
        ordered.insert(leaving, at: lastIndex.map { $0 + 1 } ?? index)
        Self.endSupersetsLeftAlone([supersetID], in: &ordered)
        reorder(&ordered)
        templateExerciseDraftsValue = ordered
    }

    /// A superset that a removal leaves with one exercise ends, so that exercise reads the same in the
    /// builder, the workout and the export. One just started with Superset waits for others instead.
    private static func endSupersetsLeftAlone(_ supersetIDs: Set<UUID>, in drafts: inout [TemplateExerciseDraft]) {
        for supersetID in supersetIDs {
            let members = drafts.indices.filter { drafts[$0].supersetID == supersetID }
            if members.count == 1 {
                drafts[members[0]].supersetID = nil
            }
        }
    }

    /// Swaps one exercise for another in the same spot, in its superset if it's in one.
    /// The swap gets a new ID, so a running day treats it as a new exercise with its own sets.
    /// Changes what a cardio step runs.
    mutating func setCardio(_ exerciseID: UUID, to plan: CardioPlan) {
        guard let index = templateExerciseDraftsValue.firstIndex(where: { $0.id == exerciseID }),
              templateExerciseDraftsValue[index].exercise.isCardio else { return }
        templateExerciseDraftsValue[index].cardio = plan
    }

    mutating func changeExercise(_ exerciseID: UUID, to exercise: Exercise) {
        guard
            let index = templateExerciseDraftsValue.firstIndex(where: { $0.id == exerciseID }),
            templateExerciseDraftsValue[index].exercise !== exercise
        else {
            return
        }
        let current = templateExerciseDraftsValue[index]
        templateExerciseDraftsValue[index] = TemplateExerciseDraft(
            order: current.order,
            exercise: exercise,
            supersetID: current.supersetID
        )
    }

    /// Splits a superset back into exercises on their own.
    mutating func unstack(_ block: TemplateExerciseBlock) {
        let ids = Set(block.exercises.map(\.id))
        for index in templateExerciseDraftsValue.indices where ids.contains(templateExerciseDraftsValue[index].id) {
            templateExerciseDraftsValue[index].supersetID = nil
        }
    }

    private func reorder(_ drafts: inout [TemplateExerciseDraft]) {
        for index in drafts.indices {
            drafts[index].order = index
        }
    }
}
