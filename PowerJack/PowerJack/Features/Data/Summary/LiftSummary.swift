import Foundation

/// How far back a lift or muscle page looks.
enum DataRange: String, CaseIterable, Identifiable {
    case threeMonths = "3M", sixMonths = "6M", year = "1Y", all = "All"

    var id: Self { self }

    /// The first day shown, or nil for all history.
    func start(before today: Date, calendar: Calendar) -> Date? {
        let months: Int
        switch self {
        case .threeMonths: months = 3
        case .sixMonths: months = 6
        case .year: months = 12
        case .all: return nil
        }
        return calendar.date(byAdding: .month, value: -months, to: calendar.startOfDay(for: today))
    }

    /// "in 6 months", for a change over the range.
    var span: String {
        switch self {
        case .threeMonths: "in 3 months"
        case .sixMonths: "in 6 months"
        case .year: "in a year"
        case .all: "in all"
        }
    }

    var accessibilityName: String {
        switch self {
        case .threeMonths: "3 months"
        case .sixMonths: "6 months"
        case .year: "1 year"
        case .all: "All history"
        }
    }
}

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

    /// The rep counts the best sets card lists, when logged.
    static let bestReps = [1, 3, 5, 8, 10, 12]
    static let newDays = 30

    init(key: String, sessions all: [StudySession], today: Date, calendar: Calendar) {
        let sessions = all.filter { $0.key == key && !$0.done.isEmpty && $0.date <= today }.sorted { $0.date < $1.date }
        self.key = key
        name = sessions.last?.name ?? key
        estimates = sessions.contains { EstimatedMax.estimates($0) }
        self.sessions = sessions
        self.today = today
        self.calendar = calendar
    }

    var lastTrained: Date? { sessions.last?.date }
    /// A hold: its reps show as time.
    var timed: Bool { sessions.contains(where: \.timed) }

    /// Each week's best estimate in the range, oldest first.
    func trend(_ range: DataRange) -> [MaxPoint] {
        let start = range.start(before: today, calendar: calendar) ?? .distantPast
        return EstimatedMax.weekly(sessions, from: start, weeks: TrainingWeeks(calendar: calendar))
    }

    /// The best estimate of the last 4 trained weeks against the best of the range's first 4 weeks.
    func change(_ range: DataRange) -> MaxChange? {
        let points = trend(range)
        guard let first = points.first, let last = points.last else { return nil }
        func plus(_ days: Int, _ date: Date) -> Date { calendar.date(byAdding: .day, value: days, to: date) ?? date }
        let now = points.filter { $0.date > plus(-28, last.date) }.map(\.tenths).max() ?? last.tenths
        let then = points.filter { $0.date < plus(28, first.date) }.map(\.tenths).max() ?? first.tenths
        return MaxChange(now: now, then: then)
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

    init(muscle: Muscle, sessions all: [StudySession], range: DataRange, today: Date, calendar: Calendar) {
        let trainingWeeks = TrainingWeeks(calendar: calendar)
        let trained = all.filter { !$0.done.isEmpty && $0.date <= today }
        let start = range.start(before: today, calendar: calendar) ?? trained.first?.date ?? today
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
