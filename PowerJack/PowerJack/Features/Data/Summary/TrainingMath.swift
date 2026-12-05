import Foundation

/// Calendar weeks as the lifter's calendar counts them, so a week starts on their own first weekday.
struct TrainingWeeks {
    let calendar: Calendar

    func start(of date: Date) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    /// The start of the week `count` weeks before the one holding `date`.
    func start(weeksBefore count: Int, _ date: Date) -> Date {
        calendar.date(byAdding: .weekOfYear, value: -count, to: start(of: date)) ?? start(of: date)
    }

    /// True on the last day of the week, the day a short week can no longer catch up.
    func isLastDay(_ date: Date) -> Bool {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: date) ?? date
        return start(of: tomorrow) != start(of: date)
    }

    /// Each week's start, oldest first, from the week holding `first` through the week holding `last`.
    func starts(from first: Date, through last: Date) -> [Date] {
        var weeks: [Date] = []
        var week = start(of: first)
        let end = start(of: last)
        while week <= end {
            weeks.append(week)
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: week) else { break }
            week = next
        }
        return weeks
    }
}

/// The middle value, the "usual" for a lifter's weeks.
enum Usual {
    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    /// How many weeks back the usual week looks, counting only weeks with a workout.
    static let weeks = 8
}

/// How an estimated max moved between two times, in tenths of a pound.
struct MaxChange: Equatable {
    let now: Int
    let then: Int

    var delta: Int { now - then }
    /// Within 1% reads as flat, since an estimate moves that much from day to day.
    var isFlat: Bool { abs(delta) * 100 <= then }
    var isUp: Bool { !isFlat && delta > 0 }
}

/// One estimated max a lift reached, the best of a session or a week.
struct MaxPoint: Equatable, Identifiable {
    let date: Date
    let tenths: Int
    var id: Date { date }
}

enum EstimatedMax {
    /// A lift whose sets carry a weight, so a max can be estimated from them.
    static func estimates(_ session: StudySession) -> Bool {
        session.loaded && !session.repsOnly && !session.usesBands && !session.timed
    }

    /// The best estimate in sessions dated from `start` up to but not including `end`.
    static func best(in sessions: [StudySession], from start: Date, to end: Date) -> Int? {
        sessions.lazy.filter { $0.date >= start && $0.date < end }.compactMap { $0.best?.tenthsPounds }.max()
    }

    /// Each week's best estimate, oldest first, for weeks from `start` on.
    static func weekly(_ sessions: [StudySession], from start: Date, weeks: TrainingWeeks) -> [MaxPoint] {
        var best: [Date: Int] = [:]
        for session in sessions where session.date >= start {
            guard let estimate = session.best?.tenthsPounds else { continue }
            let week = weeks.start(of: session.date)
            best[week] = max(best[week] ?? 0, estimate)
        }
        return best.map { MaxPoint(date: $0.key, tenths: $0.value) }.sorted { $0.date < $1.date }
    }
}

/// A heavier lift at the same rep count, or a longer hold at the same load.
struct LiftRecord: Hashable, Identifiable {
    enum Comparison: Hashable {
        case weightAtReps(Int)
        case secondsAtLoad(Int)

        var order: Int {
            switch self {
            case .weightAtReps(let reps): reps
            case .secondsAtLoad(let load): load
            }
        }
    }

    let key: String
    let name: String
    let date: Date
    let comparison: Comparison
    /// Tenths of a pound for a lift, seconds for a hold.
    let value: Int
    var id: Self { self }

    func text(in unit: WeightUnit) -> String {
        switch comparison {
        case .weightAtReps(let reps):
            return "\(reps) × \(DataFormat.load(value, unit)) \(unit.symbol)"
        case .secondsAtLoad(let load):
            let time = HoldTime.text(seconds: value)
            return load == 0 ? time : "\(time) at \(DataFormat.load(load, unit)) \(unit.symbol)"
        }
    }

    /// The best completed working set for each comparison in this session.
    private static func sessionBests(_ session: StudySession) -> [Comparison: Int] {
        guard !session.usesBands, session.timed || EstimatedMax.estimates(session) else { return [:] }
        var best: [Comparison: Int] = [:]
        for set in session.done {
            guard let reps = set.reps, reps > 0 else { continue }
            if session.timed {
                guard let load = session.repsOnly ? 0 : set.load, load >= 0 else { continue }
                let comparison = Comparison.secondsAtLoad(load)
                best[comparison] = max(best[comparison] ?? 0, HoldTime.seconds(reps: reps))
            } else if reps <= 12, let load = set.load, load > 0 {
                let comparison = Comparison.weightAtReps(reps)
                best[comparison] = max(best[comparison] ?? 0, load)
            }
        }
        return best
    }

    /// A hold can appear in several slots of one workout. Compare their best together.
    private static func combiningHoldSlots(_ sessions: [StudySession]) -> [StudySession] {
        var grouped: [StudySession] = []
        var holdIndex: [String: [String: Int]] = [:]
        for session in sessions {
            if session.timed {
                if let index = holdIndex[session.workout]?[session.key] {
                    grouped[index].sets.append(contentsOf: session.sets)
                    continue
                }
                holdIndex[session.workout, default: [:]][session.key] = grouped.count
            }
            grouped.append(session)
        }
        return grouped
    }

    /// Oldest first. The first result in each comparison establishes the baseline.
    static func all(in sessions: [StudySession]) -> [LiftRecord] {
        var best: [String: [Comparison: Int]] = [:]
        var records: [LiftRecord] = []
        for session in combiningHoldSlots(sessions).sorted(by: { $0.date < $1.date }) {
            for (comparison, value) in sessionBests(session).sorted(by: { $0.key.order < $1.key.order }) {
                if let before = best[session.key]?[comparison] {
                    guard value > before else { continue }
                    records.append(LiftRecord(key: session.key, name: session.name, date: session.date,
                                              comparison: comparison, value: value))
                }
                best[session.key, default: [:]][comparison] = value
            }
        }
        return records
    }
}
