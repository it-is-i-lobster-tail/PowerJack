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
        let sets: Double
        let usual: Double
        /// Under half the usual sets on the week's last day.
        let isBehind: Bool
        var id: Muscle { muscle }
    }

    struct Workouts {
        let today: Date
        let calendar: Calendar
        let goal: Int?
        let usual: Int?
        let byDay: [Date: [LoggedWorkout]]
        let firstDay: Date
        var dateStyle: Date.FormatStyle { Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone) }
        var currentWeek: Date { TrainingWeeks(calendar: calendar).start(of: today) }
        func days(in week: Date) -> [Date] {
            (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: week) }
        }
        var done: Int { days(in: currentWeek).reduce(0) { $0 + byDay[$1, default: []].count } }
    }

    struct LoggedWorkout: Identifiable {
        let id: String
        let date: Date
        let name: String
        let exercises: [StudySession]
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
    /// Standing records from the last 30 days, in rep order.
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

        var workoutCalendar = calendar
        workoutCalendar.firstWeekday = 2 // The workout strip runs Monday through Sunday.
        let workoutWeeks = TrainingWeeks(calendar: workoutCalendar)
        let logs = Dictionary(grouping: trained, by: \.workout).compactMap { id, rows -> LoggedWorkout? in
            let exercises = rows.sorted { $0.slot < $1.slot }
            guard let first = exercises.first else { return nil }
            return LoggedWorkout(id: id, date: first.date, name: first.routine.isEmpty ? "Workout" : first.routine,
                                 exercises: exercises)
        }.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
        if let oldest = logs.last {
            let goal = plannedPerWeek.flatMap { $0 > 0 ? $0 : nil }
            let firstDay = workoutCalendar.startOfDay(for: oldest.date)
            workouts = Workouts(today: today, calendar: workoutCalendar, goal: goal,
                                usual: goal == nil ? Self.usualWorkouts(logs, weeks: workoutWeeks, today: today) : nil,
                                byDay: Dictionary(grouping: logs, by: { workoutCalendar.startOfDay(for: $0.date) }),
                                firstDay: firstDay)
        } else {
            workouts = nil
        }

        records = LiftRecord.recent(in: trained, today: today, calendar: calendar)
        lifted = Self.lifted(trained, today: today, calendar: calendar)
    }

    /// Average workouts per completed week, with a linear fade from last week (52) to a year ago (1).
    private static func usualWorkouts(_ logs: [LoggedWorkout], weeks: TrainingWeeks, today: Date) -> Int? {
        let counts = Dictionary(grouping: logs, by: { weeks.start(of: $0.date) }).mapValues(\.count)
        guard let first = counts.keys.min() else { return nil }
        var total = 0
        var weights = 0
        for age in 1...52 {
            let start = weeks.start(weeksBefore: age, today)
            guard start >= first else { break }
            let weight = 53 - age
            total += counts[start, default: 0] * weight
            weights += weight
        }
        guard total > 0 else { return nil }
        return Int((Double(total) / Double(weights)).rounded())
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
        let trainedLately = Set(all.filter { $0.date >= recentStart }.flatMap(\.creditedMuscles))
        let now = setsByMuscle(thisWeek)
        var perWeek: [Muscle: [Date: Double]] = [:]
        for session in window {
            for muscle in session.creditedMuscles {
                perWeek[muscle, default: [:]][weeks.start(of: session.date), default: 0] += session.sets(for: [muscle])
            }
        }
        let rows = trainedLately.map { muscle -> MuscleWeek in
            let usual = Usual.median(activeWeeks.map { perWeek[muscle]?[$0] ?? 0 }) ?? 0
            let sets = now[muscle] ?? 0
            return MuscleWeek(muscle: muscle, sets: sets, usual: usual, isBehind: behind && sets < usual / 2)
        }
        return Array(rows.sorted { ($0.usual, $0.sets, $1.muscle.rawValue) > ($1.usual, $1.sets, $0.muscle.rawValue) }
            .prefix(maxMuscles))
    }

    /// Completed working sets per muscle: whole for each lift's main muscle, in part for each muscle it assists.
    static func setsByMuscle(_ sessions: [StudySession]) -> [Muscle: Double] {
        sessions.reduce(into: [:]) { counts, session in
            for muscle in session.creditedMuscles { counts[muscle, default: 0] += session.sets(for: [muscle]) }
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
