import Foundation

/// Working sets split into four rep ranges, heaviest first.
struct RepRangeSplit: Equatable {
    static let ranges: [(name: String, reps: ClosedRange<Int>)] = [
        ("1–5", 1...5), ("6–10", 6...10), ("11–15", 11...15), ("16+", 16...Int.max),
    ]

    /// Sets in each range, in `ranges` order.
    let counts: [Int]

    init(reps: [Int]) {
        counts = Self.ranges.map { range in reps.filter(range.reps.contains).count }
    }

    /// Sets that landed in a range.
    var total: Int { counts.reduce(0, +) }

    /// Each range's share of the sets, 0...1.
    var fractions: [Double] {
        counts.map { total == 0 ? 0 : Double($0) / Double(total) }
    }

    /// Each range's share in whole percent, adding up to exactly 100 when there are sets.
    /// The leftover points go to the ranges that lost the most to rounding.
    var percents: [Int] {
        guard total > 0 else { return counts.map { _ in 0 } }
        let exact = counts.map { 100 * Double($0) / Double(total) }
        var whole = exact.map { Int($0.rounded(.down)) }
        let byRemainder = exact.indices.sorted {
            (exact[$0] - Double(whole[$0]), -$0) > (exact[$1] - Double(whole[$1]), -$1)
        }
        for index in byRemainder.prefix(100 - whole.reduce(0, +)) { whole[index] += 1 }
        return whole
    }
}

/// One row of a rep-range chart: a muscle or a lift, its split, and where tapping it goes.
struct RepRangeRow: Equatable, Identifiable {
    enum Link: Hashable {
        case muscle(Muscle)
        case lift(String)
    }

    let name: String
    let split: RepRangeSplit
    var link: Link?

    var id: String { link.map { "\($0)" } ?? name }
    /// Rows with fewer sets than this sit apart, under "A few sets".
    static let fewSets = 3
}

extension StudyHistory {
    /// The sessions a rep-range chart counts: completed working sets (never warm-ups) of lifts whose
    /// main muscle is one of `muscles`, within the chosen dates. Holds stay out: their reps are seconds.
    func repRangeSessions(muscles: [Muscle]) -> [StudySession] {
        sessions.filter {
            !$0.timed && includes($0.date) && exerciseMatches($0) && !$0.done.isEmpty
                && $0.primary.map(muscles.contains) == true
        }
    }

    /// One row per muscle, most sets first.
    func repRangeMuscleRows(muscles: [Muscle]) -> [RepRangeRow] {
        let byMuscle = Dictionary(grouping: repRangeSessions(muscles: muscles)) { $0.primary ?? .chest }
        func sets(_ muscle: Muscle) -> Int { byMuscle[muscle]?.flatMap(\.done).count ?? 0 }
        return byMuscle.keys.sorted { (sets($0), $1.rawValue) > (sets($1), $0.rawValue) }.compactMap { muscle in
            let split = Self.repSplit(byMuscle[muscle] ?? [])
            guard split.total > 0 else { return nil }
            return RepRangeRow(name: muscle.rawValue.capitalized, split: split, link: .muscle(muscle))
        }
    }

    /// One muscle's rows: the muscle as a whole, then each lift with it as main muscle, most sets first.
    /// Lifts with only a few sets come apart at the end.
    func repRangeLifts(for muscle: Muscle) -> (overall: RepRangeRow?, lifts: [RepRangeRow], few: [RepRangeRow]) {
        let sessions = repRangeSessions(muscles: [muscle])
        let whole = Self.repSplit(sessions)
        let overall = whole.total > 0 ? RepRangeRow(name: muscle.rawValue.capitalized, split: whole) : nil
        let rows = Dictionary(grouping: sessions, by: \.key).compactMap { key, group -> RepRangeRow? in
            let split = Self.repSplit(group)
            guard split.total > 0 else { return nil }
            // The latest name, in case the lift was renamed.
            let name = group.max { $0.date < $1.date }?.name ?? exerciseName(for: key)
            return RepRangeRow(name: name, split: split, link: .lift(key))
        }
        .sorted { ($0.split.total, $1.name) > ($1.split.total, $0.name) }
        return (overall,
                rows.filter { $0.split.total >= RepRangeRow.fewSets },
                rows.filter { $0.split.total < RepRangeRow.fewSets })
    }

    private static func repSplit(_ sessions: [StudySession]) -> RepRangeSplit {
        RepRangeSplit(reps: sessions.flatMap(\.done).compactMap(\.reps))
    }
}
