//
//  Exercise.swift
//  PowerJack
//
//  Created on 6/25/26.
//

import Foundation
import SwiftData

let maxExerciseNameLengthInput: Int = 30
let maxSecondaryMuscles: Int = 4

@Model
final class Exercise {
    var customEquipmentName: String?
    var equipmentDisplayName: String { customEquipmentName ?? equipment.displayName }
    var movementPattern: MovementPattern?
    var executionStyle: ExecutionStyle?
    @Relationship(deleteRule: .cascade, inverse: \ExerciseJointAction.exercise)
    var jointActions: [ExerciseJointAction]? = []

    var catalogID: String? = nil
    var exerciseName: String = ""
    // Read and written through `equipment`. Never holds `.loadableBodyweight` or `.bands`, which versions before
    // them can't read: those exercises store `.bodyweight` with `addsToBodyweightValue` or `usesBandsValue`,
    // so older ones see bodyweight.
    private var exerciseEquipment: Equipment = Equipment.barbell
    // Keep these original fields readable by earlier versions. See `primaryMuscle`.
    private var primaryMuscleFocus: Muscle = Muscle.chest
    private var primaryIsAdductorsValue: Bool = false
    private var secondaryMusclesValue: [Muscle] = []
    private var secondaryMuscleNamesValue: [String]? = nil
    var userCreatedValue: Bool = false
    // Older stores can contain user-created versions of the two lifts the catalog adopted.
    // A custom lift created today keeps its own identity even if its name matches either one.
    var keepsCustomIdentity: Bool = false
    // Rows that use this exercise. Kept so CloudKit has both sides of each link.
    var templateExercisesValue: [TemplateExercise]? = []
    var workoutExercisesValue: [WorkoutExercise]? = []
    // Workout rows this exercise stood in for as a one-time substitute.
    var substitutedWorkoutExercisesValue: [WorkoutExercise]? = []
    // Rows stored before this field existed read as the oldest, so catalog dedupe keeps them.
    var createdAtValue: Date = Date.distantPast
    // Hypertrophy rep range used by the progression engine.
    var minRepsValue: Int = Exercise.defaultMinReps
    var maxRepsValue: Int = Exercise.defaultMaxReps
    // Picks the rest between sets. The default lets older stores migrate.
    @Attribute(originalName: "fatigueValue")
    var fatigueLevelValue: FatigueLevel = Exercise.defaultFatigueLevel
    // Seconds of rest that replace the fatigue level's rest. Nil uses the fatigue level.
    var customRestTimeValue: Int? = nil
    // No longer read: warmups are now turned off per program day (`WorkoutExercise.warmupsDisabled`).
    // Kept so the synced CloudKit schema only ever grows.
    var warmupDisabledValue: Bool = false
    // Names the lifter's own exercises the same on the iPhone and the watch (built-ins use `catalogID`).
    var syncIDValue: UUID?
    // True when the watch made this row from the iPhone's snapshot.
    var fromSnapshotValue: Bool = false
    // True for `.loadableBodyweight`. See `exerciseEquipment`.
    private var addsToBodyweightValue: Bool = false
    // True for `.bands`. See `exerciseEquipment`.
    private var usesBandsValue: Bool = false
    // When the lifter archived their own exercise: search and pickers hide it, its history stays.
    // Nil for every row saved before this field existed, so old stores load as not archived.
    var archivedAtValue: Date? = nil
    // True for timed sets, such as planks: each set's reps are 5 seconds held. See `HoldTime`.
    // Defaults to false, so older stores and older versions read every exercise as counting reps.
    private var timedValue: Bool = false
    // The one-rep max (pounds) the lifter entered, and when. It's the lift's max until a strength session
    // started after it (see `LiftMax`). Nil for every row saved before these fields existed.
    var enteredMaxPoundsValue: Double? = nil
    var enteredMaxAtValue: Date? = nil

    static let defaultMinReps = 5
    // No exercise can set a minimum rep target below this.
    static let minRepsAllowed = 5
    // No exercise can set a maximum rep target above this.
    static let maxRepsAllowed = 30
    static let defaultFatigueLevel = FatigueLevel.moderate
    static let defaultMaxReps = defaultFatigueLevel.defaultMaxReps

    init(
        exerciseName: String,
        exerciseEquipment: Equipment,
        primaryMuscleFocus: Muscle,
        secondaryMuscles: [Muscle] = [],
        userCreated: Bool = false,
        minReps: Int = Exercise.defaultMinReps,
        maxReps: Int? = nil,
        fatigueLevel: FatigueLevel = Exercise.defaultFatigueLevel
    ) {
        self.exerciseName = exerciseName
        self.exerciseEquipment = exerciseEquipment.stored
        self.addsToBodyweightValue = exerciseEquipment == .loadableBodyweight
        self.usesBandsValue = exerciseEquipment == .bands
        self.primaryMuscleFocus = primaryMuscleFocus.legacyGroup
        self.primaryIsAdductorsValue = primaryMuscleFocus == .adductors
        self.secondaryMusclesValue = secondaryMuscles.legacyGroups
        self.secondaryMuscleNamesValue = secondaryMuscles.detailedGroupNames
        self.userCreatedValue = userCreated
        self.keepsCustomIdentity = userCreated
        self.minRepsValue = minReps
        self.maxRepsValue = maxReps ?? fatigueLevel.defaultMaxReps
        self.fatigueLevelValue = fatigueLevel
        self.createdAtValue = .now
    }
}

//
// Public
//
extension Exercise {
    var equipment: Equipment {
        get {
            guard exerciseEquipment == .bodyweight else { return exerciseEquipment }
            return addsToBodyweightValue ? .loadableBodyweight : usesBandsValue ? .bands : .bodyweight
        }
        set {
            exerciseEquipment = newValue.stored
            addsToBodyweightValue = newValue == .loadableBodyweight
            usesBandsValue = newValue == .bands
        }
    }
    var primaryMuscle: Muscle {
        get { primaryIsAdductorsValue && primaryMuscleFocus == .quads ? .adductors : primaryMuscleFocus }
        set {
            primaryMuscleFocus = newValue.legacyGroup
            primaryIsAdductorsValue = newValue == .adductors
        }
    }
    var secondaryMusclesInOrder: [Muscle] { secondaryMusclesValue.resolvingGroups(secondaryMuscleNamesValue) }
    var secondaryMuscles: [Muscle] {
        get { secondaryMusclesInOrder.sorted { $0.rawValue < $1.rawValue } }
        set {
            secondaryMusclesValue = newValue.legacyGroups
            secondaryMuscleNamesValue = newValue.detailedGroupNames
        }
    }
    var userCreated: Bool { userCreatedValue }
    /// Hidden from search and pickers. Charts, history and exports still show what it logged.
    var isArchived: Bool { archivedAtValue != nil }
    // Rep Range
    var minReps: Int {
        get { minRepsValue }
        set { minRepsValue = newValue }
    }
    var maxReps: Int {
        get { maxRepsValue }
        set { maxRepsValue = newValue }
    }
    var repRange: ClosedRange<Int> { minReps...max(minReps, maxReps) }
    // Reps-only exercises log no weight. Band exercises log a band instead, which progresses like a load.
    var repsOnly: Bool { equipment == .bodyweight || equipment == .bands }
    // Resistance bands: each set logs a band from the equipment's band list.
    var usesBands: Bool { equipment == .bands }
    /// The band list this exercise's sets pick from: the lifter's own band equipment, or the built-in one.
    var bandCategory: String { usesBands ? (customEquipmentName ?? "") : "" }
    /// Counts time instead of reps: a set of 9 reps is a 0:45 hold. See `HoldTime`.
    var isTimed: Bool {
        get { timedValue }
        set { timedValue = newValue }
    }
    // Weighted pull-ups and dips: the weight is what's added to the body, and 0 is bodyweight alone.
    var addsToBodyweight: Bool { equipment == .loadableBodyweight }
    // Fatigue level
    var fatigueLevel: FatigueLevel {
        get { fatigueLevelValue }
        set { fatigueLevelValue = newValue }
    }
    var customRestTime: Int? {
        get { customRestTimeValue }
        set { customRestTimeValue = newValue }
    }
    var restDuration: Duration { customRestTime.map { .seconds($0) } ?? fatigueLevel.restLength.duration }
}

//
// Sync
//
extension Exercise {
    /// Names this exercise the same way on every device: its catalog ID, or its sync ID for the lifter's own.
    var syncKey: String? {
        if let catalogID { return "catalog:\(catalogID)" }
        return syncIDValue.map { "own:\($0.uuidString)" }
    }

    /// Only the iPhone does this, so both devices agree on it.
    func assignSyncID() {
        if catalogID == nil, syncIDValue == nil { syncIDValue = UUID() }
    }

    var syncState: ExerciseState? {
        guard let syncKey else { return nil }
        return ExerciseState(
            key: syncKey,
            catalogID: catalogID,
            syncID: syncIDValue,
            name: exerciseName,
            equipment: exerciseEquipment,
            customEquipmentName: customEquipmentName,
            addsToBodyweight: addsToBodyweightValue ? true : nil,
            usesBands: usesBandsValue ? true : nil,
            primaryMuscle: primaryMuscleFocus,
            secondaryMuscles: secondaryMusclesValue,
            userCreated: userCreatedValue,
            createdAt: createdAtValue,
            minReps: minRepsValue,
            maxReps: maxRepsValue,
            fatigueLevel: fatigueLevelValue,
            customRestTime: customRestTimeValue,
            keepsCustomIdentity: keepsCustomIdentity ? true : nil,
            primaryIsAdductors: primaryMuscle == .adductors ? true : nil,
            secondaryMuscleNames: secondaryMusclesInOrder.detailedGroupNames,
            timed: timedValue ? true : nil
        )
    }

    /// The watch's copy of an exercise it got from the iPhone. It counts as a second later, so the
    /// catalog's tidy-up keeps the iPhone's own row once iCloud brings it.
    convenience init(snapshot state: ExerciseState) {
        self.init(exerciseName: state.name, exerciseEquipment: state.equipment, primaryMuscleFocus: state.primaryMuscle)
        fromSnapshotValue = true
        apply(state)
    }

    func apply(_ state: ExerciseState) {
        set(\.catalogID, state.catalogID)
        set(\.syncIDValue, state.syncID)
        set(\.exerciseName, state.name)
        set(\.customEquipmentName, state.customEquipmentName)
        set(\.exerciseEquipment, state.equipment.stored)
        set(\.addsToBodyweightValue, state.addsToBodyweight == true || state.equipment == .loadableBodyweight)
        set(\.usesBandsValue, state.usesBands == true || state.equipment == .bands)
        set(\.primaryMuscleFocus, state.primaryMuscle)
        set(\.primaryIsAdductorsValue, state.primaryIsAdductors == true ||
            state.catalogID.flatMap { ExerciseCatalog.entriesByID[$0]?.primaryMuscle } == .adductors)
        set(\.secondaryMusclesValue, state.secondaryMuscles)
        set(\.secondaryMuscleNamesValue, state.secondaryMuscleNames)
        set(\.userCreatedValue, state.userCreated)
        if state.keepsCustomIdentity == true { set(\.keepsCustomIdentity, true) }
        set(\.createdAtValue, state.createdAt.addingTimeInterval(1))
        set(\.minRepsValue, state.minReps)
        set(\.maxRepsValue, state.maxReps)
        set(\.fatigueLevelValue, state.fatigueLevel)
        set(\.customRestTimeValue, state.customRestTime)
        set(\.timedValue, state.timed == true)
    }

    /// Points every row using `duplicate` at this exercise, so `duplicate` can be deleted.
    func takeOverRows(of duplicate: Exercise) {
        if let date = duplicate.enteredMaxAtValue, date > enteredMaxAtValue ?? .distantPast {
            enteredMaxPoundsValue = duplicate.enteredMaxPoundsValue
            enteredMaxAtValue = date
        }
        for action in duplicate.jointActions ?? [] {
            action.exercise = self
        }
        for row in duplicate.templateExercisesValue ?? [] {
            row.exercise = self
        }
        for row in duplicate.workoutExercisesValue ?? [] {
            row.replaceDuplicateExercise(with: self)
        }
        for row in duplicate.substitutedWorkoutExercisesValue ?? [] {
            row.replaceDuplicateSubstitute(with: self)
        }
    }
}
