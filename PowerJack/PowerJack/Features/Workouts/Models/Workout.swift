//
//  Workout.swift
//  PowerJack
//
//  Created on 6/24/26.
//

import Foundation
import SwiftData
import OSLog

@Model
final class Workout {
    private var orderValue: Int = 0
    // The day's own place in its week while Do Workout Now has it in another day's place for this week only.
    // Nil the rest of the time. The week puts every day back before the next week is built from it.
    private var homeOrderValue: Int?
    @Relationship(deleteRule: .cascade, inverse: \WorkoutExercise.workoutValue)
    private var workoutExercisesValue: [WorkoutExercise]? = []
    private var statusValue: Status = Status.planned
    private var lockedValue: Bool = true
    // When Start Workout was tapped, and when the workout was finished, stopped, or skipped.
    private var startedAtValue: Date? = nil
    private var endedAtValue: Date? = nil
    // When Pause Workout was tapped, while it's paused. Paused time is left out of the workout's time.
    private var pausedAtValue: Date? = nil
    // Time paused so far, and the part of it since the latest set was logged (left out of the next set's time).
    private var pausedSecondsValue: Double = 0
    private var setPausedSecondsValue: Double = 0
    // A manual page selection takes priority until another set is logged, including on the watch.
    var focusedExerciseID: UUID?
    var lastCompletionAtFocus: Date?
    var programWeekValue: ProgramWeek?
    // The day's exercises from next week on, saved when it's edited after it started this week.
    @Relationship(deleteRule: .cascade, inverse: \TemplateExercise.nextWeekWorkoutValue)
    private var nextWeekExercisesValue: [TemplateExercise]? = []
    // Whether `nextWeekExercisesValue` holds an edit, so an edit that removes every exercise still counts.
    private var hasNextWeekLayoutValue: Bool = false
    // The same on the iPhone and the watch (see `SyncState`). Nil on rows saved before it existed.
    var syncIDValue: UUID?
    // True when the watch made this row from the iPhone's snapshot.
    var fromSnapshotValue: Bool = false
    // When and on which device (`SyncDevice`) the row was made, so a day planned twice keeps one copy.
    private var createdAtValue: Date?
    private var createdOnValue: String?
    // The device Start Workout was tapped on.
    private var startedOnValue: String?

    init(
        order: Int
    ){
        self.orderValue = order
        self.workoutExercisesValue = []
        self.statusValue = .planned
        self.lockedValue = true
        self.syncIDValue = UUID()
        self.createdAtValue = .now
        self.createdOnValue = SyncDevice.current
    }
}

//
// Public Accessors
//
extension Workout {
    // Order
    var order: Int { orderValue}
    // Home Order: the day's own place in the week, even while it's in another day's place for this week.
    var homeOrder: Int { homeOrderValue ?? orderValue }
    // Workout Exercises
    var workoutExercises: [WorkoutExercise] { (workoutExercisesValue ?? []).sorted(byOrder: \.order) }
    // Status
    var status: Status { statusValue }
    // Locked
    var locked: Bool { lockedValue }
    // Started At
    var startedAt: Date? { startedAtValue }
    // Ended At
    var endedAt: Date? { endedAtValue }
    // Paused At: when the workout was paused, nil while it isn't.
    var pausedAt: Date? { pausedAtValue }
    var isPaused: Bool { pausedAtValue != nil }
    // Paused Seconds: time paused so far, not counting a pause still going.
    var pausedSeconds: TimeInterval { pausedSecondsValue }
    // Started On: the device Start Workout was tapped on, nil for workouts started before it was kept.
    var startedOn: String? { startedOnValue }
    /// The other device, while this workout is in progress after starting there.
    var inProgressElsewhere: String? {
        guard status == .active, let startedOnValue, startedOnValue != SyncDevice.current else { return nil }
        return startedOnValue
    }
}

//
// Derived Values
//
extension Workout {
    /// How many of the workout's sets, warmups included, have `status`.
    func setCount(_ status: Status) -> Int {
        workoutExercises.reduce(0) { $0 + $1.setCount(status) }
    }
    // Total Sets
    var totalSets: Int {
        workoutExercises.reduce(0) { $0 + $1.totalSets }
    }
    // Working sets only, for progress. Warmups are optional.
    var workingSetCount: Int {
        workoutExercises.reduce(0) { $0 + $1.workingSets.count }
    }
    var completedWorkingSets: Int {
        workoutExercises.reduce(0) { $0 + $1.completedWorkingSets }
    }
    var skippedWorkingSets: Int {
        // A skipped workout counts every set it never finished.
        if status == .skipped { return workingSetCount - completedWorkingSets }
        return workoutExercises.reduce(0) { $0 + $1.workingSets.count(where: { $0.status == .skipped }) }
    }
    /// Where the user should be: the first exercise still being logged or waiting on feedback.
    /// In a superset, that's the exercise whose turn it is. Derived from stored state so it survives relaunches.
    var currentExerciseIndex: Int {
        let exercises = workoutExercises
        guard let index = exercises.firstIndex(where: { !$0.isDone }) else {
            return max(0, exercises.count - 1)
        }
        guard
            !exercises[index].isCardio, !exercises[index].allSetsDone(),
            let next = currentSet?.workoutExercise,
            let nextIndex = exercises.firstIndex(where: { $0 === next })
        else {
            return index
        }
        return nextIndex
    }

    var allExercisesFinished: Bool {
        workoutExercises.allSatisfy(\.isDone)
    }

    /// Working sets not yet logged or skipped, shown before the workout is finished.
    var remainingWorkingSets: Int {
        workoutExercises.reduce(0) { count, workoutExercise in
            count + workoutExercise.workingSets.count { !$0.isDone }
        }
    }

    // Complete, skipped, or stopped.
    var isFinished: Bool { status.isFinished }
}

//
// Mutations
//
extension Workout {
    func complete() {
        guard
            !lockedValue,
            status == .active
        else {
            Logger.workout.warning("Cannot complete a locked Workout.")
            return
        }
        end(as: .complete)
        Logger.workout.debug("Completed workout")
        TraceLog.record(.workout, "Completed \(traceDescription)")
    }
    func stop() {
        guard
            !lockedValue,
            status.isOpen
        else {
            Logger.workout.warning("Cannot stop a locked Workout.")
            return
        }
        end(as: .stopped)
        Logger.workout.debug("Stopped workout")
        TraceLog.record(.workout, "Stopped \(traceDescription)")
    }
    func skip() {
        guard
            !lockedValue,
            status.isOpen
        else {
            Logger.workout.warning("Cannot skip a locked Workout.")
            return
        }
        end(as: .skipped)
        Logger.workout.debug("Skipped workout")
        TraceLog.record(.workout, "Skipped \(traceDescription)")
    }
    /// Locks the workout as `status` now. A pause still going ends, so its time stays out of the workout's.
    private func end(as status: Status) {
        statusValue = status
        lockedValue = true
        let now = Date.now
        resume(at: now)
        endedAtValue = now
    }
    func start(at date: Date = .now, on device: String = SyncDevice.current) {
        guard
            lockedValue,
            status == .planned
        else {
            Logger.workout.warning("Cannot start a locked, skipped, stopped, or completed Workout.")
            return
        }
        statusValue = Status.active
        lockedValue = false
        startedAtValue = date
        startedOnValue = device
        Logger.workout.debug("Started workout")
        TraceLog.record(.workout, "Started \(traceDescription) on \(device)")
    }
    /// Stops the workout's clock until Resume Workout, the next logged set, or the end of the workout.
    func pause(at date: Date = .now) {
        guard status == .active, !lockedValue, pausedAtValue == nil else {
            Logger.workout.warning("Can only pause a Workout in progress.")
            return
        }
        pausedAtValue = date
        Logger.workout.debug("Paused workout")
        TraceLog.record(.workout, "Paused \(traceDescription)")
    }
    /// Starts the workout's clock again, leaving the paused time out of the workout's and the next set's time.
    func resume(at date: Date = .now) {
        guard let pausedAtValue else { return }
        let paused = max(0, date.timeIntervalSince(pausedAtValue))
        pausedSecondsValue += paused
        setPausedSecondsValue += paused
        self.pausedAtValue = nil
        Logger.workout.debug("Resumed workout")
        TraceLog.record(.workout, "Resumed \(traceDescription) after \(Int(paused))s")
    }
    /// For a set logged at `date`: ends a pause begun before it and returns where the set's clock starts,
    /// with the time paused since the set before it left out. The next set's paused time starts from zero.
    func setClockStart(loggedAt date: Date) -> Date? {
        if let pausedAtValue, pausedAtValue <= date {
            resume(at: date)
        }
        let start = setClockStart(before: date).map { start in
            start.addingTimeInterval(min(setPausedSecondsValue, max(0, date.timeIntervalSince(start))))
        }
        setPausedSecondsValue = 0
        return start
    }
    func completeAndCascade() {
        complete()
        for workoutExercise in workoutExercises {
            workoutExercise.completeAndCascade()
        }
    }
    func stopAndCascade() {
        stop()
        for workoutExercise in workoutExercises {
            workoutExercise.stopAndCascade()
        }
    }
    func skipAndCascade() {
        skip()
        for workoutExercise in workoutExercises {
            workoutExercise.skipAndCascade()
        }
    }
    /// Undoes Skip Workout. With a set logged it's in progress again, right where it was left.
    /// With nothing logged it's planned again, so Start Workout runs as it would have.
    func unskipAndCascade() {
        guard status == .skipped else {
            Logger.workout.warning("Can only unskip a skipped Workout.")
            return
        }
        reopen()
        Logger.workout.debug("Unskipped workout")
        TraceLog.record(.workout, "Unskipped \(traceDescription)")
    }
    /// Undoes a program's stop (see `Program.resume`), as Restore Workout undoes a skip. A workout left partway
    /// is paused since the stop, so the time away stays out of its time.
    func unstopAndCascade() {
        switch status {
        case .stopped:
            let stoppedAt = endedAtValue
            reopen()
            if status == .active { pausedAtValue = stoppedAt }
            TraceLog.record(.workout, "Reopened stopped \(traceDescription)")
        case .planned:
            // A planned workout is locked, so a stop passes it by, but its exercises stop all the same.
            for workoutExercise in workoutExercises where workoutExercise.status == .stopped {
                workoutExercise.resetToPlanned()
            }
        default:
            return
        }
        Logger.workout.debug("Unstopped workout")
    }
    private func reopen() {
        endedAtValue = nil
        if hasLoggedSets {
            statusValue = Status.active
            lockedValue = false
            for workoutExercise in workoutExercises {
                workoutExercise.reopenWithWorkout()
            }
        } else {
            statusValue = Status.planned
            lockedValue = true
            startedAtValue = nil
            startedOnValue = nil
            pausedSecondsValue = 0
            setPausedSecondsValue = 0
            for workoutExercise in workoutExercises {
                workoutExercise.resetToPlanned()
            }
        }
    }
    func startAndCascade(at date: Date = .now, on device: String = SyncDevice.current) {
        start(at: date, on: device)

        for workoutExercise in workoutExercises {
            workoutExercise.startAndCascade()
        }
    }
    /// Skips every set still to do, so finishing never marks an unlogged set complete.
    func skipRemainingSets() {
        for workoutExercise in workoutExercises where !workoutExercise.allSetsDone() {
            workoutExercise.skipRemainingSets()
        }
    }
    func addWorkoutExercise(exercise: Exercise) -> WorkoutExercise? {
        guard locked else {
            Logger.workout.warning("Cannot add WorkoutExercise to locked Workout")
            return nil
        }
        let newWorkoutExercise = WorkoutExercise(
            exercise: exercise,
            order: workoutExercises.count
        )
        workoutExercisesValue = (workoutExercisesValue ?? []) + [newWorkoutExercise]
        Logger.workout.debug("Added new WorkoutExercise to Workout")
        return newWorkoutExercise
    }
    /// Takes `workoutExercise` out of the workout and deletes its row too, so it doesn't linger (or sync) as an orphan.
    private func deleteWorkoutExercise(_ workoutExercise: WorkoutExercise) {
        workoutExercisesValue?.removeAll { $0 === workoutExercise }
        modelContext?.delete(workoutExercise)
    }
    /// Rebuilds a planned or in-progress workout's exercises from `layout`, in order. Exercises it keeps keep
    /// their sets; new ones start like a swapped-in exercise, with warmups and two sets. In a workout in progress,
    /// an exercise with anything logged always stays, in its old place, so logged sets are never lost.
    /// Returns the exercises in order.
    @discardableResult
    func applyLayout(_ layout: [(workoutExercise: WorkoutExercise?, exercise: Exercise, supersetID: UUID?)]) -> [WorkoutExercise] {
        guard status.isOpen else {
            Logger.workout.warning("Can only change the exercises of a planned or active Workout.")
            return workoutExercises
        }
        let kept = Set(layout.compactMap { $0.workoutExercise.map(ObjectIdentifier.init) })
        var restored: [(index: Int, workoutExercise: WorkoutExercise)] = []
        for (index, removed) in workoutExercises.enumerated() where !kept.contains(ObjectIdentifier(removed)) {
            if removed.hasLoggedWork {
                restored.append((index, removed))
                continue
            }
            deleteWorkoutExercise(removed)
        }

        var ordered = layout.map { entry in
            (workoutExercise: entry.workoutExercise ?? addLayoutExercise(entry.exercise), supersetID: entry.supersetID)
        }
        for (index, workoutExercise) in restored {
            ordered.insert((workoutExercise, workoutExercise.supersetID), at: min(index, ordered.count))
        }
        for (order, entry) in ordered.enumerated() {
            entry.workoutExercise.order = order
            entry.workoutExercise.setSuperset(entry.supersetID)
        }
        Logger.workout.debug("Changed the exercises of a Workout")
        TraceLog.record(.workout, "Changed the exercises of \(traceDescription)")
        return ordered.map(\.workoutExercise)
    }
    /// An exercise added by `applyLayout`. In a workout in progress its sets are ready to log straight away.
    private func addLayoutExercise(_ exercise: Exercise) -> WorkoutExercise {
        let added = WorkoutExercise(exercise: exercise, order: workoutExercises.count)
        workoutExercisesValue = (workoutExercisesValue ?? []) + [added]
        added.addInitialSets()
        if status == .active {
            added.startAndCascade()
        }
        added.suggestStartingWeights()
        return added
    }
    /// Puts this day in another day's place for this week only. It remembers its own place to go back to.
    func moveForThisWeek(to order: Int) {
        if homeOrderValue == nil { homeOrderValue = orderValue }
        orderValue = order
        if homeOrderValue == order { homeOrderValue = nil }
        TraceLog.record(.workout, "Moved \(traceDescription) to day \(order + 1) for this week, home day \(homeOrder + 1)")
    }
    /// Puts a day moved for this week back in its own place.
    func returnHome() {
        guard let homeOrderValue else { return }
        orderValue = homeOrderValue
        self.homeOrderValue = nil
    }
    /// Takes a planned exercise, sets and all, from another planned or in-progress workout, like when two days
    /// are swapped. Refuses an exercise that's started or has anything logged. Place it with `applyLayout`.
    @discardableResult
    func adopt(_ workoutExercise: WorkoutExercise) -> Bool {
        guard let from = workoutExercise.workoutValue, from !== self,
              status.isOpen, from.status.isOpen,
              workoutExercise.status == .planned, !workoutExercise.hasLoggedWork
        else {
            Logger.workout.warning("Can only move a planned WorkoutExercise between open Workouts.")
            return false
        }
        from.workoutExercisesValue?.removeAll { $0 === workoutExercise }
        workoutExercisesValue = (workoutExercisesValue ?? []) + [workoutExercise]
        if status == .active {
            workoutExercise.startAndCascade()
        }
        TraceLog.record(.workout, "Moved \(workoutExercise.traceDescription) from \(from.traceDescription) to \(traceDescription)")
        return true
    }
    /// The day's exercises from next week on, when it was edited after it started. Nil when no edit is waiting.
    var nextWeekLayout: [TemplateExercise]? {
        hasNextWeekLayoutValue ? (nextWeekExercisesValue ?? []).sorted(byOrder: \.order) : nil
    }
    /// Saves the exercises this day has from next week on. This week's stay as they were.
    func setNextWeekLayout(_ layout: [(exercise: Exercise, supersetID: UUID?)]) {
        TraceLog.record(.workout, "Next week's layout for \(traceDescription): \(TraceLog.layout(layout.map { (exercise: $0.exercise, supersetID: $0.supersetID) }))")
        clearNextWeekLayout()
        nextWeekExercisesValue = layout.enumerated().map { order, entry in
            TemplateExercise(exercise: entry.exercise, order: order, supersetID: entry.supersetID)
        }
        hasNextWeekLayoutValue = true
    }
    func clearNextWeekLayout() {
        if hasNextWeekLayoutValue { TraceLog.record(.workout, "Cleared next week's layout for \(traceDescription)") }
        for row in nextWeekExercisesValue ?? [] {
            modelContext?.delete(row)
        }
        nextWeekExercisesValue = []
        hasNextWeekLayoutValue = false
    }
    /// Gives this newly built workout the exercises its day was edited to last week, then clears that edit.
    /// Exercises it already has keep the sets the planner gave them.
    func applyNextWeekLayout(from source: Workout) {
        guard let layout = source.nextWeekLayout else { return }
        TraceLog.record(.workout, "Applying last week's edit to \(traceDescription)")
        var unclaimed = workoutExercises
        let applied = applyLayout(layout.compactMap { row in
            guard let exercise = row.exercise else { return nil }
            let match = unclaimed.firstIndex { $0.exercise === exercise }.map { unclaimed.remove(at: $0) }
            return (workoutExercise: match, exercise: exercise, supersetID: row.supersetID)
        })
        // Cardio steps run what the edit picked, in order.
        for (workoutExercise, plan) in zip(applied.filter(\.isCardio), layout.compactMap(\.cardioPlan)) {
            workoutExercise.cardioPlan = plan
        }
        source.clearNextWeekLayout()
    }
}

//
// Sync
//
extension Workout {
    var syncID: UUID? { syncIDValue }
    var isFromSnapshot: Bool { fromSnapshotValue }
    var createdAt: Date? { createdAtValue }
    var createdOn: String? { createdOnValue }

    /// Whether syncing deleted this row, as when the watch's copy of a day folds into the iPhone's own.
    /// A screen still holding it must read nothing else from it.
    var isGone: Bool { isDeleted || modelContext == nil }

    /// The row a screen opened on `workout` shows now. Syncing can fold the watch's copy of a day into
    /// the iPhone's own row and delete the copy, so the day is found again by its sync ID.
    static func current(_ workout: Workout, syncID: UUID?, in program: Program) -> Workout? {
        guard workout.isGone else { return workout }
        guard let syncID, !program.isDeleted, program.modelContext != nil else { return nil }
        return program.programWeeks.flatMap(\.workouts).first { $0.syncID == syncID && !$0.isGone }
    }

    /// Gives this row and everything under it sync IDs, for rows saved before they existed. Only the iPhone does this.
    func assignSyncIDs() {
        if syncIDValue == nil { syncIDValue = UUID() }
        for workoutExercise in workoutExercises {
            workoutExercise.assignSyncIDs()
        }
        for row in nextWeekExercisesValue ?? [] {
            row.exercise?.assignSyncID()
        }
    }

    var syncState: WorkoutState? {
        guard let syncIDValue else { return nil }
        return WorkoutState(
            syncID: syncIDValue,
            order: orderValue,
            homeOrder: homeOrderValue,
            status: statusValue,
            locked: lockedValue,
            startedAt: startedAtValue,
            endedAt: endedAtValue,
            pausedAt: pausedAtValue,
            pausedSeconds: pausedSecondsValue,
            setPausedSeconds: setPausedSecondsValue,
            createdAt: createdAtValue,
            createdOn: createdOnValue,
            startedOn: startedOnValue,
            nextWeekLayout: nextWeekLayout?.compactMap { row in
                row.exercise?.syncKey.map { WorkoutState.LayoutEntry(exerciseKey: $0, supersetID: row.supersetID) }
            },
            exercises: workoutExercises.compactMap(\.syncState)
        )
    }

    /// A row the watch makes for a workout it hasn't got yet.
    convenience init(snapshot state: WorkoutState) {
        self.init(order: state.order)
        fromSnapshotValue = true
    }

    /// Makes this row match the iPhone's copy of it. Exercises are matched by the caller.
    func apply(_ state: WorkoutState, exercises: [String: Exercise]) {
        set(\.syncIDValue, state.syncID)
        set(\.orderValue, state.order)
        set(\.homeOrderValue, state.homeOrder)
        set(\.statusValue, state.status)
        set(\.lockedValue, state.locked)
        set(\.startedAtValue, state.startedAt)
        set(\.endedAtValue, state.endedAt)
        // Older phones omit the pause clock. Keep any clock already synced through iCloud.
        if let seconds = state.pausedSeconds {
            set(\.pausedAtValue, state.pausedAt)
            set(\.pausedSecondsValue, seconds)
            set(\.setPausedSecondsValue, state.setPausedSeconds ?? 0)
        }
        set(\.createdAtValue, state.createdAt)
        set(\.createdOnValue, state.createdOn)
        set(\.startedOnValue, state.startedOn)
        // Rewritten only when it changed, since rewriting deletes and inserts its rows.
        let wanted = state.nextWeekLayout?.map { "\($0.exerciseKey)|\($0.supersetID?.uuidString ?? "")" }
        let current = nextWeekLayout?.map { "\($0.exercise?.syncKey ?? "")|\($0.supersetID?.uuidString ?? "")" }
        guard wanted != current else { return }
        if let entries = state.nextWeekLayout {
            setNextWeekLayout(entries.compactMap { entry in
                exercises[entry.exerciseKey].map { (exercise: $0, supersetID: entry.supersetID) }
            })
        } else {
            clearNextWeekLayout()
        }
    }

    func attach(_ workoutExercise: WorkoutExercise) {
        workoutExercisesValue = (workoutExercisesValue ?? []) + [workoutExercise]
    }

    func detach(_ workoutExercise: WorkoutExercise) {
        workoutExercisesValue?.removeAll { $0 === workoutExercise }
    }

    /// Folds another copy of this day into it: its exercises merge or move over, and it keeps
    /// whichever copy got further (started, finished).
    func merge(_ other: Workout, matching: SyncMatch) {
        if other.statusValue.progress > statusValue.progress {
            statusValue = other.statusValue
            lockedValue = other.lockedValue
            startedAtValue = other.startedAtValue ?? startedAtValue
            endedAtValue = other.endedAtValue ?? endedAtValue
            startedOnValue = other.startedOnValue ?? startedOnValue
            pausedAtValue = other.pausedAtValue
            pausedSecondsValue = other.pausedSecondsValue
            setPausedSecondsValue = other.setPausedSecondsValue
        }
        if !hasNextWeekLayoutValue, other.hasNextWeekLayoutValue {
            nextWeekExercisesValue = other.nextWeekExercisesValue
            other.nextWeekExercisesValue = []
            hasNextWeekLayoutValue = true
        }
        SyncMerge.fold(
            other.workoutExercises,
            into: workoutExercises,
            key: { workoutExercise in
                matching == .syncID
                    ? workoutExercise.syncID.map(AnyHashable.init)
                    : AnyHashable("\(workoutExercise.order)-\(workoutExercise.exercise?.syncKey ?? "")")
            },
            merge: { $0.merge($1, matching: matching) },
            move: { other.detach($0); self.attach($0) }
        )
    }

    var hasLoggedSets: Bool { workoutExercises.contains(where: \.hasLoggedSets) }

    /// When its latest set was logged, or nil before any set was.
    var lastLoggedAt: Date? {
        workoutExercises.flatMap(\.workoutSets).compactMap { $0.log?.completedAt }.max()
    }

    /// Up to `limit` workouts that ended, from any program, the latest first.
    static func latestEnded(limit: Int, in context: ModelContext) -> [Workout] {
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAtValue != nil },
            sortBy: [SortDescriptor(\.endedAtValue, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return (try? context.fetch(descriptor)) ?? []
    }

    static func fromSnapshot(in context: ModelContext) throws -> [Workout] {
        try context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.fromSnapshotValue }))
    }

    /// Days planned since `date`. Days saved before plans kept a time aren't among them.
    static func planned(since date: Date, in context: ModelContext) throws -> [Workout] {
        try context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { workout in
            if let createdAt = workout.createdAtValue { createdAt >= date } else { false }
        }))
    }
}
