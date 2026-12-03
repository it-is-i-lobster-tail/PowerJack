//
//  RepMaxes.swift
//  PowerJack
//
//  An exercise's best weight for each rep count in its rep range, with its one-rep max.
//  Rep counts never logged are estimated from that max (see `LiftRules`).
//

import Foundation
import SwiftData

struct RepMaxes {
    struct Row: Identifiable, Equatable {
        let reps: Int
        let pounds: Double
        let isEstimated: Bool
        var id: Int { reps }
    }

    /// Estimated one-rep max in pounds, or the one the lifter entered. Nil when there's nothing to go on.
    let oneRepMax: Double?
    /// The lifter entered `oneRepMax` themselves, so it shows as they set it.
    let isEntered: Bool
    let rows: [Row]

    var hasEstimates: Bool { rows.contains(where: \.isEstimated) }

    /// Only sets from this many days back count.
    static let historyDays = 180

    /// Only exercises that log a weight have rep maxes.
    static func applies(to exercise: Exercise) -> Bool {
        !exercise.repsOnly && !exercise.isTimed && !exercise.isCardio
    }

    /// `plannedMax` is the max today's weights came from, for when there's no other.
    init(for exercise: Exercise, plannedMax: Double? = nil, unit: WeightUnit = .current, now: Date = .now) {
        let entered = LiftMax.entered(for: exercise)
        self.init(sets: Self.loggedSets(of: exercise, since: now.addingTimeInterval(-Double(Self.historyDays) * 86_400)),
                  oneRepMax: entered ?? LiftMax.current(for: exercise, now: now) ?? plannedMax,
                  isEntered: entered != nil,
                  repRange: exercise.repRange,
                  roundingTo: unit == .pounds ? 5 : 2.5 / WeightUnit.kilogramsPerPound)
    }

    /// `sets` as pounds and reps done. A set counts for every rep count up to its reps: 225 × 8 is also
    /// the best 5 when nothing heavier was done for 5. Estimates round to `step` pounds (5 lb, or 2.5 kg).
    /// An entered max shows as entered, even below a heavier set.
    init(sets: [(pounds: Double, reps: Int)], oneRepMax: Double?, isEntered: Bool = false, repRange: ClosedRange<Int>, roundingTo step: Double = 5) {
        func rounded(_ pounds: Double) -> Double { (pounds / step).rounded() * step }
        let sets = sets.filter { $0.pounds > 0 && $0.reps > 0 }
        // With no recent max, fall back to the best set here.
        let max = oneRepMax ?? sets.compactMap { LiftRules.oneRepMax(pounds: $0.pounds, reps: $0.reps) }.max()
        var rows: [Row] = []
        for reps in 1...Swift.max(1, repRange.upperBound) {
            if let best = sets.filter({ $0.reps >= reps }).map(\.pounds).max() {
                rows.append(Row(reps: reps, pounds: best, isEstimated: false))
            } else if let max {
                // More reps never take more weight than fewer did.
                let estimate = rounded(LiftRules.weight(forReps: reps, oneRepMax: max))
                rows.append(Row(reps: reps, pounds: Swift.min(estimate, rows.last?.pounds ?? estimate), isEstimated: true))
            }
        }
        // Never below the heaviest weight actually lifted.
        let heaviest = rows.first { !$0.isEstimated }?.pounds
        // Every count from 1 is worked out so estimates never pass a lower count, but only the rep range shows.
        self.rows = rows.filter { repRange.contains($0.reps) }
        self.oneRepMax = isEntered ? oneRepMax : [max.map(rounded), heaviest].compactMap(\.self).max()
        self.isEntered = isEntered && oneRepMax != nil
    }

    /// Every completed working set of `exercise` on or after `date`, logged here or imported. A one-time
    /// substitute's sets count for the exercise actually done.
    private static func loggedSets(of exercise: Exercise, since date: Date) -> [(pounds: Double, reps: Int)] {
        let rows = (exercise.workoutExercisesValue ?? []).filter { $0.substitute == nil }
            + (exercise.substitutedWorkoutExercisesValue ?? [])
        let logged = rows.flatMap(\.workingSets).compactMap { set -> (pounds: Double, reps: Int)? in
            guard set.status == .complete, let done = set.completedAt, done >= date, let tenths = set.weightTenthsPounds, let reps = set.reps else { return nil }
            return (Double(tenths) / 10, reps)
        }
        guard let context = exercise.modelContext, let key = exercise.syncKey else { return logged }
        // Training days are stored as "yyyy-MM-dd", which sort like dates.
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let first = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let imported = (try? context.fetch(FetchDescriptor<ImportedSet>(predicate: #Predicate { $0.exerciseKey == key }))) ?? []
        return logged + imported.compactMap { set in
            guard set.trainingDay >= first, let tenths = set.weightTenthsPounds, let reps = set.reps else { return nil }
            return (Double(tenths) / 10, reps)
        }
    }
}
