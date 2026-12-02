//
//  Program+ResetProgression.swift
//  PowerJack
//
//  Reset Progression: plans this week's workouts that haven't started again, with the program's
//  current progression rules. A rules update does the same on its own after an app update.
//

import Foundation
import SwiftData
import OSLog

extension Program {
    /// The week the next workout is in.
    var currentWeek: ProgramWeek? {
        nextWorkout.flatMap(programWeek(containing:))
    }

    /// This week's workouts that haven't started. Started, finished and skipped ones are never changed.
    private var workoutsToReplan: [Workout] {
        currentWeek?.workouts.filter { $0.status == .planned } ?? []
    }

    var canResetProgression: Bool {
        guard let week = currentWeek, !workoutsToReplan.isEmpty else { return false }
        return templateType.weekPlanner.canReplan(week, in: self)
    }

    /// Writes new sets, reps and weights on this week's workouts that haven't started, replacing any edits.
    /// Each day keeps its exercises.
    func resetProgression() {
        guard canResetProgression, let week = currentWeek else {
            Logger.program.warning("This Program has no workouts to reset this week.")
            TraceLog.record(.workout, "Reset Progression refused for \(traceDescription): nothing to reset")
            return
        }
        TraceLog.record(.workout, "Reset Progression of \(traceDescription), \(templateType.rawValue): week \(week.order + 1), \(workoutsToReplan.count) workouts")
        templateType.weekPlanner.replan(workoutsToReplan, of: week, in: self)
    }
}

// MARK: Rules update

extension Program {
    var rulesVersion: Int { rulesVersionValue ?? 1 }

    /// A running or not yet started program whose planned workouts were written with older rules.
    /// Travel plans and the watch's copies are left alone.
    var needsRulesUpdate: Bool {
        !isTravel && !isFromSnapshot
            && (status == .active || status == .planned)
            && rulesVersion < ProgressionRulesVersion.current
    }

    /// Plans this week's workouts that haven't started again with the current rules. Started, finished and
    /// skipped workouts, logged sets and exercises the user changed by hand stay as they are. Later weeks
    /// aren't written yet, so they get the new rules when they are.
    func updateToCurrentRules() {
        guard needsRulesUpdate else { return }
        defer { rulesVersionValue = ProgressionRulesVersion.current }
        let week = status == .planned
            ? programWeeks.first
            : ownNextWorkout.flatMap(programWeek(containing:))
        guard let week else { return }
        let workouts = week.workouts.filter { $0.status == .planned }
        let planner = templateType.weekPlanner
        guard !workouts.isEmpty, planner.canReplan(week, in: self) else { return }
        TraceLog.record(.workout, "Rules update \(rulesVersion) → \(ProgressionRulesVersion.current) of \(traceDescription), \(templateType.rawValue): week \(week.order + 1), \(workouts.count) workouts")
        WorkoutExercise.$keepingHandChanges.withValue(true) {
            planner.replan(workouts, of: week, in: self)
        }
    }

    /// Brings every program in `modelContext` that needs it to the current rules, and saves.
    static func updateAllToCurrentRules(in modelContext: ModelContext) {
        let programs: [Program]
        do {
            programs = try modelContext.fetch(FetchDescriptor<Program>())
        } catch {
            Logger.program.error("Could not fetch programs for a rules update: \(error.localizedDescription)")
            return
        }
        let behind = programs.filter(\.needsRulesUpdate)
        guard !behind.isEmpty else { return }
        for program in behind { program.updateToCurrentRules() }
        modelContext.saveTraced("rules update")
    }
}

extension Workout {
    /// Pairs each exercise with the same exercise of `source`, the same day of an earlier week: the first
    /// with the first, the second with the second. Exercises `source` doesn't have are left out.
    func slotPairs(with source: Workout) -> [(WorkoutExercise, WorkoutExercise)] {
        var unmatched = source.liftExercises
        return liftExercises.compactMap { workoutExercise in
            guard
                let exercise = workoutExercise.exercise,
                let index = unmatched.firstIndex(where: { $0.exercise === exercise })
            else { return nil }
            return (workoutExercise, unmatched.remove(at: index))
        }
    }
}
