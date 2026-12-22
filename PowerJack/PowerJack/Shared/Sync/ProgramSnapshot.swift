//
//  ProgramSnapshot.swift
//  PowerJack
//
//  The iPhone's running program as it sends it straight to the watch, so a watch that never synced
//  through iCloud can still train at the gym. When they're together the iPhone referees, so the
//  watch makes its copy match this, once the iPhone has every change the watch made.
//

import Foundation
import OSLog
import SwiftData

struct ProgramSnapshot: Codable, Equatable {
    /// The running program, or nil when none runs on the iPhone.
    var program: ProgramState?
    /// The iPhone's other programs, so the watch stops its copy of one the iPhone stopped.
    var notRunning: [UUID]
    /// Every exercise the running program uses.
    var exercises: [ExerciseState]
    /// The latest lift records, so the watch plans strength weeks from them too.
    var strengthLog: StrengthLogState?
    /// The last change from each watch install that the iPhone applied (see `WatchChange.id`).
    var applied: [String: Int]
    /// Every band, so a watch that never synced through iCloud shows and dials band sets.
    /// Optional, so a watch on an older version still reads the rest.
    var bands: [BandState]? = nil
    /// The travel plan the lifter trains on while `program` is paused for a trip. A watch on an older
    /// version leaves it out and shows the break.
    var travel: ProgramState? = nil
    /// When the iPhone made it. Copies can arrive out of order (an answer, a message, the watch's
    /// context, the workout session), so the watch skips one older than what it already applied.
    /// Optional, so a program from an older iPhone still reads.
    var madeAt: Date? = nil
    /// When no program runs, the one the lifter trained on last, so the watch's copy ends with the
    /// iPhone's last values. Only a copy the watch already has takes it.
    var ended: ProgramState? = nil
    /// The earliest lifting the iPhone knows of, so the watch knows how long the lifter has been lifting
    /// without asking when the iPhone wouldn't. Optional, so a watch on an older version reads the rest.
    var firstLifted: Date? = nil
    var deletedPrograms: [DeletedProgram]? = nil
    /// Sent while a workout is waiting to start, the only time the watch needs it.
    var breakHistory: BreakHistory? = nil
}

extension ProgramSnapshot {
    /// The same program, whenever each was made.
    func matches(_ other: ProgramSnapshot?) -> Bool {
        guard var other else { return false }
        other.madeAt = madeAt
        return self == other
    }
}

//
// The iPhone's side
//
extension ProgramSnapshot {
    /// Gives rows saved before sync IDs existed their own first, so the watch can match everything sent.
    static func make(in context: ModelContext, applied: [String: Int]) throws -> ProgramSnapshot {
        let programs = try context.fetch(FetchDescriptor<Program>())
        let running = programs.active
        let travel = running?.activeTravelProgram()
        let ended = running == nil ? try lastTrained(in: context) : nil
        running?.assignSyncIDs()
        travel?.assignSyncIDs()
        if context.hasChanges { try context.save() }

        var exercises: [String: ExerciseState] = [:]
        for workout in [running, travel, ended].compactMap({ $0 }).flatMap(\.programWeeks).flatMap(\.workouts) {
            let used = workout.workoutExercises.compactMap(\.exercise)
                + workout.workoutExercises.compactMap(\.substitute)
                + (workout.nextWeekLayout ?? []).compactMap(\.exercise)
            for exercise in used {
                if let state = exercise.syncState { exercises[state.key] = state }
            }
        }

        return ProgramSnapshot(
            program: running?.syncState,
            notRunning: programs.compactMap(\.syncID).filter { $0 != running?.syncID && $0 != travel?.syncID },
            exercises: exercises.values.sorted { $0.key < $1.key },
            strengthLog: try StrengthLog.latest(in: context)?.syncState,
            applied: applied,
            bands: try context.fetch(FetchDescriptor<Band>()).map(\.syncState),
            travel: travel?.syncState,
            madeAt: .now,
            ended: ended?.syncState,
            firstLifted: LiftingLevel.firstLifted(in: context),
            deletedPrograms: try DeletedProgram.saved(in: context),
            breakHistory: running.flatMap { program in
                guard program.nextWorkout?.status == .planned else { return nil }
                return BreakHistory(for: travel ?? program)
            }
        )
    }

    /// The program with the latest log, once it has ended.
    private static func lastTrained(in context: ModelContext) throws -> Program? {
        guard
            let workoutSet = try WorkoutSet.lastLogged(in: context),
            let program = workoutSet.workoutExerciseValue?.workoutValue?.programWeekValue?.programValue,
            program.status != .active, program.syncID != nil
        else { return nil }
        return program
    }
}

//
// The watch's side
//
extension ProgramSnapshot {
    /// Makes the watch's copy of the running program match the iPhone's, then saves.
    /// Rows the iPhone no longer has go, unless they hold a logged set.
    func apply(to context: ModelContext) throws {
        try DeletedProgram.apply(deletedPrograms ?? [], in: context)
        let deletions = try DeletedProgram.saved(in: context)
        let deletedIDs = Set(deletions.map(\.id))
        let deletedWeeks = Set(deletions.flatMap(\.weekIDs))
        applyBands(in: context)
        let exercises = try applyExercises(in: context)
        let programs = try context.fetch(FetchDescriptor<Program>())

        for program in programs where program.syncID.map(notRunning.contains) == true {
            program.stopForReferee()
        }

        if let state = program, !deletedIDs.contains(state.syncID) {
            let local = Self.match(state, among: programs) ?? {
                let copy = Program(snapshot: state)
                context.insert(copy)
                return copy
            }()
            if travel == nil, let breakHistory { local.watchHistory = breakHistory }
            local.apply(state)
            applyWeeks(state.weeks, to: local, exercises: exercises, in: context)
            // The iPhone referees, so its program, and the travel plan it trains on, are the ones running.
            for other in programs where other !== local && other.syncID != state.syncID && other.syncID != travel?.syncID {
                other.stopForReferee()
            }
        }
        if let ended, !deletedIDs.contains(ended.syncID), let local = programs.first(where: { $0.syncID == ended.syncID && $0.status != .active }) {
            local.apply(ended)
            applyWeeks(ended.weeks, to: local, exercises: exercises, in: context)
        }
        if let travel, !deletedIDs.contains(travel.syncID) {
            let local = Self.match(travel, among: programs) ?? {
                let copy = Program(snapshot: travel)
                context.insert(copy)
                return copy
            }()
            local.apply(travel)
            if let breakHistory { local.watchHistory = breakHistory }
            applyWeeks(travel.weeks, to: local, exercises: exercises, in: context)
        }

        try removeUnusedOwnCopies(in: context)

        if let strengthLog, strengthLog.sessionID.map(deletedWeeks.contains) != true,
           try (StrengthLog.latest(in: context)?.date ?? .distantPast) < strengthLog.date {
            context.insert(StrengthLog(snapshot: strengthLog))
            do {
                try StrengthLog.rotate(in: context)
            } catch {
                Logger.sync.error("Could not rotate the strength log: \(error.localizedDescription)")
            }
        }
        try context.save()
        Logger.sync.debug("Applied the iPhone's program")
    }

    /// The watch's row for the program: the iPhone's own (from iCloud) before a copy, else the only
    /// running program saved before sync IDs, which takes the iPhone's ID.
    private static func match(_ state: ProgramState, among programs: [Program]) -> Program? {
        let same = programs.filter { $0.syncID == state.syncID }
        if let program = same.first(where: { !$0.isFromSnapshot }) ?? same.first { return program }
        let unnumbered = programs.filter { $0.syncID == nil && $0.status == .active }
        return unnumbered.count == 1 ? unnumbered[0] : nil
    }

    /// The iPhone's bands, by ID. A copy iCloud brings later has the same ID and merges (see `BandList.removeDuplicates`).
    private func applyBands(in context: ModelContext) {
        for state in bands ?? [] {
            if let band = BandList.band(state.id, context: context) {
                band.apply(state)
            } else {
                let band = Band(id: state.id, name: state.name, color: .gray, order: state.order, category: state.category)
                band.apply(state)
                context.insert(band)
            }
        }
    }

    private func applyExercises(in context: ModelContext) throws -> [String: Exercise] {
        var byKey: [String: Exercise] = [:]
        for exercise in try context.fetch(FetchDescriptor<Exercise>()) {
            guard let key = exercise.syncKey else { continue }
            // The iPhone's own row, from iCloud, comes before a copy.
            if let found = byKey[key], !found.fromSnapshotValue { continue }
            byKey[key] = exercise
        }
        var received: [Exercise] = []
        for state in exercises {
            if let exercise = byKey[state.key] {
                if exercise.fromSnapshotValue { exercise.apply(state) }
            } else {
                let copy = Exercise(snapshot: state)
                context.insert(copy)
                byKey[state.key] = copy
                if copy.catalogID != nil { received.append(copy) }
            }
        }
        if !received.isEmpty { try MovementCatalog.reconcile(received, in: context) }
        return byKey
    }

    /// The watch's copy of the lifter's own exercise goes once nothing on the watch uses it and the
    /// iPhone stopped sending it, such as after the iPhone merged or deleted it. Otherwise iCloud
    /// would bring it back to the iPhone. A copy has no history of its own, so nothing is lost.
    private func removeUnusedOwnCopies(in context: ModelContext) throws {
        let sent = Set(exercises.map(\.key))
        let copies = try context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.fromSnapshotValue && $0.catalogID == nil }))
        for copy in copies where !(copy.syncKey.map(sent.contains) ?? false)
            && (copy.templateExercisesValue ?? []).isEmpty
            && (copy.workoutExercisesValue ?? []).isEmpty
            && (copy.substitutedWorkoutExercisesValue ?? []).isEmpty {
            context.delete(copy)
        }
    }

    private func applyWeeks(_ states: [WeekState], to program: Program, exercises: [String: Exercise], in context: ModelContext) {
        Self.sync(
            states, rows: program.programWeeks,
            stateID: \.syncID, rowID: \.syncID, isCopy: \.isFromSnapshot,
            samePlace: { $0.order == $1.order },
            make: { ProgramWeek(snapshot: $0) },
            attach: program.attach,
            update: { week, state in
                week.apply(state)
                applyWorkouts(state.workouts, to: week, exercises: exercises, in: context)
            },
            keeps: { $0.workouts.contains(where: \.hasLoggedSets) },
            remove: { program.detach($0); context.delete($0) }
        )
    }

    private func applyWorkouts(_ states: [WorkoutState], to week: ProgramWeek, exercises: [String: Exercise], in context: ModelContext) {
        Self.sync(
            states, rows: week.workouts,
            stateID: \.syncID, rowID: \.syncID, isCopy: \.isFromSnapshot,
            samePlace: { $0.order == $1.order },
            make: { Workout(snapshot: $0) },
            attach: week.attach,
            update: { workout, state in
                workout.apply(state, exercises: exercises)
                applyExercises(state.exercises, to: workout, exercises: exercises, in: context)
            },
            keeps: \.hasLoggedSets,
            remove: { week.detach($0); context.delete($0) }
        )
    }

    private func applyExercises(_ states: [WorkoutExerciseState], to workout: Workout, exercises: [String: Exercise], in context: ModelContext) {
        Self.sync(
            states, rows: workout.workoutExercises,
            stateID: \.syncID, rowID: \.syncID, isCopy: \.isFromSnapshot,
            samePlace: { $0.order == $1.order && $0.exercise?.syncKey == $1.exerciseKey },
            make: { state in
                guard let exercise = state.exerciseKey.flatMap({ exercises[$0] }) else {
                    Logger.sync.warning("The iPhone's program uses an exercise it didn't send")
                    return nil
                }
                return WorkoutExercise(snapshot: state, exercise: exercise)
            },
            attach: workout.attach,
            update: { workoutExercise, state in
                workoutExercise.apply(
                    state,
                    exercise: state.exerciseKey.flatMap { exercises[$0] },
                    substitute: state.substituteKey.flatMap { exercises[$0] }
                )
                Self.sync(
                    state.sets, rows: workoutExercise.workoutSets,
                    stateID: \.syncID, rowID: \.syncID, isCopy: \.isFromSnapshot,
                    samePlace: { $0.order == $1.order && $0.setType.rawValue == $1.setType },
                    make: { WorkoutSet(snapshot: $0) },
                    attach: workoutExercise.attach,
                    update: { $0.apply($1) },
                    keeps: { $0.status == .complete },
                    replaces: { $0.order == $1.order && $0.setType.rawValue == $1.setType && $1.status == .complete },
                    remove: { workoutExercise.detach($0); context.delete($0) }
                )
            },
            keeps: \.hasLoggedSets,
            remove: { workout.detach($0); context.delete($0) }
        )
    }

    /// Matches each state to a row: one with its sync ID (the iPhone's own before a copy), else the one
    /// row saved before sync IDs in the same place, which takes the ID, else a new row. Rows left over
    /// that the iPhone doesn't have are removed, unless `keeps` holds for them and nothing the iPhone
    /// sent `replaces` them. The watch only takes a program once the iPhone has applied all its changes,
    /// so a logged row the iPhone has its own row for in the same place was logged there too: the two
    /// devices planned that day apart, each with its own sync IDs.
    private static func sync<Row: AnyObject, State>(
        _ states: [State],
        rows: [Row],
        stateID: (State) -> UUID,
        rowID: (Row) -> UUID?,
        isCopy: (Row) -> Bool,
        samePlace: (Row, State) -> Bool,
        make: (State) -> Row?,
        attach: (Row) -> Void,
        update: (Row, State) -> Void,
        keeps: (Row) -> Bool,
        replaces: ((Row, State) -> Bool)? = nil,
        remove: (Row) -> Void
    ) {
        func isReplaced(_ row: Row, by state: State) -> Bool { replaces?(row, state) ?? samePlace(row, state) }
        var unmatched = rows
        func take(_ matches: (Row) -> Bool) -> Row? {
            unmatched.firstIndex(where: matches).map { unmatched.remove(at: $0) }
        }
        /// A row saved before sync IDs takes one only when nothing else shares its place, so two days
        /// that were already duplicated never swap IDs.
        func unnumbered(in place: State) -> Row? {
            let rows = unmatched.filter { rowID($0) == nil && samePlace($0, place) }
            guard rows.count == 1, states.count(where: { samePlace(rows[0], $0) }) == 1 else { return nil }
            return take { $0 === rows[0] }
        }
        for state in states {
            let id = stateID(state)
            if let row = take({ rowID($0) == id && !isCopy($0) }) ?? take({ rowID($0) == id }) ?? unnumbered(in: state) {
                update(row, state)
            } else if let row = make(state) {
                attach(row)
                update(row, state)
            }
        }
        let sentIDs = Set(states.map(stateID))
        // A second copy of a sent row stays for the tidy-up to fold in.
        for row in unmatched where !(rowID(row).map(sentIDs.contains) ?? false) {
            if keeps(row) && !states.contains(where: { isReplaced(row, by: $0) }) { continue }
            remove(row)
        }
    }
}
