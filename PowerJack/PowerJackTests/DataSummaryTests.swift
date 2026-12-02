import Foundation
import SwiftData
import Testing

@testable import PowerJack

/// The Data home's numbers: estimated max change, the usual week, records and calendar weeks.
@MainActor
struct DataSummaryTests {
    /// Monday-first weeks. Tuesday Nov 24, 2026 is "today".
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.firstWeekday = 2
        return calendar
    }()
    static let today = date(11, 24)

    static func date(_ month: Int, _ day: Int, hour: Int = 18) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    static func daysAgo(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: today)! }

    /// A lift on one day, with sets of (reps, pounds).
    static func session(_ date: Date, workout: String? = nil, _ sets: [(Int, Int)]) -> StudySession {
        lift("squat", date, workout: workout, sets)
    }

    static func lift(_ key: String, _ date: Date, muscle: Muscle = .quads, workout: String? = nil,
                     loaded: Bool = true, _ sets: [(Int, Int)]) -> StudySession {
        StudySession(
            date: date, workout: workout ?? "w-\(date.timeIntervalSinceReferenceDate)", routine: "", block: nil,
            blockWeek: nil, seconds: nil, finished: true, slot: 0, superset: false, key: key, name: key.capitalized,
            planned: nil, primary: muscle, assisting: nil, loaded: loaded, repsOnly: !loaded, targetRIR: nil,
            sets: sets.map { StudySet(reps: $0.0, load: loaded ? $0.1 * 10 : nil, status: .complete) },
            warmups: [StudySet(reps: 5, load: 450, status: .complete)])
    }

    // MARK: Pure math

    @Test("An estimated max within 1% reads as flat")
    func maxChange() {
        #expect(MaxChange(now: 3030, then: 3000).isFlat)
        #expect(MaxChange(now: 2970, then: 3000).isFlat)
        #expect(MaxChange(now: 3150, then: 3000).isUp)
        #expect(MaxChange(now: 3150, then: 3000).delta == 150)
        let down = MaxChange(now: 2800, then: 3000)
        #expect(!down.isFlat && !down.isUp)
    }

    @Test("The usual week is the median")
    func median() {
        #expect(Usual.median([]) == nil)
        #expect(Usual.median([4, 1, 9]) == 4)
        #expect(Usual.median([10, 2, 8, 4]) == 6)
    }

    @Test("Weeks follow the calendar's first weekday")
    func weekBuckets() {
        let sunday = Self.date(11, 22)
        let monday = TrainingWeeks(calendar: Self.calendar)
        #expect(monday.start(of: sunday) == Self.calendar.startOfDay(for: Self.date(11, 16)))
        #expect(monday.isLastDay(sunday))
        var sundayFirst = Self.calendar
        sundayFirst.firstWeekday = 1
        let weeks = TrainingWeeks(calendar: sundayFirst)
        #expect(weeks.start(of: sunday) == sundayFirst.startOfDay(for: sunday))
        #expect(weeks.isLastDay(Self.date(11, 21)))
        #expect(weeks.starts(from: Self.date(11, 1), through: Self.date(11, 22)).count == 4)
    }

    @Test("A record is a heavier load than before at that rep count")
    func records() {
        let sessions = [
            Self.session(Self.date(9, 1), [(5, 225), (5, 225), (3, 245)]),
            Self.session(Self.date(9, 8), [(5, 235), (5, 245), (3, 240)]),
            Self.session(Self.date(9, 15), [(5, 245), (15, 300), (8, 200)]),
            Self.lift("curl", Self.date(9, 15), muscle: .biceps, loaded: false, [(5, 0), (8, 0)]),
        ]
        let records = LiftRecord.all(in: sessions)
        // Sept 1 sets the bar. Sept 8 beats 5 reps once, at its heaviest; 3 reps went lighter.
        #expect(records.map { $0.reps } == [5])
        #expect(records.first?.load == 2450)
        #expect(records.first?.date == Self.date(9, 8))
    }

    // MARK: Home

    @Test("Strength compares this month's best estimate with the 4 weeks that ended 8 weeks ago")
    func strength() throws {
        var sessions: [StudySession] = []
        for week in 0..<12 {
            let pounds = 300 - week * 5
            sessions.append(Self.session(Self.daysAgo(week * 7 + 1), [(5, pounds)]))
            if week < 6 { sessions.append(Self.lift("bench", Self.daysAgo(week * 7 + 2), muscle: .chest, [(5, 200)])) }
        }
        let summary = DataSummary(sessions: sessions, today: Self.today, calendar: Self.calendar)
        let top = try #require(summary.lifts.first)
        #expect(top.key == "squat")
        let now = try #require(ProgramExerciseHistory.estimate(load: 3000, reps: 5, rating: nil)).tenthsPounds
        #expect(top.now == now)
        let change = try #require(top.change)
        // Then: weeks 8...11 ago, the best of which is week 8 at 260.
        #expect(change.then == ProgramExerciseHistory.estimate(load: 2600, reps: 5, rating: nil)?.tenthsPounds)
        #expect(change.isUp)
        #expect(summary.lifts.map(\.key) == ["squat", "bench"])
        // Bench is newer than 8 weeks, so it has no change to show.
        #expect(summary.lifts.last?.change == nil)
        #expect(top.trend.count == 12)
    }

    @Test("Sets per muscle count this week's working sets against the usual week")
    func muscles() throws {
        var sessions: [StudySession] = []
        // Eight earlier weeks: quads 6, 8, 10, ... sets; biceps 4 sets in only some weeks.
        for week in 1...8 {
            let day = Self.daysAgo(week * 7)
            sessions.append(Self.session(day, Array(repeating: (5, 200), count: 4 + week * 2 % 6)))
            if week.isMultiple(of: 2) { sessions.append(Self.lift("curl", day, muscle: .biceps, [(10, 30), (10, 30), (10, 30), (10, 30)])) }
        }
        // This week: 2 quad sets on Monday.
        sessions.append(Self.session(Self.date(11, 23), [(5, 200), (5, 200)]))
        let summary = DataSummary(sessions: sessions, today: Self.today, calendar: Self.calendar)
        let quads = try #require(summary.muscles.first { $0.muscle == .quads })
        #expect(quads.sets == 2)
        let weekly = (1...8).map { Double(4 + $0 * 2 % 6) }
        #expect(quads.usual == Usual.median(weekly))
        #expect(!quads.isBehind, "Tuesday isn't the week's last day")
        let biceps = try #require(summary.muscles.first { $0.muscle == .biceps })
        #expect(biceps.usual == 2, "Weeks with a workout but no curls count as zero")
        #expect(summary.muscles.first?.muscle == .quads)

        let sunday = DataSummary(sessions: sessions, today: Self.date(11, 29), calendar: Self.calendar)
        #expect(try #require(sunday.muscles.first { $0.muscle == .quads }).isBehind)
        #expect(try #require(sunday.muscles.first { $0.muscle == .biceps }).isBehind)
    }

    @Test("This week's goal is the program's days, else the usual workouts per week")
    func workouts() throws {
        var sessions: [StudySession] = []
        for week in 1...8 {
            for day in 0..<3 { sessions.append(Self.session(Self.daysAgo(week * 7 + day), [(5, 200)])) }
        }
        sessions.append(Self.session(Self.date(11, 23), [(5, 200)]))
        sessions.append(Self.lift("bench", Self.date(11, 23), workout: sessions.last!.workout, [(5, 200)]))
        let usual = try #require(DataSummary(sessions: sessions, today: Self.today, calendar: Self.calendar).workouts)
        #expect(usual.done == 1, "Two lifts in one workout count once")
        #expect(usual.goal == 3)
        #expect(usual.weeks.count == 12)
        #expect(usual.weeks.last == 1)
        let planned = DataSummary(sessions: sessions, today: Self.today, calendar: Self.calendar, plannedPerWeek: 4)
        #expect(planned.workouts?.goal == 4)
    }

    @Test("No history leaves every card empty")
    func empty() {
        #expect(DataSummary(sessions: [], today: Self.today, calendar: Self.calendar).isEmpty)
    }

    // MARK: Lift and muscle pages

    @Test("Best sets list the heaviest load at each rep count, new within 30 days")
    func bestSets() {
        let sessions = [
            Self.session(Self.date(6, 1), [(5, 225), (3, 245), (1, 275)]),
            Self.session(Self.date(11, 20), [(5, 235), (5, 235), (4, 250)]),
        ]
        let lift = LiftSummary(key: "squat", sessions: sessions, today: Self.today, calendar: Self.calendar)
        #expect(lift.bestSets.map(\.reps) == [1, 3, 5])
        #expect(lift.bestSets.map(\.load) == [2750, 2450, 2350])
        #expect(lift.bestSets.map(\.isNew) == [false, false, true])
        #expect(lift.lastTrained == Self.date(11, 20))
    }

    @Test("Recent workouts group runs of one load")
    func recent() {
        let sessions = [Self.session(Self.date(11, 20), [(5, 225), (5, 275), (5, 275), (4, 275)]),
                        Self.lift("pull-up", Self.date(11, 21), muscle: .back, loaded: false, [(12, 0), (10, 0)])]
        let squat = LiftSummary(key: "squat", sessions: sessions, today: Self.today, calendar: Self.calendar)
        #expect(DataFormat.sets(squat.recent[0].groups, unit: .pounds) == "225 × 5 · 275 × 5, 5, 4")
        let pullUp = LiftSummary(key: "pull-up", sessions: sessions, today: Self.today, calendar: Self.calendar)
        #expect(!pullUp.estimates)
        #expect(DataFormat.sets(pullUp.recent[0].groups, unit: .pounds) == "12, 10 reps")
    }

    @Test("A lift that keeps getting stronger reads as up over 3 months")
    func liftChange() throws {
        let sessions = (0..<20).map { Self.session(Self.daysAgo($0 * 7), [(5, 300 - $0 * 5)]) }
        let lift = LiftSummary(key: "squat", sessions: sessions, today: Self.today, calendar: Self.calendar)
        let change = try #require(lift.change(.threeMonths))
        #expect(change.now == ProgramExerciseHistory.estimate(load: 3000, reps: 5, rating: nil)?.tenthsPounds)
        #expect(change.isUp)
        #expect(lift.trend(.threeMonths).count < lift.trend(.all).count)
    }

    @Test("The estimated max headline is the latest week, compared with where the lift stood before the range")
    func liftChangeUsesLatestWeek() throws {
        // A peak three weeks ago, then lighter weeks: the headline is the latest week, not the peak.
        let loads = [(35, 280), (21, 320), (14, 290), (7, 290), (0, 290)]
        let sessions = loads.map { Self.session(Self.daysAgo($0.0), [(5, $0.1)]) }
        let lift = LiftSummary(key: "squat", sessions: sessions, today: Self.today, calendar: Self.calendar)
        let estimate = { (load: Int) in ProgramExerciseHistory.estimate(load: load * 10, reps: 5, rating: nil)?.tenthsPounds }

        let month = try #require(lift.change(.month))
        #expect(month.now == estimate(290))
        #expect(month.now == lift.trend(.month).last?.tenths)
        // The month starts after the 280 week, so that's where the lift stood coming in.
        #expect(month.then == estimate(280))
        #expect(month.isUp)

        // Last week has one point; it compares with the week before instead of itself.
        let week = try #require(lift.change(.week))
        #expect(week.now == estimate(290))
        #expect(week.then == estimate(290))
        #expect(week.isFlat)
    }

    @Test("The muscle page counts weekly sets and the lifts behind them")
    func musclePage() {
        let sessions = [
            Self.session(Self.date(11, 2), [(5, 200), (5, 200)]),
            Self.lift("leg press", Self.date(11, 3), [(10, 300), (10, 300), (10, 300)]),
            Self.lift("curl", Self.date(11, 3), muscle: .biceps, [(10, 30)]),
            Self.session(Self.date(11, 23), [(5, 200)]),
        ]
        let summary = MuscleSummary(muscle: .quads, sessions: sessions, range: .threeMonths, today: Self.today,
                                    calendar: Self.calendar)
        #expect(summary.weeks.last?.sets == 1)
        #expect(summary.weeks.map(\.sets).reduce(0, +) == 6)
        #expect(summary.lifts.map(\.key) == ["leg press", "squat"])
        #expect(summary.lifts.map(\.sets) == [3, 3])
    }

    // MARK: Speed

    @Test("The home builds quickly from years of training")
    func speed() {
        let lifts = ["squat", "bench", "deadlift", "row", "press", "curl"]
        var sessions: [StudySession] = []
        for day in 0..<1_000 {
            for (index, lift) in lifts.enumerated() where (day + index) % 2 == 0 {
                sessions.append(Self.lift(lift, Self.daysAgo(day), muscle: Muscle.allCases[index],
                                             [(5, 200 + day % 50), (5, 200 + day % 50), (5, 200 + day % 50)]))
            }
        }
        #expect(sessions.count >= 3_000)
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            _ = DataSummary(sessions: sessions, today: Self.today, calendar: Self.calendar)
        }
        print("DataSummary built from \(sessions.count) sessions in \(elapsed)")
        #expect(elapsed < .milliseconds(500))
    }
}
