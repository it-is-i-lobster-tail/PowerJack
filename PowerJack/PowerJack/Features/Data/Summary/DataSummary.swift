import Foundation

/// The same exercise selection drives the search tile and its destination.
struct ExerciseListFilter: Hashable {
    let name: String
    let muscles: Set<Muscle>
    let keys: Set<String>

    func matches(_ lift: DataSummary.Lift) -> Bool {
        if !keys.isEmpty { return keys.contains(lift.key) }
        return !muscles.isDisjoint(with: lift.primaryMuscles)
    }
}

/// What the Data home shows: the lifter's main lifts, this week's sets per muscle, workouts this week
/// and new records. Built once per history, since it reads every session.
struct DataSummary {
    struct Lift: Identifiable {
        let key: String
        let name: String
        let primaryMuscles: Set<Muscle>
        /// The same change the lift's page shows for `range`.
        let change: MaxChange?
        let now: Int
        /// Each week's best estimate over `range`, for the sparkline. Empty when it wasn't trained in the range.
        let trend: [MaxPoint]
        let lastTrained: Date
        /// Workouts in the last 12 weeks.
        let recent: Int
        var id: String { key }
    }

    struct MuscleWeek: Identifiable {
        let muscle: Muscle
        let sets: Int
        let usual: Double
        /// Under half the usual sets on the week's last day.
        let isBehind: Bool
        var id: Muscle { muscle }
    }

    struct Workouts {
        let done: Int
        /// The program's days per week, or the usual workouts in a week.
        let goal: Int?
        /// Workouts in each of the last 12 weeks, oldest first, this week last.
        let weeks: [Int]
    }

    struct Lifted {
        /// This month so far, in tenths of a pound × reps.
        let month: Int
        /// The same days of last month.
        let lastMonth: Int
        /// The last 6 calendar months, oldest first, this month last.
        let months: [Int]
        var change: Int? { TotalLifted.percentChange(month, from: lastMonth) }
    }

    /// Top lift first. The home shows the first in full and the next two in a row.
    let lifts: [Lift]
    /// Every lift with an estimated max, most trained first, for the Exercises page.
    let exercises: [Lift]
    let muscles: [MuscleWeek]
    let workouts: Workouts?
    /// Records from the last 30 days, newest first.
    let records: [LiftRecord]
    /// The lifts with a record in the last 30 days.
    var recordKeys: Set<String> { Set(records.map(\.key)) }
    let lifted: Lifted?

    static let trendWeeks = 12
    /// The span the Strength card's change and sparkline cover: the lift page's default range, so they match.
    static let range = ChartRange.pageDefault
    static let maxMuscles = 6
    static let recordDays = 30

    var isEmpty: Bool { lifts.isEmpty && muscles.isEmpty && workouts == nil && records.isEmpty && lifted == nil }

    init(sessions: [StudySession], today: Date, calendar: Calendar, plannedPerWeek: Int? = nil) {
        let weeks = TrainingWeeks(calendar: calendar)
        let thisWeek = weeks.start(of: today)
        let trained = sessions.filter { !$0.done.isEmpty && $0.date <= today }

        exercises = Self.exercises(trained, today: today, calendar: calendar)
        lifts = Array(exercises.filter { $0.recent > 0 && !$0.trend.isEmpty }.prefix(3))

        // The usual week looks back over earlier weeks that had a workout.
        let earlier = trained.filter { $0.date < thisWeek && $0.date >= weeks.start(weeksBefore: 52, today) }
        let activeWeeks = Array(Set(earlier.map { weeks.start(of: $0.date) }).sorted().suffix(Usual.weeks))
        let usualStart = activeWeeks.first ?? thisWeek
        let window = earlier.filter { $0.date >= usualStart }

        muscles = Self.muscles(window: window, thisWeek: trained.filter { $0.date >= thisWeek },
                               activeWeeks: activeWeeks, recentStart: weeks.start(weeksBefore: Usual.weeks, today),
                               all: trained, behind: weeks.isLastDay(today), weeks: weeks)

        let counts = Dictionary(grouping: trained, by: { weeks.start(of: $0.date) })
            .mapValues { Set($0.map(\.workout)).count }
        let usualWorkouts = Usual.median(activeWeeks.map { Double(counts[$0] ?? 0) }).map { Int($0.rounded()) }
        let goal = plannedPerWeek.flatMap { $0 > 0 ? $0 : nil } ?? usualWorkouts
        let shown = (0..<Self.trendWeeks).reversed().map { weeks.start(weeksBefore: $0, today) }
        let weekCounts = shown.map { counts[$0] ?? 0 }
        workouts = weekCounts.contains { $0 > 0 }
            ? Workouts(done: counts[thisWeek] ?? 0, goal: goal, weeks: weekCounts) : nil

        let recordStart = calendar.date(byAdding: .day, value: -Self.recordDays, to: today) ?? today
        records = LiftRecord.all(in: trained).filter { $0.date >= recordStart }.reversed()
        lifted = Self.lifted(trained, today: today, calendar: calendar)
    }

    /// This month's total lifted against the same days of last month, and the last 6 months.
    static func lifted(_ trained: [StudySession], today: Date, calendar: Calendar) -> Lifted? {
        guard let month = calendar.dateInterval(of: .month, for: today),
              let lastMonth = calendar.date(byAdding: .month, value: -1, to: month.start) else { return nil }
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)) ?? today
        let elapsed = calendar.dateComponents([.day], from: month.start, to: end).day ?? 0
        let lastMonthEnd = min(month.start, calendar.date(byAdding: .day, value: elapsed, to: lastMonth) ?? month.start)
        let months = (0..<6).reversed().map { back -> Int in
            guard let start = calendar.date(byAdding: .month, value: -back, to: month.start),
                  let next = calendar.date(byAdding: .month, value: 1, to: start) else { return 0 }
            return TotalLifted.tenths(trained, from: start, to: min(next, end))
        }
        guard months.contains(where: { $0 > 0 }) else { return nil }
        return Lifted(month: TotalLifted.tenths(trained, from: month.start, to: end),
                      lastMonth: TotalLifted.tenths(trained, from: lastMonth, to: lastMonthEnd), months: months)
    }

    /// Every loaded lift, ranked by workouts in the last 12 weeks and then by all its workouts, each with
    /// its change the way the lift's page counts it over `range`.
    private static func exercises(_ trained: [StudySession], today: Date, calendar: Calendar) -> [Lift] {
        let recentStart = calendar.date(byAdding: .day, value: -84, to: today) ?? today
        let byLift = Dictionary(grouping: trained.filter { EstimatedMax.estimates($0) }, by: \.key)
        return byLift.compactMap { key, sessions -> (lift: Lift, total: Int)? in
            let summary = LiftSummary(key: key, sessions: sessions, today: today, calendar: calendar)
            let trend = summary.trend(range)
            guard let now = trend.last?.tenths ?? summary.trend(.all).last?.tenths,
                  let last = summary.lastTrained else { return nil }
            let lift = Lift(key: key, name: summary.name, primaryMuscles: Set(sessions.compactMap(\.primary)),
                            change: trend.isEmpty ? nil : summary.change(range), now: now,
                            trend: trend, lastTrained: last, recent: sessions.filter { $0.date >= recentStart }.count)
            return (lift, sessions.count)
        }
        .sorted { ($0.lift.recent, $0.total, $1.lift.name) > ($1.lift.recent, $1.total, $0.lift.name) }
        .map(\.lift)
    }

    private static func muscles(window: [StudySession], thisWeek: [StudySession], activeWeeks: [Date],
                                recentStart: Date, all: [StudySession], behind: Bool,
                                weeks: TrainingWeeks) -> [MuscleWeek] {
        let trainedLately = Set(all.filter { $0.date >= recentStart }.compactMap(\.primary))
        let now = setsByMuscle(thisWeek)
        var perWeek: [Muscle: [Date: Int]] = [:]
        for session in window {
            guard let muscle = session.primary else { continue }
            perWeek[muscle, default: [:]][weeks.start(of: session.date), default: 0] += session.done.count
        }
        let rows = trainedLately.map { muscle -> MuscleWeek in
            let usual = Usual.median(activeWeeks.map { Double(perWeek[muscle]?[$0] ?? 0) }) ?? 0
            let sets = now[muscle] ?? 0
            return MuscleWeek(muscle: muscle, sets: sets, usual: usual, isBehind: behind && Double(sets) < usual / 2)
        }
        return Array(rows.sorted { ($0.usual, $0.sets, $1.muscle.rawValue) > ($1.usual, $1.sets, $0.muscle.rawValue) }
            .prefix(maxMuscles))
    }

    /// Completed working sets, each counted once for its lift's primary muscle.
    static func setsByMuscle(_ sessions: [StudySession]) -> [Muscle: Int] {
        sessions.reduce(into: [:]) { counts, session in
            if let muscle = session.primary { counts[muscle, default: 0] += session.done.count }
        }
    }
}

extension DataSummary {
    private static var kept: (revision: Int, plan: Int?, summary: DataSummary)?

    /// The summary for this history, reused until the history or the program changes.
    static func current(for history: StudyHistory, plannedPerWeek: Int?) -> DataSummary {
        if let kept, kept.revision == history.revision, kept.plan == plannedPerWeek { return kept.summary }
        let summary = DataSummary(sessions: history.sessions, today: history.today, calendar: history.calendar,
                                  plannedPerWeek: plannedPerWeek)
        kept = (history.revision, plannedPerWeek, summary)
        return summary
    }
}
