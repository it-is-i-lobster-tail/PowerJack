//
//  WatchActions.swift
//  PowerJack
//
//  What the watch's screens do to a workout. Each one changes the watch's copy right away and is
//  kept as a `WatchChange` for the iPhone, which referees it once they're together.
//

import Foundation
import SwiftData

@MainActor
struct WatchActions {
    let replica: WatchReplica
    /// Whether the watch can reach the iPhone right now.
    let together: Bool

    /// `adjustingForReturn` plans lifts back after a long gap for the time away, as Yes does on the iPhone.
    func start(_ workout: Workout, in program: Program, at date: Date = .now, adjustingForReturn: Bool = false) {
        guard workout.status == .planned && workout.locked else { return }
        LiftReturn.$adjusting.withValue(adjustingForReturn) {
            program.prepareToStart(workout, at: date)
        }
        workout.startAndCascade(at: date)
        replica.record(.startWorkout, at: RowPath(workout), together: together, date: date, adjustedForReturn: adjustingForReturn ? true : nil)
    }

    func log(_ entry: SetEntry, on workoutSet: WorkoutSet, of workoutExercise: WorkoutExercise, at date: Date = .now) {
        workoutExercise.log(entry, on: workoutSet, at: date)
        guard var log = workoutSet.log else { return }
        log.isCorrection = SetReceipt.wasLogged(workoutSet, before: date, in: workoutSet.modelContext)
        replica.record(.logSet(log), at: RowPath(workoutSet), together: together, date: date)
    }

    func edit(_ edit: WatchChange.ExerciseEdit, of exercise: WorkoutExercise, in program: Program) {
        guard let workout = exercise.workoutValue, let path = RowPath(exercise),
              edit.apply(to: exercise, in: workout, program: program)
        else { return }
        // Older iPhones can acknowledge this edit and still apply the other actions in the batch.
        replica.record(.enterSet(weightTenthsPounds: nil, reps: nil), at: path, together: together, exerciseEdit: edit)
    }

    func skipWarmups(of workoutExercise: WorkoutExercise) {
        workoutExercise.skipWarmups()
        replica.record(.skipWarmups, at: RowPath(workoutExercise), together: together)
    }

    func rate(_ workoutExercise: WorkoutExercise, feedback: ExerciseFeedback, topSet: RepsInReserve?) {
        // Already answered on the iPhone: its answer stands, so there's nothing to send.
        guard workoutExercise.answerFeedback(feedback, topSet: topSet) else { return }
        replica.record(.rateExercise(feedback.syncState, topSetRepsInReserve: topSet?.rawValue), at: RowPath(workoutExercise), together: together)
    }

    /// How long the lifter has been lifting, asked before a strength exercise's first max when nothing says.
    func chooseLevel(_ level: LiftingLevel, before workoutExercise: WorkoutExercise, defaults: UserDefaults = .standard) {
        let since = LiftingLevel.choose(level, defaults: defaults)
        replica.record(.enterSet(weightTenthsPounds: nil, reps: nil), at: RowPath(workoutExercise), together: together, liftingSince: since)
    }

    /// Confirms a strength exercise's max, or works up by feel (nil), which plans its sets again.
    func confirmMax(of workoutExercise: WorkoutExercise, pounds: Double?) {
        guard workoutExercise.needsLiftMaxConfirmation else { return }
        workoutExercise.confirmLiftMax(pounds: pounds)
        replica.record(.enterSet(weightTenthsPounds: nil, reps: nil), at: RowPath(workoutExercise), together: together, confirmedMax: .init(pounds: pounds))
    }

    func resolveCheckIn(of workoutExercise: WorkoutExercise, with decision: ManualCheckInDecision) {
        guard workoutExercise.checkInPending else { return }
        workoutExercise.resolveCheckIn(decision)
        replica.record(.resolveCheckIn(decision.rawValue), at: RowPath(workoutExercise), together: together)
    }

    /// Skips anything still unlogged, the first step of Finish Workout, so the exercises only
    /// partly logged can be rated before the workout finishes.
    func skipRemainingSets(of workout: Workout) {
        guard workout.status == .active else { return }
        workout.skipRemainingSets()
        replica.record(.skipRemainingSets, at: RowPath(workout), together: together)
    }

    /// Skips anything still unlogged, then moves the program on. Finishing a week plans the next one.
    func finish(_ workout: Workout, in program: Program) {
        let row = RowPath(workout)
        workout.skipRemainingSets()
        program.finishWorkout(workout)
        replica.record(.finishWorkout, at: row, together: together)
    }

    func skip(_ workout: Workout, in program: Program) {
        guard program.status == .active, workout.status == .active else { return }
        let row = RowPath(workout)
        program.skipWorkout(workout)
        replica.record(.finishWorkout, at: row, together: together, skippedWorkout: true)
    }

    /// Starts a timed set's Get Set and hold, which the iPhone shows too.
    func startHold(on workoutSet: WorkoutSet, at date: Date = .now) {
        guard workoutSet.startHold(at: date) else { return }
        replica.record(.enterSet(weightTenthsPounds: nil, reps: nil), at: RowPath(workoutSet), together: together, date: date, hold: .start)
    }

    /// Stop: cancels a Get Set, or logs the time held so far.
    func stopHold(on workoutSet: WorkoutSet, of workoutExercise: WorkoutExercise, at date: Date = .now) {
        if workoutSet.stopHold(at: date) {
            recordLog(of: workoutSet, at: date)
        } else {
            replica.record(.enterSet(weightTenthsPounds: nil, reps: nil), at: RowPath(workoutSet), together: together, date: date, hold: .cancel)
        }
    }

    /// Logs the full time once the hold is up.
    func finishHold(on workoutSet: WorkoutSet, at date: Date = .now) {
        guard let endsAt = workoutSet.holdClock?.endsAt, workoutSet.finishHold(at: date) else { return }
        recordLog(of: workoutSet, at: endsAt)
    }

    private func recordLog(of workoutSet: WorkoutSet, at date: Date) {
        guard var log = workoutSet.log else { return }
        log.isCorrection = false
        replica.record(.logSet(log), at: RowPath(workoutSet), together: together, date: date)
    }

    /// Enters what's dialed in on a set still to do, so the iPhone shows it before it's logged.
    /// Only what differs from what the set already shows is entered.
    func enter(_ entry: SetEntry, on workoutSet: WorkoutSet, of workoutExercise: WorkoutExercise) {
        guard workoutSet.status == .active, !workoutSet.locked else { return }
        let changes = entry.changes(from: workoutSet, repsOnly: workoutExercise.shownExercise?.repsOnly ?? false)
        guard changes.weightTenthsPounds != nil || changes.reps != nil || changes.band != nil else { return }
        workoutExercise.enter(weightTenthsPounds: changes.weightTenthsPounds, reps: changes.reps, bandID: changes.band, on: workoutSet)
        replica.recordEntry(weightTenthsPounds: changes.weightTenthsPounds, reps: changes.reps, band: changes.band, at: RowPath(workoutSet), together: together)
    }
}
