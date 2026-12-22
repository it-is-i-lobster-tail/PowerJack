//
//  SyncState.swift
//  PowerJack
//
//  Plain copies of the program's rows, as the iPhone sends them straight to the watch.
//  Each row carries its sync ID, which is the same on both devices (their stores give rows
//  different IDs), so the watch updates its own copy instead of making a second one.
//

import Foundation

/// Which device did something. Stored as text, so a new kind of device never breaks old rows.
enum SyncDevice {
    static let iPhone = "iPhone"
    static let watch = "Apple Watch"

    /// The device this runs on. Tests acting as the watch set it for a moment.
    static var current: String = {
        #if os(watchOS)
        watch
        #else
        iPhone
        #endif
    }()
}

struct ProgramState: Codable, Equatable {
    var syncID: UUID
    var programLengthWeeks: Int
    var status: Status
    var locked: Bool
    var workoutsPerWeek: Int
    var templateName: String
    var templateMuscleFocus: [Muscle]
    var templateType: TemplateType
    var weeks: [WeekState]
    /// The end day of the program's current trip, so the watch doesn't offer the paused workout.
    /// Optional, so either side on an older version still reads the rest.
    var pausedUntil: Date? = nil
    /// True for a trip's travel plan, which runs beside its paused program. Nil reads as false.
    var isTravel: Bool? = nil
    var focusMuscleNames: [String]? = nil
}

struct WeekState: Codable, Equatable {
    var syncID: UUID
    var order: Int
    var status: Status
    var locked: Bool
    var weekKind: String
    var blockWeek: Int
    var returnBand: Int
    var workouts: [WorkoutState]
}

struct WorkoutState: Codable, Equatable {
    struct LayoutEntry: Codable, Equatable {
        var exerciseKey: String
        var supersetID: UUID?
    }

    var syncID: UUID
    var order: Int
    /// The day's own place while it's moved for this week only. Optional, so older versions still decode.
    var homeOrder: Int? = nil
    var status: Status
    var locked: Bool
    var startedAt: Date?
    var endedAt: Date?
    var pausedAt: Date?
    var pausedSeconds: Double?
    var setPausedSeconds: Double?
    var createdAt: Date?
    var createdOn: String?
    var startedOn: String?
    /// The day's exercises from next week on, when it was edited after it started.
    var nextWeekLayout: [LayoutEntry]?
    var exercises: [WorkoutExerciseState]
}

struct WorkoutExerciseState: Codable, Equatable {
    var syncID: UUID
    var exerciseKey: String?
    /// A one-time substitute's key. Optional, so a watch on an older version still decodes the rest.
    var substituteKey: String? = nil
    var order: Int
    var status: Status
    var locked: Bool
    var feedback: FeedbackState?
    var checkIn: ManualCheckIn
    var checkInSourcePain: LevelOfPain?
    var warmupsDisabled: Bool
    var warmupRestoreCount: Int?
    var supersetID: UUID?
    var rirTarget: Int?
    var progressionCode: String?
    var progressionNote: String?
    var strengthRole: String?
    var targetReps: Int?
    var repOffset: Int?
    var intendedLoadKg: Double?
    var powerJackRole: String?
    var powerJackTag: String?
    var powerJackTopSets: Int
    var powerJackTopRIR: Int?
    var powerJackLoadTarget: Double?
    var powerJackTopLoadTarget: Double?
    var powerJackCalibrating: Bool
    var originalWorkingVolume: Int? = nil
    var backFromBreak: Bool? = nil
    var sets: [SetState]
}

struct FeedbackState: Codable, Equatable {
    var levelOfEffort: LevelOfEffort
    var levelOfPain: LevelOfPain
    var effortScaleVersion: Int
    /// Nil from a device on a version before it existed.
    var completedSets: Int? = nil
}

struct SetState: Codable, Equatable {
    var syncID: UUID
    var order: Int
    var setType: String
    var reps: Int?
    var repsPlanned: Int?
    var weightTenthsPounds: Int?
    var weightTenthsPoundsPlanned: Int?
    /// The planned exercise's weight while a one-time substitute holds its own. Optional for older versions.
    var originalWeightTenthsPoundsPlanned: Int? = nil
    /// The band used and planned on a band exercise. Optional for older versions.
    var bandID: UUID? = nil
    var bandPlannedID: UUID? = nil
    /// The planned band exercise's band while a one-time substitute holds the set.
    var originalBandPlannedID: UUID? = nil
    var status: Status
    var locked: Bool
    var completedAt: Date?
    var startedAt: Date?
    /// When a hold was started on a timed set. Optional for older versions, which have no hold timer.
    var holdStartedAt: Date? = nil
}

struct ExerciseState: Codable, Equatable {
    var key: String
    var catalogID: String?
    var syncID: UUID?
    var name: String
    /// As stored, so a watch on an older version can read it: `.bodyweight` for loadable bodyweight.
    var equipment: Equipment
    var customEquipmentName: String? = nil
    /// `nil` from older versions, which had no loadable bodyweight.
    var addsToBodyweight: Bool?
    /// `nil` from older versions, which had no bands.
    var usesBands: Bool? = nil
    var primaryMuscle: Muscle
    var secondaryMuscles: [Muscle]
    var userCreated: Bool
    var createdAt: Date
    var minReps: Int
    var maxReps: Int
    var fatigueLevel: FatigueLevel
    var customRestTime: Int?
    var keepsCustomIdentity: Bool? = nil
    var primaryIsAdductors: Bool? = nil
    var secondaryMuscleNames: [String]? = nil
    /// `nil` from older versions, which had no timed sets.
    var timed: Bool? = nil
}

struct StrengthLogState: Codable, Equatable {
    var date: Date
    var version: String
    var state: Data
    var sessionID: UUID?
}

extension Status {
    /// How far along a row is, so merging two copies of it never moves it back.
    var progress: Int {
        switch self {
        case .planned: 0
        case .active: 1
        case .complete, .skipped, .stopped: 2
        }
    }
}
