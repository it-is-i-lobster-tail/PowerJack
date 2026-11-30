//
//  WorkoutLog.swift
//  PowerJack
//
//  One row per finished workout: working sets per muscle plus the date.
//  It has no relationship to the workout, so deleting a program keeps its history.
//

import Foundation
import SwiftData

@Model
final class WorkoutLog {
    // Speeds up fetches that filter or sort by these. Local store only: iCloud records carry no indexes.
    // Indexes alone don't change the model's hash, so the hash modifier below makes existing stores migrate and build them.
    #Index<WorkoutLog>([\.sessionIDValue], [\.dateValue])

    @Attribute(hashModifier: "indexes-1")
    private var dateValue: Date = Date.now
    private var chestValue: Double = 0
    private var shouldersValue: Double = 0
    private var backValue: Double = 0
    private var bicepsValue: Double = 0
    private var tricepsValue: Double = 0
    private var absValue: Double = 0
    private var obliquesValue: Double = 0
    private var forearmsValue: Double = 0
    private var quadsValue: Double = 0
    // The original quads total includes adductors for older readers. New readers split it here.
    var adductorsValue: Double?
    private var glutesValue: Double = 0
    private var calvesValue: Double = 0
    private var hamstringsValue: Double = 0
    // The workout's sync ID, so the same workout finished on two devices keeps one log.
    private var sessionIDValue: UUID?
    private var programTypeValue: String?

    init(date: Date, setsByMuscle: [Muscle: Double], sessionID: UUID? = nil, programType: TemplateType? = nil) {
        self.dateValue = date
        self.sessionIDValue = sessionID
        self.programTypeValue = programType?.rawValue
        self.adductorsValue = 0
        for (muscle, sets) in setsByMuscle {
            setSets(sets, for: muscle)
        }
        quadsValue += adductorsValue ?? 0
    }
}

//
// Public Accessors
//
extension WorkoutLog {
    // Date
    var date: Date { dateValue }
    var sessionID: UUID? { sessionIDValue }
    var programType: TemplateType? { programTypeValue.flatMap(TemplateType.init(rawValue:)) }

    /// Logs written since `date` that name the workout they came from. Older logs don't, and are never merged.
    static func withSession(since date: Date = .distantPast, in context: ModelContext) throws -> [WorkoutLog] {
        try context.fetch(FetchDescriptor<WorkoutLog>(predicate: #Predicate { $0.sessionIDValue != nil && $0.dateValue >= date }))
    }

    /// The log `workout` wrote as it ended: the one carrying its sync ID, or, for a log from before logs
    /// named their workout, the closest one within a second of its end, unless that one names another workout.
    static func written(by workout: Workout, in context: ModelContext?) -> WorkoutLog? {
        if let sessionID = workout.syncID {
            let descriptor = FetchDescriptor<WorkoutLog>(predicate: #Predicate { $0.sessionIDValue == sessionID })
            if let log = try? context?.fetch(descriptor).first { return log }
        }
        guard let endedAt = workout.endedAt,
              let log = written(near: endedAt, in: context),
              log.sessionID == nil
        else { return nil }
        return log
    }

    /// The log written closest to `date`, within a second of it. A skip writes its log as it ends the workout.
    private static func written(near date: Date, in context: ModelContext?) -> WorkoutLog? {
        let earliest = date.addingTimeInterval(-1)
        let latest = date.addingTimeInterval(1)
        let descriptor = FetchDescriptor<WorkoutLog>(
            predicate: #Predicate { $0.dateValue >= earliest && $0.dateValue <= latest }
        )
        let logs = (try? context?.fetch(descriptor)) ?? []
        return logs.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }

    /// Sets logged for `muscle`. A secondary muscle counts as half a set.
    func sets(for muscle: Muscle) -> Double {
        switch muscle {
        case .chest: chestValue
        case .shoulders: shouldersValue
        case .back: backValue
        case .biceps: bicepsValue
        case .triceps: tricepsValue
        case .abs: absValue
        case .obliques: obliquesValue
        case .forearms: forearmsValue
        case .quads: quadsValue - (adductorsValue ?? 0)
        case .adductors: adductorsValue ?? 0
        case .glutes: glutesValue
        case .calves: calvesValue
        case .hamstrings: hamstringsValue
        }
    }

    /// Older logs only have the combined thigh total. Split a log only when its original
    /// workout still exists and the completed sets account for that total exactly.
    static func splitLegacyAdductorSets(in workouts: Set<Workout>, context: ModelContext) throws -> Bool {
        guard !workouts.isEmpty else { return false }
        let byID = Dictionary(grouping: workouts.compactMap { workout in workout.syncID.map { ($0, workout) } }, by: \.0)
        let ids: [UUID?] = byID.keys.map { $0 }
        let logs = try context.fetch(FetchDescriptor<WorkoutLog>(predicate: #Predicate {
            $0.adductorsValue == nil && $0.quadsValue > 0 && ids.contains($0.sessionIDValue)
        }))
        var changed = false
        for log in logs {
            guard let id = log.sessionID, let matches = byID[id], matches.count == 1 else { continue }
            let sets = matches[0].1.loggedSetsByMuscle
            let adductors = sets[.adductors, default: 0]
            if adductors > 0, log.quadsValue == sets[.quads, default: 0] + adductors {
                log.adductorsValue = adductors
                changed = true
            }
        }
        return changed
    }

    private func setSets(_ sets: Double, for muscle: Muscle) {
        switch muscle {
        case .chest: chestValue = sets
        case .shoulders: shouldersValue = sets
        case .back: backValue = sets
        case .biceps: bicepsValue = sets
        case .triceps: tricepsValue = sets
        case .abs: absValue = sets
        case .obliques: obliquesValue = sets
        case .forearms: forearmsValue = sets
        case .quads: quadsValue = sets
        case .adductors: adductorsValue = sets
        case .glutes: glutesValue = sets
        case .calves: calvesValue = sets
        case .hamstrings: hamstringsValue = sets
        }
    }
}

extension Workout {
    /// Completed working sets per muscle: 1 for the primary muscle, 0.5 for each secondary.
    /// Warmups and skipped sets are left out. A one-time substitute counts as what was actually done.
    var loggedSetsByMuscle: [Muscle: Double] {
        var setsByMuscle: [Muscle: Double] = [:]
        for workoutExercise in workoutExercises {
            guard let exercise = workoutExercise.shownExercise else { continue }
            let sets = Double(workoutExercise.completedWorkingSets)
            guard sets > 0 else { continue }

            setsByMuscle[exercise.primaryMuscle, default: 0] += sets
            for muscle in exercise.secondaryMuscles where muscle != exercise.primaryMuscle {
                setsByMuscle[muscle, default: 0] += sets / 2
            }
        }
        return setsByMuscle
    }
}
