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

/// A working set that beat a previous best for the same lift.
struct LiftRecord: Equatable, Identifiable {
    enum Improvement: Equatable {
        case load(Int)
        case count(Int)
    }

    let key: String
    let name: String
    let workout: String
    let date: Date
    let reps: Int
    let load: Int
    let timed: Bool
    let improvement: Improvement

    var id: String { "\(workout)|\(key)|\(date.timeIntervalSinceReferenceDate)|\(reps)|\(load)" }

    func setLabel(unit: WeightUnit) -> String {
        let weight = "\(DataFormat.load(load, unit)) \(unit.symbol)"
        if timed {
            let duration = HoldTime.text(reps: reps)
            return load > 0 ? "\(weight) × \(duration)" : "\(duration) hold"
        }
        return "\(weight) × \(reps) \(reps == 1 ? "rep" : "reps")"
    }

    func improvementLabel(unit: WeightUnit) -> String {
        switch improvement {
        case .load(let delta): "+\(DataFormat.load(delta, unit)) \(unit.symbol)"
        case .count(let delta) where timed: "+\(HoldTime.seconds(reps: delta)) sec"
        case .count(let delta): "+\(delta) \(delta == 1 ? "rep" : "reps")"
        }
    }

    private struct SessionKey: Hashable {
        let workout: String
        let exercise: String
        let date: Date
    }

    private struct Bests {
        var loadByCount: [Int: Int] = [:]
        var countByLoad: [Int: Int] = [:]
    }

    /// Only show standing records in Data. Workouts can still show the records earned that day.
    static func recent(in sessions: [StudySession], today: Date, calendar: Calendar) -> [LiftRecord] {
        let since = calendar.date(byAdding: .day, value: -DataSummary.recordDays, to: today) ?? today
        var byCount: [String: [Int: LiftRecord]] = [:]
        var byLoad: [String: [Int: LiftRecord]] = [:]
        let history = sessions.filter { $0.date <= today }
        for record in improvements(in: history) where record.date >= since {
            switch record.improvement {
            case .load:
                byCount[record.key, default: [:]][record.reps] = record
            case .count:
                byLoad[record.key, default: [:]][record.load] = record
            }
        }
        // A single set can hold both records. Either one can be beaten independently.
        let standing = byCount.values.flatMap(\.values) + byLoad.values.flatMap(\.values)
        return uniqueSets(standing).sorted { ($0.reps, $0.name, $0.key, $0.load) < ($1.reps, $1.name, $1.key, $1.load) }
    }

    /// First efforts establish a baseline. Repeated slots in a workout share that workout's bests.
    static func all(in sessions: [StudySession]) -> [LiftRecord] {
        uniqueSets(improvements(in: sessions))
    }

    private static func uniqueSets(_ records: [LiftRecord]) -> [LiftRecord] {
        var seen = Set<String>()
        return records.filter { seen.insert($0.id).inserted }
    }

    private static func improvements(in sessions: [StudySession]) -> [LiftRecord] {
        let groups = Dictionary(grouping: sessions) {
            SessionKey(workout: $0.workout, exercise: $0.key, date: $0.date)
        }
        var previous: [String: Bests] = [:]
        var records: [LiftRecord] = []
        for key in groups.keys.sorted(by: { ($0.date, $0.workout, $0.exercise) < ($1.date, $1.workout, $1.exercise) }) {
            // Records compare logged loads directly, including added weight on bodyweight lifts.
            guard let slots = groups[key], let session = slots.first, !session.usesBands,
                  session.timed || !session.repsOnly else { continue }
            var current = Bests()
            for set in slots.flatMap(\.done) {
                guard let count = set.reps, count > 0 else { continue }
                let load = set.load ?? 0
                guard session.timed ? load >= 0 : load > 0 else { continue }
                current.loadByCount[count] = max(current.loadByCount[count] ?? load, load)
                current.countByLoad[load] = max(current.countByLoad[load] ?? count, count)
            }
            var best = previous[session.key] ?? Bests()
            var sessionRecords: [LiftRecord] = []
            func record(count: Int, load: Int, improvement: Improvement) -> LiftRecord {
                LiftRecord(key: session.key, name: session.name, workout: session.workout, date: session.date,
                           reps: count, load: load, timed: session.timed, improvement: improvement)
            }
            for (count, load) in current.loadByCount {
                if let prior = best.loadByCount[count], load > prior {
                    sessionRecords.append(record(count: count, load: load, improvement: .load(load - prior)))
                }
                best.loadByCount[count] = max(best.loadByCount[count] ?? load, load)
            }
            for (load, count) in current.countByLoad {
                if let prior = best.countByLoad[load], count > prior {
                    sessionRecords.append(record(count: count, load: load, improvement: .count(count - prior)))
                }
                best.countByLoad[load] = max(best.countByLoad[load] ?? count, count)
            }
            records += sessionRecords.sorted { ($0.reps, $0.load) < ($1.reps, $1.load) }
            previous[session.key] = best
        }
        return records
    }
}
