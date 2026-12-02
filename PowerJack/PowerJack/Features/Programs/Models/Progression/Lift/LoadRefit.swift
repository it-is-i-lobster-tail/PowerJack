//
//  LoadRefit.swift
//  PowerJack
//
//  Changing an equipment's loads in My Gym (Even Steps and its step, or Only These Weights) moves the
//  weights already planned from a max onto the new loads, so no planned weight is one the lifter can't load:
//  strength lifts are planned again from the max they were planned from, and hypertrophy lifts with
//  suggested starting weights are suggested again. Started, finished and skipped workouts, and lifts
//  changed by hand, stay as they are.
//

import Foundation
import SwiftData
import OSLog

extension LiftPlanner {
    /// Plans a planned strength lift's weights again from its max, on its equipment's loads as they are now.
    static func refitLoads(_ workoutExercise: WorkoutExercise) {
        guard
            workoutExercise.status == .planned,
            !workoutExercise.keepsHandChanges,
            let max = workoutExercise.liftMaxPounds,
            let exercise = workoutExercise.exercise,
            let program = workoutExercise.programWeek?.programValue
        else { return }
        let plan = strengthPlan(maxPounds: max, at: position(of: workoutExercise.programWeek, in: program), exercise: exercise)
        let weights = { (sets: [WorkoutSet]) in sets.map(\.weightTenthsPlannedPounds) }
        guard weights(workoutExercise.warmupSets) != plan.warmups.map(\.weightTenthsPounds)
            || weights(workoutExercise.workingSets) != plan.working.map(\.weightTenthsPounds)
        else { return }
        workoutExercise.replacePlannedWarmups(plan.warmups)
        workoutExercise.replacePlannedWorkingSets(plan.working)
    }
}

extension Program {
    /// Moves the weights planned from a max in running and not yet started programs onto the equipment loads
    /// as they are now, and saves.
    static func refitPlannedLoads(in modelContext: ModelContext) {
        let programs: [Program]
        do {
            programs = try modelContext.fetch(FetchDescriptor<Program>())
        } catch {
            Logger.program.error("Could not fetch programs to refit loads: \(error.localizedDescription)")
            return
        }
        let rows = programs
            .filter { !$0.isTravel && !$0.isFromSnapshot && ($0.status == .active || $0.status == .planned) }
            .flatMap(\.programWeeks)
            .flatMap(\.workouts)
            .filter { $0.status == .planned }
            .flatMap(\.liftExercises)
            .filter { $0.status == .planned }
        guard !rows.isEmpty else { return }
        WorkoutExercise.$keepingHandChanges.withValue(true) {
            for row in rows where !row.keepsHandChanges {
                if row.liftKind == .strength {
                    LiftPlanner.refitLoads(row)
                } else if row.takesStartingWeights, row.progressionNote == StartingWeights.estimatedNote {
                    row.suggestStartingWeights()
                }
            }
        }
        guard modelContext.hasChanges else { return }
        modelContext.saveTraced("load refit")
    }
}
