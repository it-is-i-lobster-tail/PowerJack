//
//  WorkoutExercise.swift
//  PowerJack
//
//  Created on 6/24/26.
//

import Foundation
import SwiftData
import OSLog

/// Severe pain holds an exercise until the user decides how to continue.
enum ManualCheckIn: String, Codable {
    case none
    case pending
    case resolved
}

enum ManualCheckInDecision: String, CaseIterable, Identifiable {
    /// Keep the held prescription and log it.
    case `continue`
    /// Replace the held prescription with two fresh sets.
    case reset
    /// Skip this exercise for this workout.
    case skip

    var id: Self { self }
}

@Model
final class WorkoutExercise {
    @Relationship(deleteRule: .nullify, inverse: \Exercise.workoutExercisesValue)
    private var exerciseValue: Exercise?
    // A one-time substitute for this workout only (see `WorkoutExercise+Substitute`). `exercise` stays the
    // planned exercise, so progression, later weeks and templates keep following it.
    @Relationship(deleteRule: .nullify, inverse: \Exercise.substitutedWorkoutExercisesValue)
    var substituteValue: Exercise?
    private var orderValue: Int = 0
    @Relationship(deleteRule: .cascade, inverse: \WorkoutSet.workoutExerciseValue)
    private var workoutSetsValue: [WorkoutSet]? = []
    private var statusValue: Status = Status.planned
    private var lockedValue: Bool = false
    @Relationship(deleteRule: .cascade, inverse: \ExerciseFeedback.workoutExerciseValue)
    private var feedbackValue: ExerciseFeedback?
    private var checkInValue: ManualCheckIn = ManualCheckIn.none
    private var checkInSourcePainValue: LevelOfPain?
    // Turned on from the warmup menu. Only this exercise on this program day starts on its working sets.
    private var warmupsDisabledValue: Bool = false
    // How many warmups Turn On Warmups brings back. Set when the user starts removing them.
    private var warmupRestoreCountValue: Int?
    // Shared by the exercises stacked into one superset in the template. Nil when the exercise stands alone.
    private var supersetIDValue: UUID?
    // Written with the week by its planner: reps to leave on the last set, and why the plan changed.
    private var rirTargetValue: Int?
    private var progressionCodeValue: String?
    private var progressionNoteValue: String?
    // Strengthen's slot targets: its role, R before any reps-mode offset, the offset, and the unrounded load (kg).
    private var strengthRoleValue: String?
    private var targetRepsValue: Int?
    private var repOffsetValue: Int?
    private var intendedLoadKgValue: Double?
    // The old PowerJack engine's plan for this slot: its role and tag, its TOP sets and their reps-left tap,
    // the unrounded loads it ramps from, and whether it calibrates a new anchor. Kept so older stores and synced
    // copies still load. `LiftPlanner` keeps a strength lift's max in `powerJackLoadTargetValue`.
    var powerJackRoleValue: String?
    var powerJackTagValue: String?
    var powerJackTopSetsValue: Int = 0
    var powerJackTopRIRValue: Int?
    var powerJackLoadTargetValue: Double?
    var powerJackTopLoadTargetValue: Double?
    var powerJackCalibratingValue: Bool = false
    // The planned weight × reps when it started. Nil on rows from before it existed.
    var originalWorkingVolumeValue: Int?
    // True when it started 3 weeks or more after the lift was last trained, so its first set can make the later
    // ones lighter (see `PlanReview`).
    var backFromBreakValue: Bool?
    var workoutValue: Workout?
    // The same on the iPhone and the watch (see `SyncState`). Nil on rows saved before it existed.
    var syncIDValue: UUID?
    // True when the watch made this row from the iPhone's snapshot.
    var fromSnapshotValue: Bool = false
    // A cardio step's run (see `CardioPlan`), the PowerJack Run entry handed to Wind Run, and what the run
    // did. All nil for every other exercise, and on rows saved before cardio steps existed.
    var cardioMinutesValue: Int?
    var cardioMetersValue: Double?
    var cardioWorkoutIDValue: UUID?
    var cardioWorkoutNameValue: String?
    var cardioRunIDValue: UUID?
    var cardioSecondsValue: Int?
    var cardioDistanceMetersValue: Double?
    // True once the user changes this exercise's sets by hand before its workout starts (see `noteHandChange`).
    // A rules update leaves it as it is. False on every row saved before it existed.
    private var changedByHandValue: Bool = false

    /// Working sets only. Warmups don't count toward this.
    static let maxSets = 5
    static let initialSets = 2
    static let initialWarmupSets = 2
    static let maxWarmupSets = 3
    /// Working sets can't go below this. Warmups can all be removed, which turns them off.
    static let minSets = 1

    init(
        exercise: Exercise,
        order: Int,
    ){
        self.exerciseValue = exercise
        self.orderValue = order
        self.workoutSetsValue = []
        self.statusValue = .planned
        self.lockedValue = false
        self.syncIDValue = UUID()
    }
}

//
// Public Accessors
//
extension WorkoutExercise {
    // Exercise. Optional because a synced row can arrive before its exercise.
    var exercise: Exercise? { exerciseValue }
    // Order
    var order: Int {
        get { orderValue }
        set { orderValue = newValue }
    }
    // WorkoutSets
    var workoutSets: [WorkoutSet] { (workoutSetsValue ?? []).sorted(byOrder: \.order) }
    // Warmups always come before working sets.
    var warmupSets: [WorkoutSet] { workoutSets.filter(\.isWarmup) }
    var workingSets: [WorkoutSet] { workoutSets.filter { !$0.isWarmup } }
    // Status
    var status: Status { statusValue }
    // Locked
    var locked: Bool { lockedValue }
    // Feedback
    var feedback: ExerciseFeedback? { feedbackValue }
    // Manual Check-In
    var checkIn: ManualCheckIn { checkInValue }
    var checkInSourcePain: LevelOfPain? { checkInSourcePainValue }
    // Warmups
    var warmupsDisabled: Bool { warmupsDisabledValue }
    /// The exercise done today counts time, 5 seconds a rep. See `HoldTime`.
    var isTimed: Bool { shownExercise?.isTimed == true }
    // Superset. Only exercises next to each other with the same ID count as one (see `Workout.exerciseGroups`).
    var supersetID: UUID? { supersetIDValue }
    // Progression
    var rirTarget: Int? { rirTargetValue }
    var progressionCode: String? { progressionCodeValue }
    var progressionNote: String? { progressionNoteValue }
    var strengthRole: StrengthRole? { strengthRoleValue.flatMap(StrengthRole.init(rawValue:)) }
    var targetReps: Int? { targetRepsValue }
    var repOffset: Int? { repOffsetValue }
    var intendedLoadKg: Double? { intendedLoadKgValue }
}

extension WorkoutExercise: OrderedModel {}
//
// Derived Values
//
extension WorkoutExercise {
    /// How many of the exercise's sets, warmups included, have `status`.
    func setCount(_ status: Status) -> Int {
        workoutSets.count { $0.status == status }
    }
    // Total Sets
    var totalSets: Int { workoutSetsValue?.count ?? 0 }
    /// The warmups or the working sets, in order.
    func sets(ofType type: SetType) -> [WorkoutSet] {
        type == .warmup ? warmupSets : workingSets
    }
    // Completed working sets. The only sets that count toward progression and the summary.
    var completedWorkingSets: Int {
        workingSets.count(where: { $0.status == .complete })
    }
    /// e.g. "2 of 3 sets" or "0 of 1 set".
    var workingSetsDoneText: String {
        if isCardio {
            switch status {
            case .complete: return cardioResult.map { CardioPlan.resultText(seconds: $0.seconds, meters: $0.meters, unit: .current) } ?? "Run done"
            case .skipped, .stopped: return "Skipped"
            default: return "Run in Wind Run"
            }
        }
        let count = workingSets.count
        return "\(completedWorkingSets) of \(count) \(count == 1 ? "set" : "sets")"
    }
    /// 1-based position within the set's own type, e.g. the first working set is 1 after two warmups.
    func number(of workoutSet: WorkoutSet) -> Int {
        (sets(ofType: workoutSet.setType).firstIndex { $0 === workoutSet } ?? 0) + 1
    }
    /// How many warmups the exercise has for a warmup, or working sets for a working set.
    func count(sameTypeAs workoutSet: WorkoutSet) -> Int {
        sets(ofType: workoutSet.setType).count
    }
    /// "Warmup 1 of 2" or "Set 1 of 2", counting warmups and working sets apart.
    func setText(for workoutSet: WorkoutSet) -> String {
        WorkoutActivityState.setText(
            number: number(of: workoutSet),
            count: count(sameTypeAs: workoutSet),
            isWarmup: workoutSet.isWarmup
        )
    }
    var checkInPending: Bool { checkInValue == .pending }
    /// The type of the program this exercise belongs to, which picks its feedback and progression.
    var templateType: TemplateType? { workoutValue?.programWeekValue?.programValue?.templateType }
    var programWeek: ProgramWeek? { workoutValue?.programWeekValue }
    // Complete, skipped, or stopped.
    var isFinished: Bool { status.isFinished }
    /// Every working set is done and rated, or the exercise was skipped. It stays open until the workout finishes,
    /// so the lifter can still go back and add a set.
    var isDone: Bool {
        isFinished || (allSetsDone() && !needsFeedback)
    }
    // Every set is logged but the user has not rated the exercise yet, or has logged more working sets
    // since they last rated it, so the rating no longer covers all the work.
    var needsFeedback: Bool {
        (status == .active || status == .skipped) &&
            allSetsDone() &&
            completedWorkingSets > 0 &&
            feedbackValue?.covers(completedSets: completedWorkingSets) != true
    }
    /// A set was logged, or the exercise was finished or skipped. Edit Days never takes it out of a workout in progress.
    var hasLoggedWork: Bool {
        status == .complete || status == .skipped || hasLoggedSets
    }
    /// At least one set, warmup or working, is logged.
    var hasLoggedSets: Bool { workoutSets.contains { $0.status == .complete } }
    // Every working set is complete or skipped. Warmups are optional and don't count.
    func allSetsDone() -> Bool {
        let sets = workingSets
        return !sets.isEmpty && sets.allSatisfy(\.isDone)
    }
    /// Disabled warmups stay out of sight, even ones logged before they were turned off.
    var showsWarmups: Bool {
        !warmupsDisabledValue && !warmupSets.isEmpty && !isTimed
    }
    /// Every warmup is complete or skipped.
    var warmupsDone: Bool {
        let sets = warmupSets
        return !sets.isEmpty && sets.allSatisfy(\.isDone)
    }
}

//
// Mutations
//
extension WorkoutExercise {
    func complete() {
        guard
            !lockedValue,
            status == .active
        else {
            Logger.workoutExercise.warning("Cannot complete a locked WorkoutExercise.")
            return
        }
        statusValue = Status.complete
        lockedValue = true
        Logger.workoutExercise.debug("WorkoutExercise completed")
    }
    /// Marks a cardio step done with the run Wind Run saved. The step takes its first result only. A step the
    /// workout's finish skipped takes it too, since the run was saved before then (`PowerJackRun.merged` decided
    /// that), and counts as done in that finished workout. Nothing else about the workout changes.
    func completeCardio(seconds: Int, meters: Double) {
        guard isCardio, cardioSecondsValue == nil, status != .planned else { return }
        cardioSecondsValue = max(0, seconds)
        cardioDistanceMetersValue = max(0, meters)
        statusValue = Status.complete
        lockedValue = true
        TraceLog.record(.workout, "Cardio done: \(seconds) s")
    }
    func stop() {
        guard
            !lockedValue,
            status.isOpen
        else {
            Logger.workoutExercise.warning("Cannot stop a locked WorkoutExercise.")
            return
        }
        statusValue = Status.stopped
        lockedValue = true
        Logger.workoutExercise.debug("WorkoutExercise stopped")
    }
    func skip() {
        guard
            !lockedValue,
            status.isOpen
        else {
            Logger.workoutExercise.warning("Cannot skip a locked WorkoutExercise.")
            return
        }
        statusValue = Status.skipped
        lockedValue = true
        Logger.workoutExercise.debug("WorkoutExercise skipped")
        TraceLog.record(.workout, "Skipped \(traceDescription)")
    }
    func start() {
        guard
            statusValue == .planned
        else {
            Logger.workoutExercise.warning("Can only start a WorkoutExercise that is in the planned state.")
            return
        }
        originalWorkingVolumeValue = prescribedVolume
        statusValue = Status.active
        Logger.workoutExercise.debug("WorkoutExercise started")
    }
    func completeAndCascade() {
        complete()
        for workoutSet in workoutSets {
            // A warmup left unlogged is skipped, not marked done.
            if workoutSet.isWarmup && workoutSet.status == .active {
                workoutSet.skip()
            } else {
                workoutSet.completeAndLock()
            }
        }
        // An exercise skipped mid-workout stays open until the workout ends, then locks with it.
        lockedValue = true
    }
    func stopAndCascade() {
        stop()
        for workoutSet in workoutSets {
            workoutSet.stop()
        }
    }
    func skipAndCascade() {
        skip()
        for workoutSet in workoutSets {
            workoutSet.skip()
        }
    }
    /// Undoes Skip Workout or a program's stop. Both lock the exercises they end, so one skipped earlier with
    /// Skip Exercise (still open) stays skipped. Warmups passed over by a logged working set stay skipped too.
    func reopenWithWorkout() {
        guard statusValue == .skipped || statusValue == .stopped, lockedValue else { return }
        statusValue = Status.active
        lockedValue = false
        unskipSets()
        Logger.workoutExercise.debug("WorkoutExercise unskipped")
    }
    /// Skip Exercise can be undone until the workout finishes and locks the exercise.
    var canRestoreSkipped: Bool { statusValue == .skipped && !lockedValue }
    /// Undoes Skip Exercise. Sets logged before the skip keep what was logged.
    func restoreSkipped() {
        guard canRestoreSkipped else {
            Logger.workoutExercise.warning("Can only restore a skipped WorkoutExercise that is still open.")
            return
        }
        statusValue = Status.active
        unskipSets()
        Logger.workoutExercise.debug("WorkoutExercise restored")
        TraceLog.record(.workout, "Restored \(traceDescription)")
    }
    /// Warmups passed over by a logged working set stay skipped.
    private func unskipSets() {
        let keepsWarmupsSkipped = completedWorkingSets > 0
        for workoutSet in workoutSets where workoutSet.status == .skipped {
            if workoutSet.isWarmup && keepsWarmupsSkipped { continue }
            workoutSet.unskip()
        }
    }
    /// Back to planned, as if its workout never started. A check-in it answered is asked again.
    func resetToPlanned() {
        statusValue = Status.planned
        lockedValue = false
        if checkInValue == .resolved {
            checkInValue = .pending
            lockedValue = true
        }
        for workoutSet in workoutSets {
            workoutSet.resetToPlanned()
        }
        Logger.workoutExercise.debug("WorkoutExercise reset to planned")
    }
    func startAndCascade() {
        guard checkInValue != .pending else {
            // Stays planned and locked until `resolveCheckIn` runs.
            lockedValue = true
            Logger.workoutExercise.debug("WorkoutExercise waiting on manual check-in")
            return
        }
        start()

        for workoutSet in workoutSets {
            workoutSet.start()
        }
    }
    func addSet(
        type: SetType = .working,
        plannedReps: Int? = nil,
        plannedWeightTenthsPounds: Int? = nil
    ) -> WorkoutSet? {
        guard
            !lockedValue,
            canAddSet(type: type)
        else {
            Logger.workoutExercise.warning("Unable to add WorkoutSet to WorkoutExercise. Max sets exceeded or workoutExercise is locked.")
            return nil
        }

        // One more set after "Skip Exercise" puts the exercise back in progress.
        if statusValue == .skipped {
            statusValue = .active
        }
        let lastSet = sets(ofType: type).last
        let newSet = WorkoutSet(
            order: nextSetOrder,
            setType: type,
            plannedReps: plannedReps,
            plannedWeightTenthsPounds: plannedWeightTenthsPounds ?? lastSet?.weightTenthsPounds,
        )
        append(newSet)
        // A set added to a substitute reads as one more of the planned exercise's sets.
        if substituteValue != nil {
            newSet.keepOriginalPlannedWeight(lastSet?.originalPlannedWeightTenthsPounds)
            newSet.keepOriginalPlannedBand(lastSet?.originalPlannedBandID)
        }
        // A new band set starts on the band of the set before it, as a new set starts on its weight.
        if shownExercise?.usesBands == true {
            newSet.bandPlannedID = lastSet?.upcomingBandID
        }
        // Sets of an upcoming workout stay planned until the workout starts. Started once it's in the
        // exercise, so a loadable bodyweight set starts at bodyweight.
        if status != .planned {
            newSet.start()
        }
        Logger.workoutExercise.debug("Added new WorkoutSet to WorkoutExercise")
        TraceLog.record(.workout, "Added a \(type.rawValue) set to \(traceDescription)")
        return newSet
    }
    /// Adds a warmup from the set menu. Turns warmups back on for this exercise on this day.
    @discardableResult
    func addWarmupSet() -> WorkoutSet? {
        guard !lockedValue else {
            Logger.workoutExercise.warning("Cannot add a warmup to a locked WorkoutExercise.")
            return nil
        }
        warmupsDisabledValue = false
        warmupRestoreCountValue = nil
        return addSet(type: .warmup)
    }
    /// Adds a set that stays planned until the workout starts. Used for generated weeks. A band exercise's
    /// planned weight is a band rung, which becomes the planned band.
    @discardableResult
    func addPlannedSet(
        type: SetType = .working,
        plannedReps: Int?,
        plannedWeightTenthsPounds: Int?
    ) -> WorkoutSet? {
        guard
            status == .planned,
            canAddSet(type: type)
        else {
            Logger.workoutExercise.warning("Unable to add planned WorkoutSet. Max sets exceeded or WorkoutExercise already started.")
            return nil
        }
        let load = plannedLoad(plannedWeightTenthsPounds)
        let newSet = WorkoutSet(
            order: nextSetOrder,
            setType: type,
            plannedReps: plannedReps,
            plannedWeightTenthsPounds: load.weightTenthsPounds
        )
        newSet.bandPlannedID = load.bandID
        append(newSet)
        return newSet
    }
    /// After every set, even when a removed warmup left a gap: an order shared with another set would
    /// sort the two by model identity, which can put a new set ahead of the planned ones.
    private var nextSetOrder: Int { (workoutSets.last?.order ?? -1) + 1 }
    /// Keeps warmups ahead of working sets, so a warmup added mid-exercise slots in before them.
    private func append(_ newSet: WorkoutSet) {
        workoutSetsValue = (workoutSetsValue ?? []) + [newSet]
        for (index, workoutSet) in (warmupSets + workingSets).enumerated() {
            workoutSet.order = index
        }
    }
    /// Adds the warmup sets every exercise starts with. Call before adding working sets.
    func addWarmupSets() {
        for _ in 0..<Self.initialWarmupSets where canAddSet(type: .warmup) {
            _ = addSet(type: .warmup)
        }
    }
    /// Warmups are capped at `maxWarmupSets` and left out while they're disabled. A timed hold has none.
    /// Working sets are capped at `maxSets`.
    func canAddSet(type: SetType) -> Bool {
        switch type {
        case .warmup: warmupSets.count < Self.maxWarmupSets && !warmupsDisabledValue && !isTimed
        case .working: workingSets.count < Self.maxSets
        }
    }
    /// Completes one of this exercise's sets. Completing the first working set skips the warmups
    /// still to do, so the workout moves on to the next working set instead of back to them.
    /// Every log writes a `SetReceipt` naming the device it was made on.
    func completeSet(_ workoutSet: WorkoutSet, at date: Date = .now, on device: String = SyncDevice.current) {
        // Logging a set also ends a pause.
        workoutSet.complete(at: date, startedAt: workoutValue?.setClockStart(loggedAt: date))
        if workoutSet.status == .complete {
            modelContext?.insert(SetReceipt(for: workoutSet, device: device))
            easeLaterSets(after: workoutSet, was: nil, now: workoutSet.reps)
        }
        guard
            !workoutSet.isWarmup,
            workoutSet.status == .complete,
            completedWorkingSets == 1
        else { return }
        skipWarmups()
    }
    /// Skips the warmups still to do. Logged warmups keep what was logged.
    func skipWarmups() {
        guard !lockedValue else {
            Logger.workoutExercise.warning("Cannot skip warmups of a locked WorkoutExercise.")
            return
        }
        for warmup in warmupSets where !warmup.isDone {
            warmup.skip()
        }
    }
    /// Skips the sets still to do. Unlike `skip()`, the exercise stays open until the workout finishes,
    /// so a set can still be added back.
    func skipRemainingSets() {
        guard !lockedValue, status == .active || status == .skipped else {
            Logger.workoutExercise.warning("Cannot skip the remaining sets of a locked or planned WorkoutExercise.")
            return
        }
        statusValue = Status.skipped
        for workoutSet in workoutSets where !workoutSet.isDone {
            workoutSet.skip()
        }
    }
    /// Turns warmups off for this exercise on this program day and drops the ones not yet logged.
    /// The same day in later weeks starts on the working sets. Other days keep their warmups.
    func disableWarmups() {
        guard !lockedValue else {
            Logger.workoutExercise.warning("Cannot disable warmups of a locked WorkoutExercise.")
            return
        }
        rememberWarmupCount()
        warmupsDisabledValue = true
        for warmup in warmupSets where !warmup.isDone {
            deleteSet(warmup)
        }
    }
    /// Turns warmups back on for this exercise on this day and brings back as many as there were
    /// before they were removed or disabled, or the usual starting count if there were none.
    func enableWarmups() {
        guard !lockedValue else {
            Logger.workoutExercise.warning("Cannot enable warmups of a locked WorkoutExercise.")
            return
        }
        warmupsDisabledValue = false
        let count = warmupRestoreCountValue ?? Self.initialWarmupSets
        warmupRestoreCountValue = nil
        while warmupSets.count < count, addSet(type: .warmup) != nil {}
    }
    /// Keeps the count from before the first removal, so removing warmups one by one restores them all.
    private func rememberWarmupCount() {
        if warmupRestoreCountValue == nil, !warmupSets.isEmpty {
            warmupRestoreCountValue = warmupSets.count
        }
    }
    /// Carries a day's disabled warmups into the same day of a newly built week. Call before adding sets.
    func inheritWarmupsDisabled(from source: WorkoutExercise) {
        warmupsDisabledValue = source.warmupsDisabledValue
    }
    /// Stacks a planned exercise into the template's superset. Call before the workout starts.
    /// Changes while the exercise is planned, or while its workout is in progress (Edit Days). Logged sets stay as they are.
    func setSuperset(_ supersetID: UUID?) {
        guard status == .planned || workoutValue?.status == .active else {
            Logger.workoutExercise.warning("Can only set the superset of a planned WorkoutExercise or one in a workout in progress.")
            TraceLog.record(.workout, "Refused superset change for \(traceDescription): workout not planned or in progress")
            return
        }
        supersetIDValue = supersetID
    }
    /// Carries a day's superset into the same day of a newly built week.
    func inheritSuperset(from source: WorkoutExercise) {
        setSuperset(source.supersetIDValue)
    }
    /// Records the planner's effort target and reason line on a planned exercise.
    func setProgression(rirTarget: Int?, code: String?, note: String?) {
        guard status == .planned else {
            Logger.workoutExercise.warning("Can only set the progression of a planned WorkoutExercise.")
            TraceLog.record(.workout, "Refused progression for \(traceDescription): not planned")
            return
        }
        rirTargetValue = rirTarget
        progressionCodeValue = code
        progressionNoteValue = note
        TraceLog.record(.workout, "Progression for \(traceDescription): \(code ?? "no code"), reps left target \(rirTarget.map(String.init) ?? "none")")
    }
    /// Records a strength lift's one-rep max and plan lines once the lifter confirms the max, which can be
    /// during the workout, before any set is logged (see `WorkoutExercise+Lift`).
    func setConfirmedLiftPlan(maxPounds: Double?, code: String, note: String?) {
        guard !hasLoggedSets, !isFinished else {
            Logger.workoutExercise.warning("Can only confirm the max of a lift with nothing logged.")
            return
        }
        progressionCodeValue = code
        progressionNoteValue = note
        powerJackLoadTargetValue = maxPounds
        TraceLog.record(.workout, "Confirmed max for \(traceDescription): \(maxPounds.map { "\(Int($0)) lb" } ?? "by feel")")
    }
    /// The line that says where a new lift's suggested weights came from (see `StartingWeights`). It can be
    /// written during the workout, for an exercise added or changed before anything is logged.
    func setStartingNote(_ note: String?) {
        guard !hasLoggedSets, !isFinished else { return }
        progressionNoteValue = note
    }
    /// Records Strengthen's slot targets on a planned exercise. A priority lift's first working set is its top set,
    /// rated on its own like a PowerJack TOP set, so it shares those fields.
    func setStrengthTargets(role: StrengthRole, reps: Int?, repOffset: Int?, intendedLoadKg: Double?, topSets: Int = 0) {
        guard status == .planned else {
            Logger.workoutExercise.warning("Can only set the targets of a planned WorkoutExercise.")
            return
        }
        strengthRoleValue = role.rawValue
        targetRepsValue = reps
        repOffsetValue = repOffset
        intendedLoadKgValue = intendedLoadKg
        powerJackTopSetsValue = topSets
        powerJackTopRIRValue = nil
    }
    /// Clears what a planner wrote on a planned exercise, before it plans the exercise again. Sets stay.
    /// A check-in comes back if the planner still asks for one.
    func clearPlannedProgression() {
        guard status == .planned else {
            Logger.workoutExercise.warning("Can only clear the progression of a planned WorkoutExercise.")
            return
        }
        clearPlan()
        changedByHandValue = false
        if checkInValue == .pending {
            checkInValue = .none
            checkInSourcePainValue = nil
            lockedValue = false
        }
    }
    /// Records a change the user made by hand to an exercise whose workout hasn't started: sets added or
    /// removed, warmups turned off or on, the exercise changed or subbed.
    func noteHandChange() {
        guard status == .planned else { return }
        changedByHandValue = true
    }
    /// True during a rules update (see `Program.updateToCurrentRules`): planners then skip exercises the
    /// user changed by hand. Reset Progression runs without it and replans them too.
    @TaskLocal static var keepingHandChanges = false
    /// Whether a planner replanning this exercise's week should leave it as it is.
    var keepsHandChanges: Bool { changedByHandValue && Self.keepingHandChanges }
    /// Forgets what a planner wrote for this slot: its effort target, reason line, and Strengthen and PowerJack targets.
    private func clearPlan() {
        originalWorkingVolumeValue = nil
        backFromBreakValue = nil
        rirTargetValue = nil
        progressionCodeValue = nil
        progressionNoteValue = nil
        strengthRoleValue = nil
        targetRepsValue = nil
        repOffsetValue = nil
        intendedLoadKgValue = nil
        clearPowerJackPlan()
    }
    /// Replaces a planned exercise's warmups. Working sets stay.
    func replacePlannedWarmups(_ sets: [(reps: Int?, weightTenthsPounds: Int?)]) {
        guard status == .planned else {
            Logger.workoutExercise.warning("Can only replace the warmups of a planned WorkoutExercise.")
            return
        }
        for warmup in warmupSets {
            deleteSet(warmup)
        }
        // Disabled warmups stay off, and a timed hold has none (see `canAddSet`).
        for set in sets where canAddSet(type: .warmup) {
            addPlannedSet(type: .warmup, plannedReps: set.reps, plannedWeightTenthsPounds: set.weightTenthsPounds)
        }
    }
    /// Replaces a planned exercise's working sets. Warmups stay.
    func replacePlannedWorkingSets(_ sets: [(reps: Int?, weightTenthsPounds: Int?)]) {
        guard status == .planned else {
            Logger.workoutExercise.warning("Can only replace the sets of a planned WorkoutExercise.")
            TraceLog.record(.workout, "Refused new sets for \(traceDescription): not planned")
            return
        }
        backFromBreakValue = nil
        let before = workingSets.map { TraceLog.load(tenthsPounds: $0.weightTenthsPlannedPounds, reps: $0.repsPlanned) }
        let after = sets.map { TraceLog.load(tenthsPounds: $0.weightTenthsPounds, reps: $0.reps) }
        TraceLog.record(.workout, "Replanned \(traceDescription): \(before.joined(separator: ", ")) → \(after.joined(separator: ", "))")
        for workingSet in workingSets {
            deleteSet(workingSet)
        }
        for set in sets {
            addPlannedSet(plannedReps: set.reps, plannedWeightTenthsPounds: set.weightTenthsPounds)
        }
    }
    /// Holds this planned exercise behind a manual check-in (pain was severe last time).
    func requireCheckIn(sourcePain: LevelOfPain) {
        guard status == .planned else {
            Logger.workoutExercise.warning("Can only require a check-in on a planned WorkoutExercise.")
            return
        }
        checkInValue = .pending
        checkInSourcePainValue = sourcePain
        lockedValue = true
    }
    func resolveCheckIn(_ decision: ManualCheckInDecision) {
        guard checkInValue == .pending else {
            Logger.workoutExercise.warning("WorkoutExercise does not need a manual check-in.")
            return
        }
        checkInValue = .resolved
        lockedValue = false

        switch decision {
        case .continue:
            startAndCascade()
        case .reset:
            deleteAllSets()
            startAndCascade()
            addInitialSets()
        case .skip:
            skipAndCascade()
        }
        Logger.workoutExercise.info("Resolved manual check-in for \(self.exercise?.exerciseName ?? "an exercise")")
    }
    /// At least one working set always stays. Every warmup can go.
    /// Only a last set with nothing logged can go, so Remove Last Set never throws away a logged set.
    func canRemoveSet(type: SetType) -> Bool {
        let sameType = sets(ofType: type)
        guard !lockedValue, let last = sameType.last, last.status != .complete else { return false }
        return type == .warmup || sameType.count > Self.minSets
    }
    /// Removes the last set of `type`. Sets of the other type stay.
    /// Removing the last warmup turns warmups off, and Turn On Warmups brings them all back.
    func removeLastSet(type: SetType = .working) {
        guard canRemoveSet(type: type), let lastSet = sets(ofType: type).last else {
            Logger.workoutExercise.warning("Cannot remove a logged set, a set from a locked WorkoutExercise, or its last working set.")
            return
        }
        Logger.workoutExercise.info("Removing set from WorkoutExercise \(self.exercise?.exerciseName ?? "an exercise")")
        TraceLog.record(.workout, "Removing \(lastSet.traceDescription) from \(traceDescription)")
        if type == .warmup { rememberWarmupCount() }
        deleteSet(lastSet)
        if type == .warmup, warmupSets.isEmpty {
            warmupsDisabledValue = true
        }
    }
    /// Takes `workoutSet` out of the exercise and deletes its row too, so it doesn't linger (or sync) as an orphan.
    private func deleteSet(_ workoutSet: WorkoutSet) {
        workoutSetsValue?.removeAll { $0 === workoutSet }
        modelContext?.delete(workoutSet)
    }
    private func deleteAllSets() {
        let sets = workoutSets
        workoutSetsValue = []
        for workoutSet in sets {
            modelContext?.delete(workoutSet)
        }
    }
    func changeExercise(newExercise: Exercise) {
        guard !lockedValue else {
            Logger.workoutExercise.warning("Cannot change Exercise of locked WorkoutExercise")
            return
        }
        Logger.workoutExercise.info("Changing \(self.exercise?.exerciseName ?? "an exercise") to \(newExercise.exerciseName) and resetting progression.")
        TraceLog.record(.workout, "Changing \(traceDescription) to \(newExercise.traceName)")
        exerciseValue = newExercise
        substituteValue = nil
        // A replacement is a new exercise, so it starts with warmups again.
        warmupsDisabledValue = false
        warmupRestoreCountValue = nil
        // A check-in belongs to the exercise that caused the pain, not to its replacement.
        checkInValue = .none
        checkInSourcePainValue = nil
        // So was the old exercise's plan.
        clearPlan()
        deleteAllSets()
        addInitialSets()
        suggestStartingWeights()
    }
    /// Adds the warmups and working sets every exercise starts with.
    func addInitialSets() {
        // A cardio step is a run in Wind Run, with no sets.
        guard !isCardio else { return }
        addWarmupSets()
        for _ in 0..<Self.initialSets {
            _ = addSet()
        }
    }
    /// Points a row at the surviving copy of a duplicated catalog exercise. Logged sets are kept.
    /// A substitute that is now the planned exercise itself is no substitute any more.
    func replaceDuplicateExercise(with survivor: Exercise) {
        exerciseValue = survivor
        if substituteValue === survivor { substituteValue = nil }
    }
    func replaceDuplicateSubstitute(with survivor: Exercise) {
        substituteValue = exerciseValue === survivor ? nil : survivor
    }
    /// Copies a weight entered on `workoutSet` down the later sets of the same type that still hold
    /// `previousWeight`, what `workoutSet` held before: empty sets, or ones it carried to as the weight was typed.
    /// It stops at the first set that's done or has a weight of its own, and warmup weights never reach working sets.
    func applyWeight(_ weightTenthsPounds: Int?, after workoutSet: WorkoutSet, replacing previousWeight: Int?) {
        guard weightTenthsPounds != previousWeight else { return }
        for laterSet in workoutSets where laterSet.order > workoutSet.order && laterSet.setType == workoutSet.setType {
            guard laterSet.status == .active, laterSet.weightTenthsPounds == previousWeight else { return }
            laterSet.weightTenthsPounds = weightTenthsPounds
        }
    }
    /// Feedback is recorded once every set is done, including after "Skip Exercise". It remembers how many
    /// working sets were complete, so logging more afterwards asks again. A new answer replaces the old one.
    func addFeedback(feedback: ExerciseFeedback) {
        guard allSetsDone(), status == .active || status == .skipped else {
            Logger.workoutExercise.debug("Cannot add feedback before every set is done")
            return
        }
        feedback.recordCompletedSets(completedWorkingSets)
        if let previous = feedbackValue, previous !== feedback {
            feedbackValue = nil
            modelContext?.delete(previous)
        }
        feedbackValue = feedback
    }

    /// Saves the lifter's answers to the feedback questions, with the top set's rating when it was asked.
    /// The first answer stands: one from the other device that lands later never replaces it. Once more working
    /// sets are logged the exercise asks again, and that answer replaces the earlier one.
    /// - Returns: false when the exercise wasn't waiting on feedback, e.g. it was answered on the other device.
    @discardableResult
    func answerFeedback(_ feedback: ExerciseFeedback, topSet: RepsInReserve?) -> Bool {
        guard needsFeedback else {
            Logger.workoutExercise.info("Feedback was already answered or isn't needed yet")
            return false
        }
        if let topSet, topSets > 0 {
            // Keep the rating from an older companion, without replanning any sets.
            powerJackTopRIRValue = topSet.rawValue
        }
        addFeedback(feedback: feedback)
        TraceLog.record(.workout, "Answered feedback for \(traceDescription)")
        return true
    }
}

//
// Sync
//
extension WorkoutExercise {
    var syncID: UUID? { syncIDValue }
    var isFromSnapshot: Bool { fromSnapshotValue }

    /// Gives this row and its sets sync IDs, for rows saved before they existed. Only the iPhone does this.
    func assignSyncIDs() {
        if syncIDValue == nil { syncIDValue = UUID() }
        exercise?.assignSyncID()
        for workoutSet in workoutSets {
            workoutSet.assignSyncID()
        }
    }

    var syncState: WorkoutExerciseState? {
        guard let syncIDValue else { return nil }
        return WorkoutExerciseState(
            syncID: syncIDValue,
            exerciseKey: exerciseValue?.syncKey,
            substituteKey: substituteValue?.syncKey,
            order: orderValue,
            status: statusValue,
            locked: lockedValue,
            feedback: feedbackValue?.syncState,
            checkIn: checkInValue,
            checkInSourcePain: checkInSourcePainValue,
            warmupsDisabled: warmupsDisabledValue,
            warmupRestoreCount: warmupRestoreCountValue,
            supersetID: supersetIDValue,
            rirTarget: rirTargetValue,
            progressionCode: progressionCodeValue,
            progressionNote: progressionNoteValue,
            strengthRole: strengthRoleValue,
            targetReps: targetRepsValue,
            repOffset: repOffsetValue,
            intendedLoadKg: intendedLoadKgValue,
            powerJackRole: powerJackRoleValue,
            powerJackTag: powerJackTagValue,
            powerJackTopSets: powerJackTopSetsValue,
            powerJackTopRIR: powerJackTopRIRValue,
            powerJackLoadTarget: powerJackLoadTargetValue,
            powerJackTopLoadTarget: powerJackTopLoadTargetValue,
            powerJackCalibrating: powerJackCalibratingValue,
            originalWorkingVolume: originalWorkingVolumeValue,
            backFromBreak: backFromBreakValue,
            sets: workoutSets.compactMap(\.syncState)
        )
    }

    /// A row the watch makes for an exercise it hasn't got yet. Its sets are added by the caller.
    convenience init(snapshot state: WorkoutExerciseState, exercise: Exercise) {
        self.init(exercise: exercise, order: state.order)
        fromSnapshotValue = true
    }

    /// Makes this row match the iPhone's copy of it. Sets are matched by the caller.
    func apply(_ state: WorkoutExerciseState, exercise: Exercise?, substitute: Exercise?) {
        set(\.syncIDValue, state.syncID)
        if let exercise, exerciseValue !== exercise { exerciseValue = exercise }
        if substituteValue !== substitute { substituteValue = substitute }
        set(\.orderValue, state.order)
        set(\.statusValue, state.status)
        set(\.lockedValue, state.locked)
        if let feedback = state.feedback {
            if let feedbackValue {
                feedbackValue.apply(feedback)
            } else {
                feedbackValue = ExerciseFeedback(snapshot: feedback)
            }
        } else if let feedbackValue {
            self.feedbackValue = nil
            modelContext?.delete(feedbackValue)
        }
        set(\.checkInValue, state.checkIn)
        set(\.checkInSourcePainValue, state.checkInSourcePain)
        set(\.warmupsDisabledValue, state.warmupsDisabled)
        set(\.warmupRestoreCountValue, state.warmupRestoreCount)
        set(\.supersetIDValue, state.supersetID)
        set(\.rirTargetValue, state.rirTarget)
        set(\.progressionCodeValue, state.progressionCode)
        set(\.progressionNoteValue, state.progressionNote)
        set(\.strengthRoleValue, state.strengthRole)
        set(\.targetRepsValue, state.targetReps)
        set(\.repOffsetValue, state.repOffset)
        set(\.intendedLoadKgValue, state.intendedLoadKg)
        set(\.powerJackRoleValue, state.powerJackRole)
        set(\.powerJackTagValue, state.powerJackTag)
        set(\.powerJackTopSetsValue, state.powerJackTopSets)
        set(\.powerJackTopRIRValue, state.powerJackTopRIR)
        set(\.powerJackLoadTargetValue, state.powerJackLoadTarget)
        set(\.powerJackTopLoadTargetValue, state.powerJackTopLoadTarget)
        set(\.powerJackCalibratingValue, state.powerJackCalibrating)
        set(\.originalWorkingVolumeValue, state.originalWorkingVolume)
        set(\.backFromBreakValue, state.backFromBreak)
    }

    func attach(_ workoutSet: WorkoutSet) {
        workoutSetsValue = (workoutSetsValue ?? []) + [workoutSet]
    }

    func detach(_ workoutSet: WorkoutSet) {
        workoutSetsValue?.removeAll { $0 === workoutSet }
    }

    /// Folds another copy of this exercise into it: its sets merge or move over, and whatever it got
    /// further with (status, feedback, a check-in answer) is kept.
    func merge(_ other: WorkoutExercise, matching: SyncMatch) {
        if other.statusValue.progress > statusValue.progress {
            statusValue = other.statusValue
            lockedValue = other.lockedValue
        }
        if feedbackValue == nil, let feedback = other.feedbackValue {
            other.feedbackValue = nil
            feedbackValue = feedback
        }
        if checkInValue == .pending, other.checkInValue == .resolved {
            checkInValue = .resolved
        }
        if originalWorkingVolumeValue == nil { originalWorkingVolumeValue = other.originalWorkingVolumeValue }
        if backFromBreakValue == nil { backFromBreakValue = other.backFromBreakValue }
        if powerJackTopRIRValue == nil {
            powerJackTopRIRValue = other.powerJackTopRIRValue
        }
        if substituteValue == nil {
            substituteValue = other.substituteValue
        }
        SyncMerge.fold(
            other.workoutSets,
            into: workoutSets,
            key: { matching == .syncID ? $0.syncID.map(AnyHashable.init) : AnyHashable("\($0.setType.rawValue)-\($0.order)") },
            merge: { $0.merge($1) },
            move: { other.detach($0); self.attach($0) }
        )
    }

    static func fromSnapshot(in context: ModelContext) throws -> [WorkoutExercise] {
        try context.fetch(FetchDescriptor<WorkoutExercise>(predicate: #Predicate { $0.fromSnapshotValue }))
    }
}
