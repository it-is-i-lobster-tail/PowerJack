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
    /// Reps in the chosen dates.
    var reps = 0
    /// This row's part of all the rows' reps, 0...1.
    var share: Double?
    /// Reps against the equally long span before. Nil over all history, which has no span before.
    var change: Int?

    var id: String { link.map { "\($0)" } ?? name }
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

    /// One row per muscle, most reps first, with its share of all reps and its change from the span before.
    func repRangeMuscleRows(muscles: [Muscle]) -> [RepRangeRow] {
        let byMuscle = Dictionary(grouping: repRangeSessions(muscles: muscles)) { $0.primary ?? .chest }
        let before = Dictionary(grouping: repRangeSessionsBefore(muscles: muscles)) { $0.primary ?? .chest }
        let rows = byMuscle.compactMap { muscle, group -> RepRangeRow? in
            let split = Self.repSplit(group)
            guard split.total > 0 else { return nil }
            return RepRangeRow(name: muscle.rawValue.capitalized, split: split, link: .muscle(muscle),
                               reps: Self.reps(group), change: change(group, before[muscle]))
        }
        return Self.shared(rows)
    }

    /// One muscle's rows: the muscle as a whole, then each exercise with it as main muscle, most reps first.
    /// The whole muscle's share is of every muscle's reps; an exercise's share is of the muscle's reps.
    func repRangeLifts(for muscle: Muscle) -> (overall: RepRangeRow?, lifts: [RepRangeRow]) {
        let sessions = repRangeSessions(muscles: [muscle])
        let before = repRangeSessionsBefore(muscles: [muscle])
        let whole = Self.repSplit(sessions)
        let everyMuscle = Self.reps(repRangeSessions(muscles: Muscle.allCases))
        let overall = whole.total > 0
            ? RepRangeRow(name: muscle.rawValue.capitalized, split: whole, reps: Self.reps(sessions),
                          share: everyMuscle > 0 ? Double(Self.reps(sessions)) / Double(everyMuscle) : nil,
                          change: change(sessions, before))
            : nil
        let beforeByKey = Dictionary(grouping: before, by: \.key)
        let rows = Dictionary(grouping: sessions, by: \.key).compactMap { key, group -> RepRangeRow? in
            let split = Self.repSplit(group)
            guard split.total > 0 else { return nil }
            // The latest name, in case the exercise was renamed.
            let name = group.max { $0.date < $1.date }?.name ?? exerciseName(for: key)
            return RepRangeRow(name: name, split: split, link: .lift(key), reps: Self.reps(group),
                               change: change(group, beforeByKey[key]))
        }
        return (overall, Self.shared(rows))
    }

    /// The same sessions as `repRangeSessions`, from the equally long span before the chosen dates.
    /// Empty over all history.
    private func repRangeSessionsBefore(muscles: [Muscle]) -> [StudySession] {
        guard let previous = comparisonWindows?.previous else { return [] }
        return sessions.filter {
            !$0.timed && previous.start <= $0.date && $0.date < previous.end && exerciseMatches($0) && !$0.done.isEmpty
                && $0.primary.map(muscles.contains) == true
        }
    }

    /// Reps now minus reps in the span before, or nil when there is no span before.
    private func change(_ now: [StudySession], _ before: [StudySession]?) -> Int? {
        comparisonWindows == nil ? nil : Self.reps(now) - Self.reps(before ?? [])
    }

    private static func reps(_ sessions: [StudySession]) -> Int {
        sessions.reduce(0) { $0 + $1.done.compactMap(\.reps).reduce(0, +) }
    }

    /// Rows sorted most reps first, each with its share of their reps.
    private static func shared(_ rows: [RepRangeRow]) -> [RepRangeRow] {
        let total = rows.reduce(0) { $0 + $1.reps }
        return rows.sorted { ($0.reps, $1.name) > ($1.reps, $0.name) }.map { row in
            var row = row
            row.share = total > 0 ? Double(row.reps) / Double(total) : nil
            return row
        }
    }

    private static func repSplit(_ sessions: [StudySession]) -> RepRangeSplit {
        RepRangeSplit(reps: sessions.flatMap(\.done).compactMap(\.reps))
    }
}
