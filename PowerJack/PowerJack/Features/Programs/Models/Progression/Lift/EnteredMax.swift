//
//  EnteredMax.swift
//  PowerJack
//
//  A one-rep max the lifter sets: on the confirm sheet, or later from the lift history sheet after a typo or
//  a session with a coach. It's the lift's max until a strength session started after it moves it
//  (see `LiftMax`), and every weight not yet lifted is planned from it again right away.
//

import Foundation
import SwiftData

extension Exercise {
    /// Sets the lifter's own max, plans the weights not yet lifted from it, and saves.
    func changeMax(to pounds: Double, in modelContext: ModelContext) {
        enterMax(pounds: pounds)
        let rows = (workoutExercisesValue ?? []).filter { row in
            guard
                row.substitute == nil, !row.isFinished, !row.hasLoggedSets,
                let workout = row.workoutValue, workout.status == .planned || workout.status == .active,
                let program = row.programWeek?.programValue, !program.isTravel, !program.isFromSnapshot,
                program.status == .active || program.status == .planned
            else { return false }
            return true
        }
        // Like a rules update, lifts the lifter changed by hand stay as they are.
        WorkoutExercise.$keepingHandChanges.withValue(true) {
            for row in rows where !row.keepsHandChanges {
                if row.liftKind == .strength {
                    row.planStrength(fromMax: pounds)
                } else if row.takesStartingWeights,
                          row.progressionNote == StartingWeights.estimatedNote || row.progressionNote == StartingWeights.feelNote {
                    row.suggestStartingWeights()
                }
            }
        }
        modelContext.saveTraced("entered max")
    }
}

extension WorkoutExercise {
    /// Plans a strength lift with nothing logged from `pounds`, at its place in the block. Today's lift, in a
    /// workout already going, gets the new weights on its sets.
    func planStrength(fromMax pounds: Double) {
        guard liftKind == .strength, !hasLoggedSets, !isFinished, let exercise, let program = programWeek?.programValue else { return }
        let day = LiftPlanner.position(of: programWeek, in: program)
        let plan = LiftPlanner.strengthPlan(maxPounds: pounds, at: day, exercise: exercise)
        setConfirmedLiftPlan(maxPounds: pounds, code: day.deload ? LiftCode.strengthDeload : LiftCode.strength, note: plan.note)
        if status == .planned {
            replacePlannedWarmups(plan.warmups)
            replacePlannedWorkingSets(plan.working)
        } else {
            for (workoutSet, set) in zip(warmupSets, plan.warmups) { workoutSet.confirmWeight(set.weightTenthsPounds) }
            for (workoutSet, set) in zip(workingSets, plan.working) { workoutSet.confirmWeight(set.weightTenthsPounds) }
            originalWorkingVolumeValue = prescribedVolume
        }
    }
}
