//
//  PhoneReferee.swift
//  PowerJack
//
//  The iPhone's side of the direct link with the watch. It applies what the watch did, refereeing
//  any set both devices logged, and answers with its program, which the watch then follows.
//

import Foundation
import OSLog
import SwiftData

@MainActor
final class PhoneReferee {
    private static let appliedKey = "sync.appliedWatchChanges"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The last change applied from each watch install.
    private(set) var applied: [String: Int] {
        get { defaults.dictionary(forKey: Self.appliedKey) as? [String: Int] ?? [:] }
        set { defaults.set(newValue, forKey: Self.appliedKey) }
    }

    /// The program to send the watch.
    func snapshot(in context: ModelContext) throws -> ProgramSnapshot {
        try ProgramSnapshot.make(in: context, applied: applied)
    }

    /// Applies every change not applied yet, in order, tidies up, and answers with the program.
    /// `tidiesUp` false leaves the tidy-up to the caller, which can run it less often.
    func receive(_ changes: [WatchChange], in context: ModelContext, tidiesUp: Bool = true) throws -> ProgramSnapshot {
        // The iPhone's own edits are saved first, so undoing a failed save below never takes them with it.
        if context.hasChanges { try context.save() }
        if try DeletedProgram.apply(in: context) { try context.save() }
        var applied = self.applied
        let programs = try context.fetch(FetchDescriptor<Program>())
        for change in changes.sorted(by: { $0.id < $1.id }) {
            let install = change.install.uuidString
            guard change.id > applied[install, default: 0] else {
                TraceLog.record(.watch, "Skipped watch change \(change.id): already applied")
                continue
            }
            // A program the iPhone doesn't have is never mistaken for the running one.
            let program = change.row.program.map { id in programs.first { $0.syncID == id } } ?? programs.active
            if program.map({ change.apply(to: $0, in: context, defaults: defaults) }) != true {
                // Counted as applied all the same, so one the iPhone can't place never holds up the rest.
                Logger.sync.warning("Couldn't find the row a watch change names")
                TraceLog.record(.watch, "Couldn't place watch change \(change.id) (\(change.action.traceName)), counted as applied")
            }
            applied[install] = change.id
        }
        do {
            try context.save()
        } catch {
            // Half-applied changes would be applied again on top of themselves when the watch resends.
            context.rollback()
            throw error
        }
        self.applied = applied
        if tidiesUp { try SyncTidyUp.run(in: context, trigger: "watch changes", scope: .recent) }
        return try snapshot(in: context)
    }
}

extension WatchChange {
    /// Does on the iPhone what the watch did, the same way the watch's screens did it.
    /// - Returns: false when the iPhone has no row where the change names one.
    func apply(to program: Program, in context: ModelContext, defaults: UserDefaults = .standard) -> Bool {
        if let liftingSince {
            // A choice already made on the iPhone stands.
            LiftingLevel.chooseFromWatch(since: liftingSince, defaults: defaults)
            return true
        }
        if let confirmedMax {
            guard let workoutExercise = program.workoutExercise(at: row) else { return false }
            // Answered on the iPhone first, or sets logged there: that stands.
            workoutExercise.confirmLiftMax(pounds: confirmedMax.pounds)
            return true
        }
        if let hold {
            guard let workoutSet = program.workoutSet(at: row) else { return false }
            switch hold {
            case .start: workoutSet.startHold(at: date)
            case .cancel: workoutSet.cancelHold()
            }
            return true
        }
        if let exerciseEdit {
            guard let exercise = program.workoutExercise(at: row), let workout = exercise.workoutValue else { return false }
            return exerciseEdit.apply(to: exercise, in: workout, program: program)
        }
        switch action {
        case .startWorkout:
            guard let workout = program.workout(at: row) else { return false }
            if workout.status == .planned && workout.locked {
                // Planned as the watch planned it: at its start time, and for the gap when the lifter said yes there.
                LiftReturn.$adjusting.withValue(adjustedForReturn == true) {
                    program.prepareToStart(workout, at: date)
                }
                workout.startAndCascade(at: date, on: SyncDevice.watch)
            }
        case .logSet(let log):
            guard
                let workoutSet = program.workoutSet(at: row) ?? restoreRemovedSet(for: log, in: program),
                let workoutExercise = workoutSet.workoutExerciseValue
            else { return false }
            referee(log, on: workoutSet, of: workoutExercise, in: context)
        case .skipWarmups:
            guard let workoutExercise = program.workoutExercise(at: row) else { return false }
            if !workoutExercise.locked { workoutExercise.skipWarmups() }
        case .rateExercise(let feedback, let topSetRepsInReserve):
            guard let workoutExercise = program.workoutExercise(at: row) else { return false }
            // Feedback already answered on the iPhone stands.
            let topSet = topSetRepsInReserve.flatMap(RepsInReserve.init(rawValue:))
            workoutExercise.answerFeedback(ExerciseFeedback(snapshot: feedback), topSet: topSet)
        case .resolveCheckIn(let decisionName):
            guard let workoutExercise = program.workoutExercise(at: row) else { return false }
            if workoutExercise.checkInPending, let decision = ManualCheckInDecision(rawValue: decisionName) {
                workoutExercise.resolveCheckIn(decision)
            }
        case .finishWorkout:
            guard let workout = program.workout(at: row) else { return false }
            if workout.status == .active {
                if skippedWorkout == true {
                    program.skipWorkout(workout)
                } else {
                    workout.skipRemainingSets()
                    program.finishWorkout(workout)
                }
            }
        case .skipRemainingSets:
            guard let workout = program.workout(at: row) else { return false }
            if workout.status == .active { workout.skipRemainingSets() }
        case .enterSet(let weightTenthsPounds, let reps):
            guard let workoutSet = program.workoutSet(at: row), let workoutExercise = workoutSet.workoutExerciseValue else { return false }
            workoutExercise.enter(weightTenthsPounds: weightTenthsPounds, reps: reps, bandID: enteredBand, on: workoutSet)
        }
        return true
    }

    /// The iPhone removed the set while the lifter was logging it on the watch. What the lifter did
    /// stands, so the set comes back, with the watch's sync ID so both devices name the same row.
    private func restoreRemovedSet(for log: SetLog, in program: Program) -> WorkoutSet? {
        guard
            log.reps != nil,
            let workoutExercise = program.workoutExercise(at: row),
            let type = row.setType.flatMap(SetType.init(rawValue:)),
            let workoutSet = workoutExercise.addSet(type: type)
        else { return nil }
        if let id = row.set { workoutSet.syncIDValue = id }
        TraceLog.record(.watch, "Brought back removed set \(TraceLog.id(workoutSet.syncID)) for a watch log")
        return workoutSet
    }

    /// A set the iPhone hasn't logged takes the watch's log. One both logged keeps the referee's
    /// winner, stamped after both logs, so the receipts (latest log wins) agree with it later.
    private func referee(_ log: SetLog, on workoutSet: WorkoutSet, of workoutExercise: WorkoutExercise, in context: ModelContext) {
        guard var iPhoneLog = workoutSet.log else {
            guard let reps = log.reps else { return }
            // The iPhone skipped the set while the lifter was logging it on the watch, say with Skip
            // Warmups. What the lifter did stands, so the set opens again to take the log.
            let reopens = workoutSet.status == .skipped && !workoutExercise.locked
            if reopens { workoutSet.unskip() }
            workoutExercise.log(weightTenthsPounds: log.weightTenthsPounds, reps: reps, bandID: log.bandID, on: workoutSet, at: log.completedAt, device: SyncDevice.watch)
            if workoutSet.status != .complete {
                if reopens { workoutSet.skip() }
                // The iPhone finished the workout first. The set keeps the watch's log all the same,
                // without opening the workout again, so the lift isn't lost.
                if workoutSet.takeLateLog(log) {
                    context.insert(SetReceipt(for: workoutSet, device: SyncDevice.watch))
                    TraceLog.record(.watch, "Kept watch log on closed set \(TraceLog.id(workoutSet.syncID))")
                } else {
                    Logger.sync.warning("Couldn't place a set logged on the watch: the iPhone had already closed it")
                }
            }
            return
        }
        iPhoneLog.isCorrection = SetReceipt.wasLogged(workoutSet, before: iPhoneLog.completedAt, in: context)
        guard !iPhoneLog.holdsSameValues(as: log) else { return }

        let winner = SetReferee.winner(iPhone: iPhoneLog, watch: log, together: together)
        let stamp = max(iPhoneLog.completedAt, log.completedAt).addingTimeInterval(0.001)
        workoutSet.restamp(winner == .watch ? log : iPhoneLog, at: stamp)
        context.insert(SetReceipt(for: workoutSet, device: winner == .watch ? SyncDevice.watch : SyncDevice.iPhone))
        Logger.sync.info("Both devices logged a set; the \(winner == .watch ? "watch" : "iPhone", privacy: .public)'s log stands")
        TraceLog.record(.watch, "Both devices logged set \(TraceLog.id(workoutSet.syncID)): the \(winner == .watch ? "watch" : "iPhone")'s log stands")
    }
}

extension WatchChange.Action {
    /// The kind of change, like "logSet", without its values, for the trace.
    var traceName: String {
        String(String(describing: self).prefix { $0 != "(" })
    }
}
