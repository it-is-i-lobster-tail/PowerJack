import Foundation

/// One lift's history for its page: estimated max over time, best sets, recent workouts.
struct LiftSummary {
    struct BestSet: Identifiable, Equatable {
        let reps: Int
        let load: Int
        let date: Date
        let isNew: Bool
        var id: Int { reps }
    }

    struct RecentWorkout: Identifiable, Equatable {
        let date: Date
        /// Each run of sets at one load: "275 × 5, 5, 5". Reps-only lifts have no load.
        let groups: [(load: Int?, reps: [Int])]
        var id: Date { date }

        static func == (a: Self, b: Self) -> Bool {
            a.date == b.date && a.groups.map(\.load) == b.groups.map(\.load) && a.groups.map(\.reps) == b.groups.map(\.reps)
        }
    }

    let key: String
    let name: String
    let estimates: Bool
    /// Trained sessions, oldest first.
    let sessions: [StudySession]
    let today: Date
    let calendar: Calendar
    /// Seconds each session's sets claimed, keyed by `StudyHistory.timeID`.
    let seconds: [String: Int]

    /// The rep counts the best sets card lists, when logged.
    static let bestReps = [1, 3, 5, 8, 10, 12]
    static let newDays = 30

    init(key: String, sessions all: [StudySession], today: Date, calendar: Calendar, seconds: [String: Int] = [:]) {
        let sessions = all.filter { $0.key == key && !$0.done.isEmpty && $0.date <= today }.sorted { $0.date < $1.date }
        self.key = key
        name = sessions.last?.name ?? key
        estimates = sessions.contains { EstimatedMax.estimates($0) }
        self.sessions = sessions
        self.today = today
        self.calendar = calendar
        self.seconds = seconds
    }

    // MARK: Work

    /// What the Work card counts. Working sets only, never warm-ups. Time includes the rest before each set.
    enum Measure: CaseIterable {
        case sets, reps, repsPerSet, time

        var title: String {
            switch self {
            case .sets: "Total Sets"
            case .reps: "Total Reps"
            case .repsPerSet: "Reps per Set"
            case .time: "Time"
            }
        }

        /// What one week's bar counts: "Sets each week".
        var weekly: String {
            switch self {
            case .sets: "Sets each week"
            case .reps: "Reps each week"
            case .repsPerSet: "Reps per set each week"
            case .time: "Minutes each week"
            }
        }
    }

    struct Work: Equatable {
        var sets = 0
        var reps = 0
        var seconds = 0
        /// Workouts the exercise was in.
        var times = 0

        func value(_ measure: Measure) -> Double {
            switch measure {
            case .sets: Double(sets)
            case .reps: Double(reps)
            case .repsPerSet: sets > 0 ? Double(reps) / Double(sets) : 0
            case .time: Double(seconds) / 60
            }
        }
    }

    /// One working set with a weight, for reps against weight.
    struct LoadedSet: Identifiable, Equatable {
        let id: Int
        let load: Int
        let reps: Int
    }

    /// The range's working sets that carry a weight.
    func loadedSets(_ range: ChartRange) -> [LoadedSet] {
        guard estimates else { return [] }
        let done = sessions(in: range.interval(today: today, calendar: calendar)).filter(EstimatedMax.estimates).flatMap(\.done)
        return done.enumerated().compactMap { index, set in
            guard let load = set.load, load > 0, let reps = set.reps, reps > 0 else { return nil }
            return LoadedSet(id: index, load: load, reps: reps)
        }
    }

    struct WorkWeek: Identifiable, Equatable {
        let start: Date
        let work: Work
        var id: Date { start }
    }

    /// The work done in the range.
    func work(_ range: ChartRange) -> Work { work(of: sessions(in: range.interval(today: today, calendar: calendar))) }

    /// The work done in the equally long span before the range. Nil for all history.
    func workBefore(_ range: ChartRange) -> Work? {
        range.previousInterval(today: today, calendar: calendar).map { work(of: sessions(in: $0)) }
    }

    /// True when some of the range's sessions have no time, such as sets imported from another app.
    func missingTime(_ range: ChartRange) -> Bool {
        sessions(in: range.interval(today: today, calendar: calendar)).contains { seconds[StudyHistory.timeID($0)] == nil }
    }

    /// Each week's work in the range, oldest first, empty weeks included.
    func workWeeks(_ range: ChartRange) -> [WorkWeek] {
        let weeks = TrainingWeeks(calendar: calendar)
        let interval = range.interval(today: today, calendar: calendar)
        let byWeek = Dictionary(grouping: sessions(in: interval)) { weeks.start(of: $0.date) }
        return weeks.starts(from: interval?.start ?? sessions.first?.date ?? today, through: today).map {
            WorkWeek(start: $0, work: work(of: byWeek[$0] ?? []))
        }
    }

    private func sessions(in interval: DateInterval?) -> [StudySession] {
        guard let interval else { return sessions }
        return sessions.filter { interval.contains($0.date) }
    }

    private func work(of sessions: [StudySession]) -> Work {
        var work = Work(times: Set(sessions.map(\.workout)).count)
        for session in sessions {
            work.sets += session.done.count
            work.reps += session.done.reduce(0) { $0 + ($1.reps ?? 0) }
            work.seconds += seconds[StudyHistory.timeID(session)] ?? 0
        }
        return work
    }

    /// The longest gap, in weeks, a rate of change is measured across. A longer break measures the break.
    static let longestGap = 4
    /// The weeks of how often the exercise was trained that each week's rate is regressed on: the 4 before it.
    /// The week itself is left out, since more workouts in a week mean more chances at a high top set.
    static let rateLags = 1...4

    struct RateOfChange: Equatable {
        /// Percent a week the estimated max is changing now, given the last 4 weeks' training, ± half its 95% range.
        let rate: Double
        let rateMargin: Double
        /// Extra percent a week from training it one more time a week for 4 weeks running, ± half its 95% range.
        let perSession: Double
        let perSessionMargin: Double
        /// Weeks the fit used.
        let weeks: Int

        /// The 95% range for the extra time a week leaves out zero.
        var perSessionIsClear: Bool { abs(perSession) > perSessionMargin }
    }

    /// The estimated max's rate of change over all history, by a distributed lag regression on how often the
    /// exercise was trained (see `DistributedLag`). Each trained week's rate is the change in estimated max from
    /// the last trained week, as a log percent a week. Nil without enough weeks for a fit.
    var rateOfChange: RateOfChange? {
        guard estimates, let first = sessions.first?.date else { return nil }
        let trainingWeeks = TrainingWeeks(calendar: calendar)
        let starts = trainingWeeks.starts(from: first, through: today)
        let maxes = Dictionary(EstimatedMax.weekly(sessions, from: .distantPast, weeks: trainingWeeks)
            .map { ($0.date, $0.tenths) }, uniquingKeysWith: max)
        let workouts = Dictionary(grouping: sessions) { trainingWeeks.start(of: $0.date) }
            .mapValues { Set($0.map(\.workout)).count }
        let x = starts.map { Double(workouts[$0] ?? 0) }
        var y: [Double?] = Array(repeating: nil, count: starts.count)
        var last: (week: Int, tenths: Int)?
        for (t, start) in starts.enumerated() {
            guard let now = maxes[start], now > 0 else { continue }
            if let last, t - last.week <= Self.longestGap {
                y[t] = 100 * log(Double(now) / Double(last.tenths)) / Double(t - last.week)
            }
            last = (t, now)
        }
        guard let model = DistributedLag(y: y, x: x, lags: Self.rateLags),
              let now = model.predicted(week: starts.count - 1, x: x) else { return nil }
        return RateOfChange(rate: now.value, rateMargin: now.margin,
                            perSession: model.longRun, perSessionMargin: model.longRunMargin, weeks: model.rows)
    }

    var lastTrained: Date? { sessions.last?.date }
    /// A hold: its reps show as time.
    var timed: Bool { sessions.contains(where: \.timed) }

    /// Each week's best estimate in the range, oldest first.
    func trend(_ range: ChartRange) -> [MaxPoint] {
        let start = range.interval(today: today, calendar: calendar)?.start ?? .distantPast
        return EstimatedMax.weekly(sessions, from: start, weeks: TrainingWeeks(calendar: calendar))
    }

    /// The latest trained week's estimate, the same point the chart's line ends on, against where the
    /// lift stood coming into the range: the last trained week before it, or the range's first week
    /// when there's nothing earlier.
    func change(_ range: ChartRange) -> MaxChange? {
        let points = trend(range)
        guard let first = points.first, let last = points.last else { return nil }
        let before = EstimatedMax.weekly(sessions, from: .distantPast, weeks: TrainingWeeks(calendar: calendar))
            .last { $0.date < first.date }
        return MaxChange(now: last.tenths, then: (before ?? first).tenths)
    }

    /// The heaviest load at each listed rep count the lift has logged, with when it was first lifted.
    var bestSets: [BestSet] {
        guard estimates else { return [] }
        var best: [Int: (load: Int, date: Date)] = [:]
        for session in sessions where EstimatedMax.estimates(session) {
            for set in session.done {
                guard let reps = set.reps, Self.bestReps.contains(reps), let load = set.load, load > 0 else { continue }
                if load > best[reps]?.load ?? 0 { best[reps] = (load, session.date) }
            }
        }
        let newSince = calendar.date(byAdding: .day, value: -Self.newDays, to: today) ?? today
        return Self.bestReps.compactMap { reps in
            best[reps].map { BestSet(reps: reps, load: $0.load, date: $0.date, isNew: $0.date >= newSince) }
        }
    }

    /// The last 5 sessions, newest first.
    var recent: [RecentWorkout] {
        sessions.suffix(5).reversed().map { session in
            let usesLoad = EstimatedMax.estimates(session)
            var groups: [(load: Int?, reps: [Int])] = []
            for set in session.done {
                let load = usesLoad ? set.load : nil
                let reps = set.reps ?? 0
                if let last = groups.last, last.load == load {
                    groups[groups.count - 1].reps.append(reps)
                } else {
                    groups.append((load, [reps]))
                }
            }
            return RecentWorkout(date: session.date, groups: groups)
        }
    }
}

/// A straight line through points, fitted by least squares.
enum LeastSquares {
    /// Nil with fewer than `minimum` points or when every point sits at one x.
    static func fit(_ points: [(x: Double, y: Double)], minimum: Int = 3) -> (slope: Double, intercept: Double)? {
        guard points.count >= minimum else { return nil }
        let n = Double(points.count)
        let meanX = points.reduce(0) { $0 + $1.x } / n
        let meanY = points.reduce(0) { $0 + $1.y } / n
        let spread = points.reduce(0) { $0 + ($1.x - meanX) * ($1.x - meanX) }
        guard spread > 0 else { return nil }
        let slope = points.reduce(0) { $0 + ($1.x - meanX) * ($1.y - meanY) } / spread
        return (slope, meanY - slope * meanX)
    }
}

/// One muscle's history for its page: working sets each week and the lifts behind them.
struct MuscleSummary {
    struct Week: Identifiable, Equatable {
        let start: Date
        let sets: Int
        var id: Date { start }
    }

    struct LiftSets: Identifiable, Equatable {
        let key: String
        let name: String
        let sets: Int
        var id: String { key }
    }

    let muscle: Muscle
    let weeks: [Week]
    /// The usual week: the median of the last 8 earlier weeks that had a workout.
    let usual: Double?
    let lifts: [LiftSets]

    init(muscle: Muscle, sessions all: [StudySession], range: ChartRange, today: Date, calendar: Calendar) {
        let trainingWeeks = TrainingWeeks(calendar: calendar)
        let trained = all.filter { !$0.done.isEmpty && $0.date <= today }
        let start = range.interval(today: today, calendar: calendar)?.start ?? trained.first?.date ?? today
        let inRange = trained.filter { $0.date >= start && $0.primary == muscle }
        var perWeek: [Date: Int] = [:]
        for session in inRange { perWeek[trainingWeeks.start(of: session.date), default: 0] += session.done.count }
        self.muscle = muscle
        weeks = trainingWeeks.starts(from: start, through: today).map { Week(start: $0, sets: perWeek[$0] ?? 0) }

        let thisWeek = trainingWeeks.start(of: today)
        let earlier = trained.filter { $0.date < thisWeek }
        let active = Array(Set(earlier.map { trainingWeeks.start(of: $0.date) }).sorted().suffix(Usual.weeks))
        var usualWeeks: [Date: Int] = [:]
        for session in earlier where session.primary == muscle {
            let week = trainingWeeks.start(of: session.date)
            if active.contains(week) { usualWeeks[week, default: 0] += session.done.count }
        }
        usual = Usual.median(active.map { Double(usualWeeks[$0] ?? 0) })

        lifts = Dictionary(grouping: inRange, by: \.key).map { key, sessions in
            LiftSets(key: key, name: sessions.last?.name ?? key, sets: sessions.reduce(0) { $0 + $1.done.count })
        }
        .sorted { ($0.sets, $1.name) > ($1.sets, $0.name) }
    }
}
