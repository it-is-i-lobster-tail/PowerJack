//
//  BuilderStyle.swift
//  PowerJack
//
//  How the lifter built their own days, read so Fill the Rest builds the empty days the same way:
//  as many exercises, as much compound work, the same fatigue mix and kind of equipment, and their
//  own lifts again or close variants of them. The rules still win over all of it.
//

import Foundation

struct BuilderStyle: Hashable, Sendable {
    /// Share of the lifter's exercises that work more than one joint.
    let compoundShare: Double
    /// Share on free weights rather than machines and cables.
    let freeWeightShare: Double
    /// Share at each fatigue level.
    let fatigueShare: [FatigueLevel: Double]
    /// The average across their days, rounded.
    let exercisesPerDay: Int
    let usesSupersets: Bool
    /// Their own lifts, once each.
    let lifts: [BuilderExercise]

    /// Nil when the days hold none of `exercises`.
    init?(days: [TemplatePlan.Day], exercises: [String: BuilderExercise]) {
        let resolved = days.map { $0.exerciseIDs.compactMap { exercises[$0] } }.filter { !$0.isEmpty }
        let all = resolved.flatMap { $0 }
        guard !all.isEmpty else { return nil }
        let count = Double(all.count)
        compoundShare = Double(all.count(where: \.isCompound)) / count
        freeWeightShare = Double(all.count(where: \.isFreeWeight)) / count
        fatigueShare = Dictionary(grouping: all, by: \.fatigue).mapValues { Double($0.count) / count }
        exercisesPerDay = Int((count / Double(resolved.count)).rounded())
        usesSupersets = days.contains { !$0.supersets.isEmpty }
        var seen = Set<String>()
        lifts = all.filter { seen.insert($0.id).inserted }
    }

    /// Mostly free weights leans to them, mostly machines and cables to those, else a mix.
    var lean: TemplateRequest.Lean {
        if freeWeightShare >= 2.0 / 3 { return .freeWeights }
        if freeWeightShare <= 1.0 / 3 { return .machines }
        return .mix
    }

    /// Added to a candidate's rank. The lifter's own lift outranks a close variant, which outranks
    /// the lean and focus; compound share and fatigue mix break the rest.
    func score(_ exercise: BuilderExercise) -> Double {
        var score = 0.0
        if lifts.contains(where: { $0.id == exercise.id }) {
            score += 4
        } else if lifts.contains(where: { exercise.isVariant(of: $0) }) {
            score += 2.5
        }
        score += 2 * (exercise.isCompound ? compoundShare : 1 - compoundShare)
        score += fatigueShare[exercise.fatigue, default: 0]
        return score
    }
}
