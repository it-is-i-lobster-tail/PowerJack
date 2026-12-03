import Foundation

/// What the Data home shows: the lifter's main lifts, this week's sets per muscle, workouts this week
/// and new records. Built once per history, since it reads every session.
struct DataSummary {
    struct Lift: Identifiable {
        let key: String
        let name: String
        let change: MaxChange?
        let now: Int
        /// Each week's best estimate over the last 12 weeks, for the sparkline.
        let trend: [MaxPoint]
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
    let muscles: [MuscleWeek]
    let workouts: Workouts?
    /// Records from the last 30 days, newest first.
    let records: [LiftRecord]
    let lifted: Lifted?

    static let trendWeeks = 12
    static let maxMuscles = 6
    static let recordDays = 30

    var isEmpty: Bool { lifts.isEmpty && muscles.isEmpty && workouts == nil && records.isEmpty && lifted == nil }

    init(sessions: [StudySession], today: Date, calendar: Calendar, plannedPerWeek: Int? = nil) {
        let weeks = TrainingWeeks(calendar: calendar)
        let thisWeek = weeks.start(of: today)
        let trained = sessions.filter { !$0.done.isEmpty && $0.date <= today }

        lifts = Self.lifts(trained, today: today, calendar: calendar, weeks: weeks)

        let activeWeeks = Self.usualWeeks(trained, today: today, weeks: weeks)
        muscles = Self.muscles(usual: Self.usualSets(trained, activeWeeks: activeWeeks, weeks: weeks),
                               thisWeek: trained.filter { $0.date >= thisWeek },
                               recentStart: weeks.start(weeksBefore: Usual.weeks, today),
                               all: trained, behind: weeks.isLastDay(today))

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

    /// Loaded lifts by sessions in the last 12 weeks, each with this month's best estimate against
    /// the best of the 4 weeks that ended 8 weeks ago.
    private static func lifts(_ trained: [StudySession], today: Date, calendar: Calendar,
                              weeks: TrainingWeeks) -> [Lift] {
        func daysAgo(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: today) ?? today }
        let trendStart = weeks.start(weeksBefore: trendWeeks - 1, today)
        let nowStart = daysAgo(28)
        let thenEnd = daysAgo(56)
        let thenStart = daysAgo(84)
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)) ?? today
        let byLift = Dictionary(grouping: trained.filter { EstimatedMax.estimates($0) }, by: \.key)
        let ranked = byLift.compactMap { key, sessions -> (lift: Lift, count: Int)? in
            let recent = sessions.filter { $0.date >= daysAgo(84) }
            guard !recent.isEmpty, let now = EstimatedMax.best(in: sessions, from: nowStart, to: end) else { return nil }
            let then = EstimatedMax.best(in: sessions, from: thenStart, to: thenEnd)
            let lift = Lift(key: key, name: sessions.last?.name ?? key, change: then.map { MaxChange(now: now, then: $0) },
                            now: now, trend: EstimatedMax.weekly(sessions, from: trendStart, weeks: weeks))
            return (lift, recent.count)
        }
        return ranked.sorted { ($0.count, $1.lift.name) > ($1.count, $0.lift.name) }.prefix(3).map(\.lift)
    }

    private static func muscles(usual: [Muscle: Double], thisWeek: [StudySession], recentStart: Date,
                                all: [StudySession], behind: Bool) -> [MuscleWeek] {
        let trainedLately = Set(all.filter { $0.date >= recentStart }.compactMap(\.primary))
        let now = setsByMuscle(thisWeek)
        let rows = trainedLately.map { muscle -> MuscleWeek in
            let usual = usual[muscle] ?? 0
            let sets = now[muscle] ?? 0
            return MuscleWeek(muscle: muscle, sets: sets, usual: usual, isBehind: behind && Double(sets) < usual / 2)
        }
        return Array(rows.sorted { ($0.usual, $0.sets, $1.muscle.rawValue) > ($1.usual, $1.sets, $0.muscle.rawValue) }
            .prefix(maxMuscles))
    }

    /// The weeks the usual week looks back over: the last 8 before this one that had a workout, within a year.
    static func usualWeeks(_ trained: [StudySession], today: Date, weeks: TrainingWeeks) -> [Date] {
        let thisWeek = weeks.start(of: today)
        let earlier = trained.filter { $0.date < thisWeek && $0.date >= weeks.start(weeksBefore: 52, today) }
        return Array(Set(earlier.map { weeks.start(of: $0.date) }).sorted().suffix(Usual.weeks))
    }

    /// Each muscle's usual week of sets: the median over `activeWeeks`, a week without that muscle counting as zero.
    static func usualSets(_ trained: [StudySession], activeWeeks: [Date], weeks: TrainingWeeks) -> [Muscle: Double] {
        let active = Set(activeWeeks)
        var perWeek: [Muscle: [Date: Int]] = [:]
        for session in trained {
            let week = weeks.start(of: session.date)
            guard let muscle = session.primary, active.contains(week) else { continue }
            perWeek[muscle, default: [:]][week, default: 0] += session.done.count
        }
        return perWeek.mapValues { counts in Usual.median(activeWeeks.map { Double(counts[$0] ?? 0) }) ?? 0 }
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
