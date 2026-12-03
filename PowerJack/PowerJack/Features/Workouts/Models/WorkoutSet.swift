//
//  WorkoutSet.swift
//  PowerJack
//
//  Created on 6/24/26.
//

import Foundation
import SwiftData
import OSLog

@Model
final class WorkoutSet {
    // Speeds up fetches that filter or sort by these. Local store only: iCloud records carry no indexes.
    // Indexes alone don't change the model's hash, so the hash modifier below makes existing stores migrate and build them.
    #Index<WorkoutSet>([\.completedAtValue], [\.syncIDValue])

    private var orderValue: Int = 0
    // Stored as the raw string: SwiftData fails to cast a stored `SetType` back on read.
    private var setTypeValue: String = SetType.working.rawValue
    private var repsValue: Int?
    private var repsPlannedValue: Int?
    private var weightTenthsPoundsValue: Int?
    private var weightTenthsPoundsPlannedValue: Int?
    private var statusValue: Status = Status.planned
    private var lockedValue: Bool = false
    // Starts the rest timer. Cleared when the set is reopened.
    @Attribute(hashModifier: "indexes-1")
    private var completedAtValue: Date? = nil
    // When the set's clock started: the set logged before it anywhere in the workout, or the workout's start.
    private var startedAtValue: Date? = nil
    // The planned exercise's planned weight while a one-time substitute holds its own (see `WorkoutExercise+Substitute`).
    private var originalPlannedWeightTenthsPoundsValue: Int? = nil
    var workoutExerciseValue: WorkoutExercise?
    // The same on the iPhone and the watch (see `SyncState`). Nil on rows saved before it existed.
    var syncIDValue: UUID?
    // True when the watch made this row from the iPhone's snapshot.
    var fromSnapshotValue: Bool = false
    // The band a set of a band exercise used, and the band planned for it (see `Band`). Band sets log no weight.
    private var bandIDValue: UUID? = nil
    private var bandPlannedIDValue: UUID? = nil
    // The planned band exercise's planned band while a one-time substitute holds the set (see `WorkoutExercise+Substitute`).
    private var originalPlannedBandIDValue: UUID? = nil
    // When play was tapped on a timed set still to do: its Get Set and hold run from here (see `HoldClock`).
    // Cleared when the set is logged or the hold cancelled. Nil on every row saved before it existed.
    private var holdStartedAtValue: Date? = nil

    init(
        order: Int,
        setType: SetType = .working,
        plannedReps: Int?,
        plannedWeightTenthsPounds: Int?,
    ) {
        self.orderValue = order
        self.setTypeValue = setType.rawValue
        self.repsPlannedValue = Self.validReps(plannedReps)
        self.weightTenthsPoundsPlannedValue = plannedWeightTenthsPounds
        self.statusValue = .planned
        self.lockedValue = false
        self.syncIDValue = UUID()
    }
}

//
// Public Accessors
//
extension WorkoutSet {
    // Order
    var order: Int {
        get { orderValue }
        set { orderValue = newValue }
    }
    // Set Type
    var setType: SetType { SetType(rawValue: setTypeValue) ?? .working }
    var isWarmup: Bool { setType == .warmup }
    // Reps
    var reps: Int? {
        get { repsValue }
        set {
            guard status == .active else { return }
            repsValue = Self.validReps(newValue)
        }
    }
    // Reps Planned
    var repsPlanned: Int? {
        get { repsPlannedValue }
        set {
            guard status == .active else { return }
            repsPlannedValue = Self.validReps(newValue)
        }
    }
    // Weight
    var weightTenthsPounds: Int? {
        get { self.weightTenthsPoundsValue }
        set {
            guard status == .active else { return }

            if let newValue, Self.isValidWeightTenthsPounds(newValue) || (newValue == 0 && addsToBodyweight) {
                weightTenthsPoundsValue = newValue
            } else {
                weightTenthsPoundsValue = nil
            }
        }
    }
    // Weight Planned
    var weightTenthsPlannedPounds: Int? {
        get { self.weightTenthsPoundsPlannedValue }
        set {
            guard status == .planned else { return }

            if let newValue, newValue > 0 || (newValue == 0 && addsToBodyweight) {
                weightTenthsPoundsPlannedValue = newValue
            } else {
                weightTenthsPoundsPlannedValue = nil
            }
        }
    }
    // Band
    var bandID: UUID? {
        get { bandIDValue }
        set {
            guard status == .active else { return }
            bandIDValue = newValue
        }
    }
    var bandPlannedID: UUID? {
        get { bandPlannedIDValue }
        set {
            guard status == .planned else { return }
            bandPlannedIDValue = newValue
        }
    }
    /// The band this set shows: the one entered, else the planned one.
    var upcomingBandID: UUID? { bandIDValue ?? bandPlannedIDValue }
    /// The planned band exercise's planned band while a substitute holds the set.
    var originalPlannedBandID: UUID? { originalPlannedBandIDValue }
    // Status
    var status: Status { statusValue }
    // Locked
    var locked: Bool { lockedValue }
    // Completed At
    var completedAt: Date? { completedAtValue }
    // Started At
    var startedAt: Date? { startedAtValue }
    /// When play was tapped on a timed set, while its Get Set or hold runs. See `holdClock`.
    var holdStartedAt: Date? {
        get { holdStartedAtValue }
        set { holdStartedAtValue = newValue }
    }
    // Original Planned Weight
    var originalPlannedWeightTenthsPounds: Int? { originalPlannedWeightTenthsPoundsValue }
}
//
// Derived Values
//
extension WorkoutSet {
    /// The most reps a set can log.
    static let maxReps = 50
    /// The heaviest weight a set can log, in pounds.
    static let maxWeightPounds = 1000

    /// Reps above `maxReps` can never be saved.
    static func isValidReps(_ reps: Int) -> Bool {
        (1...maxReps).contains(reps)
    }

    /// `reps` when a set can hold it, otherwise nil.
    private static func validReps(_ reps: Int?) -> Int? {
        reps.flatMap { isValidReps($0) ? $0 : nil }
    }

    /// Whether any set logged or planned `band`. Such a band can be hidden but never deleted.
    static func anyUses(_ band: Band, in context: ModelContext) -> Bool {
        guard let id = band.storedID else { return false }
        var descriptor = FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.bandIDValue == id || $0.bandPlannedIDValue == id })
        descriptor.fetchLimit = 1
        return ((try? context.fetchCount(descriptor)) ?? 1) > 0
    }

    /// When the lifter logged their first set in any program, or nil before they've logged one.
    static func firstCompletedAt(in context: ModelContext) -> Date? {
        var descriptor = FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.completedAtValue != nil },
            sortBy: [SortDescriptor(\.completedAtValue)]
        )
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first?.completedAt
    }

    /// Up to `limit` logged sets from any program, the latest first.
    static func latestLogged(limit: Int, in context: ModelContext) -> [WorkoutSet] {
        var descriptor = FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.completedAtValue != nil },
            sortBy: [SortDescriptor(\.completedAtValue, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return (try? context.fetch(descriptor)) ?? []
    }
    /// Weights above `maxWeightPounds` can never be logged. A weight of 0 is only kept on a loadable bodyweight
    /// exercise, where it means bodyweight alone (see `addsToBodyweight`).
    static func isValidWeightTenthsPounds(_ weightTenthsPounds: Int) -> Bool {
        (1...maxWeightPounds * 10).contains(weightTenthsPounds)
    }
    /// The set's exercise takes weight on top of bodyweight, so a weight of 0 is bodyweight alone.
    var addsToBodyweight: Bool { workoutExerciseValue?.shownExercise?.addsToBodyweight == true }
    /// What an open set holds when it has no weight to show: bodyweight alone (0) on a loadable bodyweight exercise.
    var emptyWeightTenthsPounds: Int? { addsToBodyweight ? 0 : nil }
    // Complete or skipped
    var isDone: Bool { status == .complete || status == .skipped }
    /// A warmup skipped while its exercise is still underway, as when logging the first working set passes
    /// it over. It reads as checked off, and can be opened again in case it was skipped by mistake.
    var canReopenSkippedWarmup: Bool {
        guard isWarmup, status == .skipped, let workoutExercise = workoutExerciseValue else { return false }
        return workoutExercise.status == .active && !workoutExercise.locked
    }
    /// How long the set took, rest before it included. `nil` until it's logged.
    var duration: TimeInterval? {
        guard status == .complete, let startedAtValue, let completedAtValue else { return nil }
        return max(0, completedAtValue.timeIntervalSince(startedAtValue))
    }
    // Weight In Pounds
    var weightInPounds: Double? {
        get {
            guard let weightTenthsPoundsValue else { return nil }
            return Double(weightTenthsPoundsValue) / 10.0
        }
        set {
            guard status == .active else { return }
            // The setter keeps 0 only for loadable bodyweight.
            if let newValue, newValue >= 0 {
                weightTenthsPounds = Int((newValue * 10).rounded())
            } else {
                weightTenthsPounds = nil
            }
        }
    }
    // Weight Planned In Pound
    var weightInPoundsPlanned: Double? {
        get {
            guard let weightTenthsPoundsPlannedValue else { return nil }
            return Double(weightTenthsPoundsPlannedValue) / 10.0
        }
        set {
            guard status == .planned else { return }
            if let newValue, newValue >= 0 {
                weightTenthsPlannedPounds = Int((newValue * 10).rounded())
            } else {
                weightTenthsPlannedPounds = nil
            }
        }
    }
}

//
// Mutations
//

extension WorkoutSet {
    func completeAndLock(at date: Date = .now) {
        guard
            !lockedValue,
            status == .active || status == .complete
        else {
            Logger.workoutSet.warning("Cannot complete a locked or skipped WorkoutSet")
            return
        }
        // An already completed set keeps the time it was actually done.
        if status != .complete {
            completedAtValue = date
        }
        statusValue = Status.complete
        lockedValue = true
        Logger.workoutSet.debug("WorkoutSet Completed and locked")
        TraceLog.record(.workout, "Locked \(traceDescription)")
    }
    func complete(at date: Date = .now, startedAt: Date? = nil) {
        guard
            !lockedValue,
            status == .active
        else {
            Logger.workoutSet.warning("Cannot complete a locked or skipped WorkoutSet")
            return
        }
        // A band set done without picking a band was done on the planned one.
        if bandIDValue == nil, workoutExerciseValue?.shownExercise?.usesBands == true {
            bandIDValue = bandPlannedIDValue
        }
        statusValue = Status.complete
        completedAtValue = date
        startedAtValue = startedAt
        holdStartedAtValue = nil
        Logger.workoutSet.debug("WorkoutSet Completed")
        TraceLog.record(.workout, "Completed \(traceDescription)")
    }
    func skip() {
        guard
            !lockedValue,
            status.isOpen
        else {
            Logger.workoutSet.warning("Cannot skip a locked WorkoutSet.")
            return
        }
        statusValue = Status.skipped
        lockedValue = true
        Logger.workoutSet.debug("WorkoutSet skipped")
        TraceLog.record(.workout, "Skipped \(traceDescription)")
    }
    func stop() {
        skip()
    }
    /// Opens a skipped set again, keeping the reps and weight it was holding.
    func unskip() {
        guard status == .skipped else {
            Logger.workoutSet.warning("Can only unskip a skipped WorkoutSet.")
            return
        }
        statusValue = Status.active
        lockedValue = false
        Logger.workoutSet.debug("WorkoutSet unskipped")
        TraceLog.record(.workout, "Reopened \(traceDescription)")
    }
    /// Opens a skipped warmup again so it can be adjusted and logged after all.
    func reopenSkippedWarmup() {
        guard canReopenSkippedWarmup else {
            Logger.workoutSet.warning("Can only reopen a skipped warmup of an exercise still underway.")
            return
        }
        unskip()
    }
    /// Back to planned, as if its workout never started. The next start fills in the target again.
    func resetToPlanned() {
        statusValue = Status.planned
        lockedValue = false
        repsValue = nil
        weightTenthsPoundsValue = nil
        completedAtValue = nil
        startedAtValue = nil
        Logger.workoutSet.debug("WorkoutSet reset to planned")
    }
    /// Holds a one-time substitute's weight in place of the plan. The first substitute keeps the planned weight,
    /// so progression can read it and Undo Substitute can put it back. Logged sets keep what was logged.
    func substituteWeight(_ weight: Int?, keepingPlanned: Bool) {
        guard !isDone else { return }
        if keepingPlanned {
            originalPlannedWeightTenthsPoundsValue = weightTenthsPoundsPlannedValue
        }
        weightTenthsPoundsPlannedValue = weight
        if status == .active {
            weightTenthsPoundsValue = weight ?? emptyWeightTenthsPounds
        }
    }
    /// A substitute's band: the one it last used, or none. The planned band is kept for progression
    /// when `keepingPlanned`, as the planned weight is.
    func substituteBand(_ band: UUID?, keepingPlanned: Bool) {
        guard !isDone else { return }
        if keepingPlanned {
            originalPlannedBandIDValue = bandPlannedIDValue
        }
        bandPlannedIDValue = band
        bandIDValue = nil
    }
    /// Puts back the planned band a substitute held in its place.
    func restorePlannedBand() {
        if !isDone {
            bandPlannedIDValue = originalPlannedBandIDValue
            bandIDValue = nil
        }
        originalPlannedBandIDValue = nil
    }
    /// A set added to a substitute takes the planned band of the set before it.
    func keepOriginalPlannedBand(_ band: UUID?) {
        originalPlannedBandIDValue = band
    }
    /// Puts back the planned weight a substitute held in its place.
    func restorePlannedWeight() {
        if !isDone {
            weightTenthsPoundsPlannedValue = originalPlannedWeightTenthsPoundsValue
            if status == .active {
                weightTenthsPoundsValue = originalPlannedWeightTenthsPoundsValue ?? emptyWeightTenthsPounds
            }
        }
        originalPlannedWeightTenthsPoundsValue = nil
    }
    /// A set added to a substitute takes the planned weight of the set before it.
    func keepOriginalPlannedWeight(_ weight: Int?) {
        originalPlannedWeightTenthsPoundsValue = weight
    }
    func start() {
        guard
            !lockedValue
        else {
            Logger.workoutSet.warning("Can only start a WorkoutSet that is not locked.")
            return
        }

        let wasPlanned = status == .planned
        statusValue = Status.active
        completedAtValue = nil
        startedAtValue = nil
        holdStartedAtValue = nil
        // A set starts out holding its target, so the lifter only edits it when they go off plan.
        // Loadable bodyweight with no target starts at bodyweight alone.
        if wasPlanned {
            reps = reps ?? repsPlanned
            weightTenthsPounds = weightTenthsPounds ?? weightTenthsPlannedPounds ?? emptyWeightTenthsPounds
        }
        Logger.workoutSet.debug("Starting WorkoutSet")
    }
}

//
// Corrections
//
extension WorkoutSet {
    /// A set whose numbers can be fixed without changing its status, so it stays logged and no rest starts.
    /// In the workout underway that's a logged set, e.g. a typo noticed during the rest. In a finished
    /// workout it's also a skipped set that holds numbers, such as a warmup typed and then passed over:
    /// next week's warmups copy it.
    var canCorrect: Bool {
        switch workoutExerciseValue?.workoutValue?.status {
        case .active:
            return status == .complete && !lockedValue
        case .complete:
            switch status {
            case .complete: return true
            case .skipped: return repsValue != nil || weightTenthsPoundsValue != nil
            default: return false
            }
        default:
            return false
        }
    }

    /// Fixes the reps this set logged. Reps a set can't hold are refused.
    /// - Returns: Whether the reps changed.
    @discardableResult
    func correctReps(_ reps: Int) -> Bool {
        guard canCorrect, Self.isValidReps(reps) else {
            Logger.workoutSet.warning("Can only correct a logged set, or a skipped one of a finished Workout.")
            return false
        }
        guard reps != repsValue else { return false }
        repsValue = reps
        return true
    }

    /// Fixes the band this set logged.
    /// - Returns: Whether the band changed.
    @discardableResult
    func correctBand(_ bandID: UUID) -> Bool {
        guard canCorrect, bandID != bandIDValue else { return false }
        bandIDValue = bandID
        return true
    }

    /// Fixes the weight this set logged. Weights a set can't hold are refused.
    /// - Returns: Whether the weight changed.
    @discardableResult
    func correctWeight(_ weightTenthsPounds: Int) -> Bool {
        let isValid = Self.isValidWeightTenthsPounds(weightTenthsPounds) || (weightTenthsPounds == 0 && addsToBodyweight)
        guard canCorrect, isValid else {
            Logger.workoutSet.warning("Can only correct a logged set, or a skipped one of a finished Workout.")
            return false
        }
        guard weightTenthsPounds != weightTenthsPoundsValue else { return false }
        weightTenthsPoundsValue = weightTenthsPounds
        return true
    }
}

//
// Sync
//
extension WorkoutSet {
    var syncID: UUID? { syncIDValue }
    var isFromSnapshot: Bool { fromSnapshotValue }

    /// Gives a row saved before sync IDs existed its own. Only the iPhone does this, so both devices agree.
    func assignSyncID() {
        if syncIDValue == nil { syncIDValue = UUID() }
    }

    /// What this set holds when it's logged.
    var log: SetLog? {
        guard status == .complete, let completedAtValue else { return nil }
        return SetLog(weightTenthsPounds: weightTenthsPoundsValue, reps: repsValue, completedAt: completedAtValue, bandID: bandIDValue)
    }

    var syncState: SetState? {
        guard let syncIDValue else { return nil }
        return SetState(
            syncID: syncIDValue,
            order: orderValue,
            setType: setTypeValue,
            reps: repsValue,
            repsPlanned: repsPlannedValue,
            weightTenthsPounds: weightTenthsPoundsValue,
            weightTenthsPoundsPlanned: weightTenthsPoundsPlannedValue,
            originalWeightTenthsPoundsPlanned: originalPlannedWeightTenthsPoundsValue,
            bandID: bandIDValue,
            bandPlannedID: bandPlannedIDValue,
            originalBandPlannedID: originalPlannedBandIDValue,
            status: statusValue,
            locked: lockedValue,
            completedAt: completedAtValue,
            startedAt: startedAtValue,
            holdStartedAt: holdStartedAtValue
        )
    }

    /// A row the watch makes for a set it hasn't got yet.
    convenience init(snapshot state: SetState) {
        self.init(order: state.order, plannedReps: nil, plannedWeightTenthsPounds: nil)
        fromSnapshotValue = true
        apply(state)
    }

    /// Makes this set match the iPhone's copy of it.
    func apply(_ state: SetState) {
        set(\.syncIDValue, state.syncID)
        set(\.orderValue, state.order)
        set(\.setTypeValue, state.setType)
        set(\.repsValue, state.reps)
        set(\.repsPlannedValue, state.repsPlanned)
        set(\.weightTenthsPoundsValue, state.weightTenthsPounds)
        set(\.weightTenthsPoundsPlannedValue, state.weightTenthsPoundsPlanned)
        set(\.originalPlannedWeightTenthsPoundsValue, state.originalWeightTenthsPoundsPlanned)
        set(\.bandIDValue, state.bandID)
        set(\.bandPlannedIDValue, state.bandPlannedID)
        set(\.originalPlannedBandIDValue, state.originalBandPlannedID)
        set(\.statusValue, state.status)
        set(\.lockedValue, state.locked)
        set(\.completedAtValue, state.completedAt)
        set(\.startedAtValue, state.startedAt)
        set(\.holdStartedAtValue, state.holdStartedAt)
    }

    /// Takes over the other copy's log when it's newer: a logged set beats an unlogged one,
    /// and a later log an earlier one (apart, the latest log wins).
    func merge(_ other: WorkoutSet) {
        let otherIsNewer: Bool
        switch (log, other.log) {
        case (nil, .some): otherIsNewer = true
        case (.some(let mine), .some(let theirs)): otherIsNewer = theirs.completedAt > mine.completedAt
        case (nil, nil): otherIsNewer = other.status.progress > status.progress
        case (.some, nil): otherIsNewer = false
        }
        guard otherIsNewer else { return }
        repsValue = other.repsValue
        repsPlannedValue = other.repsPlannedValue
        weightTenthsPoundsValue = other.weightTenthsPoundsValue
        weightTenthsPoundsPlannedValue = other.weightTenthsPoundsPlannedValue
        originalPlannedWeightTenthsPoundsValue = other.originalPlannedWeightTenthsPoundsValue
        bandIDValue = other.bandIDValue
        bandPlannedIDValue = other.bandPlannedIDValue
        originalPlannedBandIDValue = other.originalPlannedBandIDValue
        statusValue = other.statusValue
        lockedValue = other.lockedValue
        completedAtValue = other.completedAtValue
        startedAtValue = other.startedAtValue
        holdStartedAtValue = other.holdStartedAtValue
    }

    /// Shows `log` instead of what the set holds, when it was logged later. Rebuilds a set that an
    /// older upload overwrote. Only logged sets change: one that was reopened stays open.
    @discardableResult
    func showLatest(_ log: SetLog) -> Bool {
        guard let current = self.log, log.completedAt.timeIntervalSince(current.completedAt) > SetLog.sameMoment else { return false }
        repsValue = log.reps
        weightTenthsPoundsValue = log.weightTenthsPounds
        completedAtValue = log.completedAt
        return true
    }

    /// Settles a set both devices logged: it shows `log`, stamped at `date`, which is after both logs,
    /// so the receipts (latest log wins) agree with the referee.
    func restamp(_ log: SetLog, at date: Date) {
        guard status == .complete else { return }
        repsValue = log.reps
        weightTenthsPoundsValue = log.weightTenthsPounds
        // Logs from versions before bands carry none, so they leave the band as it is.
        if let band = log.bandID { bandIDValue = band }
        completedAtValue = date
    }

    /// Records a log the watch made apart on a set the iPhone skipped when it finished the workout.
    /// The set stays locked, like the rest of the finished workout.
    /// - Returns: false when the set isn't a skipped one or the log has no reps.
    @discardableResult
    func takeLateLog(_ log: SetLog) -> Bool {
        guard status == .skipped, let reps = log.reps, Self.isValidReps(reps) else { return false }
        repsValue = reps
        if let weight = log.weightTenthsPounds { weightTenthsPoundsValue = weight }
        if let band = log.bandID { bandIDValue = band }
        statusValue = Status.complete
        completedAtValue = log.completedAt
        return true
    }

    /// Logged sets whose log is at least as new as `date`.
    static func logged(since date: Date, in context: ModelContext) throws -> [WorkoutSet] {
        try context.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { workoutSet in
            if let completedAt = workoutSet.completedAtValue { completedAt >= date } else { false }
        }))
    }

    /// The set logged last, if any.
    static func lastLogged(in context: ModelContext) throws -> WorkoutSet? {
        var latest = FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.completedAtValue != nil },
            sortBy: [SortDescriptor(\.completedAtValue, order: .reverse)]
        )
        latest.fetchLimit = 1
        return try context.fetch(latest).first
    }

    static func fromSnapshot(in context: ModelContext) throws -> [WorkoutSet] {
        try context.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.fromSnapshotValue }))
    }
}
