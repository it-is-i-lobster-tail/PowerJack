import Foundation

/// All the weight moved in working sets: weight × reps, added up.
///
/// Only lifts with a weight count. Bodyweight, reps-only and band sets are left out, warmups and skipped
/// sets too. A dumbbell lift logs one dumbbell, so it counts twice: both hands, or both sides of a
/// one-arm lift. Sums are in tenths of a pound, like every saved weight.
enum TotalLifted {
    /// Dumbbell lifts held as one dumbbell in both hands, which count once.
    static let singleDumbbell: Set<String> = [
        "catalog:dumbbell-goblet-squat", "catalog:dumbbell-sumo-squat", "catalog:dumbbell-pullover",
        "catalog:dumbbell-hip-thrust", "catalog:dumbbell-triceps-extension",
    ]

    /// Whether a lift's logged weight is one dumbbell of two.
    static func countsTwoDumbbells(_ equipment: Equipment, key: String) -> Bool {
        equipment == .dumbbell && !singleDumbbell.contains(key)
    }

    /// One set's weight × reps, or nothing for a set that doesn't count.
    static func tenths(_ set: StudySet) -> Int {
        guard set.status == .complete, let load = set.load, load > 0, let reps = set.reps, reps > 0 else { return 0 }
        return load * reps
    }

    static func tenths(_ session: StudySession) -> Int {
        guard EstimatedMax.estimates(session) else { return 0 }
        return session.sets.reduce(0) { $0 + tenths($1) } * (session.twoDumbbells ? 2 : 1)
    }

    /// The total for sessions dated from `start` up to but not including `end`.
    static func tenths(_ sessions: [StudySession], from start: Date, to end: Date) -> Int {
        sessions.reduce(0) { $0 + ($1.date >= start && $1.date < end ? tenths($1) : 0) }
    }

    /// The change from `previous` to `current`, in whole percent. Nil without an earlier total.
    static func percentChange(_ current: Int, from previous: Int) -> Int? {
        guard previous > 0 else { return nil }
        return Int((Double(current - previous) / Double(previous) * 100).rounded())
    }

    /// Each lift's share of the total, largest first.
    static func topLifts(_ sessions: [StudySession], limit: Int = 5) -> [(name: String, tenths: Int, share: Double)] {
        var totals: [String: (name: String, tenths: Int)] = [:]
        for session in sessions {
            let amount = tenths(session)
            guard amount > 0 else { continue }
            totals[session.key, default: (session.name, 0)].tenths += amount
        }
        let all = max(1, totals.values.reduce(0) { $0 + $1.tenths })
        return totals.values.sorted { ($0.tenths, $1.name) > ($1.tenths, $0.name) }.prefix(limit)
            .map { ($0.name, $0.tenths, Double($0.tenths) / Double(all)) }
    }

    /// "1,214,350 lb".
    static func exact(_ tenths: Int, _ unit: WeightUnit) -> String {
        "\(unit.value(fromTenthsPounds: tenths).formatted(.number.precision(.fractionLength(0)))) \(unit.symbol)"
    }

    /// "1.2M lb", "86K lb" or "940 lb".
    static func compact(_ tenths: Int, _ unit: WeightUnit) -> String {
        let value = unit.value(fromTenthsPounds: tenths)
        return "\(value.formatted(.number.notation(.compactName).precision(.significantDigits(1...2)))) \(unit.symbol)"
    }
}
