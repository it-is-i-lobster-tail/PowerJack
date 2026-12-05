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

/// A heavier load than ever before at that rep count.
struct LiftRecord: Equatable, Identifiable {
    let key: String
    let name: String
    let date: Date
    let reps: Int
    let load: Int
    var id: String { "\(key)|\(reps)" }

    /// Records count for 1 to 12 reps. Past that a set says little about strength.
    static let reps = 1...12

    /// Standing records earned in the last 30 days. The first session at a rep count sets its baseline.
    static func recent(in sessions: [StudySession], today: Date, calendar: Calendar) -> [LiftRecord] {
        let since = calendar.date(byAdding: .day, value: -DataSummary.recordDays, to: today) ?? today
        var heaviest: [String: [Int: Int]] = [:]
        var records: [String: LiftRecord] = [:]
        for session in sessions.sorted(by: { $0.date < $1.date }) where session.date <= today && EstimatedMax.estimates(session) {
            var top: [Int: Int] = [:]
            for set in session.done {
                guard let reps = set.reps, let load = set.load, load > 0, Self.reps.contains(reps) else { continue }
                top[reps] = max(top[reps] ?? 0, load)
            }
            for (reps, load) in top {
                let before = heaviest[session.key]?[reps]
                guard load > (before ?? 0) else { continue }
                heaviest[session.key, default: [:]][reps] = load
                if before != nil && session.date >= since {
                    let record = LiftRecord(key: session.key, name: session.name, date: session.date, reps: reps, load: load)
                    records[record.id] = record
                }
            }
        }
        return records.values.sorted { ($0.reps, $0.name, $0.key) < ($1.reps, $1.name, $1.key) }
    }
}
