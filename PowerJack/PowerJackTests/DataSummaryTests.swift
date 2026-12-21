import Foundation
import SwiftData
import SwiftUI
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
        let records = LiftRecord.recent(in: sessions, today: Self.date(9, 15), calendar: Self.calendar)
        // Sept 1 sets the bar. Sept 8 beats 5 reps once, at its heaviest; 3 reps went lighter.
        #expect(records.map { $0.reps } == [5])
        #expect(records.first?.load == 2450)
        #expect(records.first?.date == Self.date(9, 8))
    }

    @Test("Consecutive heavier squats show each day's PR and keep the latest in Data", arguments: [5, 15])
    func consecutiveWeightRecords(reps: Int) throws {
        let baseline = Self.session(Self.daysAgo(2), [(reps, 95)])
        let first = Self.session(Self.daysAgo(1), [(reps, 100)])
        let second = Self.session(Self.today, [(reps, 105)])
        var parts = HistoryParts()
        parts.imported = [second, baseline, first]
        let history = StudyHistory(parts: parts, unit: .pounds, today: Self.today, calendar: Self.calendar)
        let dayOne = WorkoutSummaryRecords(workout: first.workout, history: history)
        let dayTwo = WorkoutSummaryRecords(workout: second.workout, history: history)
        #expect(dayOne.entries.map(\.load) == [1000])
        #expect(dayTwo.entries.map(\.load) == [1050])
        let record = try #require(dayTwo.entries.first)
        #expect(record.setLabel(unit: .pounds) == "105 lb × \(reps) reps")
        #expect(record.improvementLabel(unit: .pounds) == "+5 lb")
        let data = DataSummary(sessions: history.sessions, today: Self.today, calendar: Self.calendar)
        #expect(data.records == [record])
    }

    @Test("Weighted pull-ups compare added weight even without a strength estimate")
    func addedWeightRecords() {
        func pullUp(_ days: Int, _ pounds: Int) -> StudySession {
            var session = Self.lift("pull-up", Self.daysAgo(days), [(6, pounds)])
            session.loaded = false
            return session
        }
        var parts = HistoryParts()
        parts.imported = [pullUp(2, 10), pullUp(1, 15), pullUp(0, 20)]
        let history = StudyHistory(parts: parts, unit: .pounds, today: Self.today, calendar: Self.calendar)
        let summary = WorkoutSummaryRecords(workout: parts.imported[2].workout, history: history)
        let data = DataSummary(sessions: history.sessions, today: Self.today, calendar: Self.calendar)
        #expect(summary.entries.map(\.improvement) == [.load(50)])
        #expect(data.records.map(\.load) == [200])
        #expect(data.records == summary.entries)
        #expect(data.lifts.isEmpty)
    }

    @Test("The workout summary and Data records page display the heavier set")
    func weightRecordScreens() async throws {
        var parts = HistoryParts()
        parts.imported = [
            Self.session(Self.daysAgo(2), [(15, 95)]),
            Self.session(Self.daysAgo(1), [(15, 100)]),
            Self.session(Self.today, workout: "today", [(15, 105)]),
        ]
        let history = StudyHistory(parts: parts, unit: .pounds, today: Self.today, calendar: Self.calendar)
        let records = WorkoutSummaryRecords(workout: "today", history: history)
        let summary = try await HostedView(NavigationStack {
            ExerciseSummaryView(setCounts: [MuscleSetCount(muscle: .quads, sets: 1)],
                                records: records, onContinue: {})
        })
        defer { summary.close() }
        #expect(summary.labels.contains { $0.contains("105 lb × 15 reps") })
        #expect(summary.labels.contains { $0.contains("+5 lb") })

        let data = DataSummary(sessions: history.sessions, today: Self.today, calendar: Self.calendar)
        let page = try await HostedView(NavigationStack {
            RecordsPage(records: data.records, unit: .pounds, today: Self.today, calendar: Self.calendar)
        })
        defer { page.close() }
        #expect(page.labels.contains { $0.contains("105 lb × 15 reps") })
    }

    @Test("Standing rep records update at the same load without duplicating a weight PR")
    func standingRepRecords() {
        let baseline = Self.session(Self.daysAgo(40), [(5, 190), (7, 185)])
        let extra = Self.session(Self.daysAgo(3), [(6, 190)])
        let both = Self.session(Self.daysAgo(2), [(7, 190)])
        let tie = Self.session(Self.daysAgo(1), [(7, 190)])
        let heavier = Self.session(Self.today, [(7, 195)])
        func standing(_ sessions: [StudySession]) -> [LiftRecord] {
            LiftRecord.recent(in: sessions, today: Self.today, calendar: Self.calendar)
        }
        #expect(standing([baseline, extra]).map(\.improvement) == [.count(1)])
        let history = [baseline, extra, both, tie]
        #expect(standing(history).map(\.workout) == [both.workout])
        #expect(LiftRecord.all(in: history).map(\.workout) == [extra.workout, both.workout])
        // Seven reps at 190 still stands even after the seven-rep weight record moves to 195.
        #expect(standing(history + [heavier]).map(\.load) == [1900, 1950])
    }

    @Test("Timed holds compare the same duration or weight, including bodyweight holds")
    func holdRecords() {
        var old = Self.lift("weighted-plank", Self.date(9, 1), [(6, 30), (10, 25)])
        old.timed = true
        var new = Self.lift("weighted-plank", Self.date(9, 8), [(6, 35), (12, 25)])
        new.timed = true
        var plank = Self.lift("plank", Self.date(9, 1), loaded: false, [(9, 0)])
        plank.timed = true
        var longer = Self.lift("plank", Self.date(9, 8), loaded: false, [(12, 0), (10, 0)])
        longer.timed = true

        let records = LiftRecord.all(in: [new, old, longer, plank])
        #expect(records.map(\.workout).allSatisfy { $0 == new.workout })
        #expect(records.filter { $0.key == new.key }.map(\.improvement) == [.load(50), .count(2)])
        #expect(records.filter { $0.key == plank.key }.map(\.improvement) == [.count(3)])
        #expect(records.first(where: { $0.key == plank.key })?.setLabel(unit: .pounds) == "1:00 hold")
    }

    // MARK: Home

    @Test("Strength compares the latest week's estimate with where the lift stood coming into the last 3 months")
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
        // Nothing came before the range, so then is its first week: 11 weeks ago at 245.
        #expect(change.then == ProgramExerciseHistory.estimate(load: 2450, reps: 5, rating: nil)?.tenthsPounds)
        #expect(change.isUp)
        #expect(summary.lifts.map(\.key) == ["squat", "bench"])
        // Bench held at 200 the whole time.
        #expect(summary.lifts.last?.change?.isFlat == true)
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
        #expect(usual.goal == nil)
        #expect(usual.usual == 3)
        let days = usual.days(in: usual.currentWeek)
        #expect(days.count == 7)
        #expect(usual.byDay[days[0]]?.first?.exercises.count == 2)
        sessions.append(Self.session(Self.date(11, 23), workout: "second", [(8, 100)]))
        let planned = DataSummary(sessions: sessions, today: Self.today, calendar: Self.calendar, plannedPerWeek: 4)
        #expect(planned.workouts?.goal == 4)
        #expect(planned.workouts?.usual == nil)
        #expect(planned.workouts?.byDay[days[0]]?.count == 2)
    }

    @Test("Usually counts rest weeks and weights recent weeks more across one year")
    func usualWorkoutFade() {
        func result(heavyFirst: Bool) -> Int? {
            var sessions: [StudySession] = []
            for age in 1...52 {
                let count = (age <= 26) == heavyFirst ? 5 : 1
                for index in 0..<count {
                    sessions.append(Self.session(Self.daysAgo(7 * age), workout: "\(age)-\(index)", [(5, 100)]))
                }
            }
            return DataSummary(sessions: sessions, today: Self.today, calendar: Self.calendar).workouts?.usual
        }
        #expect(result(heavyFirst: true) == 4)
        #expect(result(heavyFirst: false) == 2)
        let recent = Self.session(Self.daysAgo(21), [(5, 100)])
        let expired = Self.session(Self.daysAgo(371), [(5, 100)])
        #expect(DataSummary(sessions: [recent], today: Self.today, calendar: Self.calendar).workouts?.usual == 0)
        #expect(DataSummary(sessions: [expired], today: Self.today, calendar: Self.calendar).workouts?.usual == nil)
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

    // MARK: Exercises and records

    @Test("The Exercises list ranks every loaded lift by recent workouts, then all workouts, and marks new records")
    func exercisesList() throws {
        var sessions: [StudySession] = []
        for week in 0..<6 { sessions.append(Self.session(Self.daysAgo(week * 7 + 1), [(5, 300 - week * 5)])) }
        for week in 0..<3 { sessions.append(Self.lift("bench", Self.daysAgo(week * 7 + 2), muscle: .chest, [(5, 200)])) }
        // Ten old rows, none in the last 12 weeks: more workouts than bench, but none lately.
        for week in 0..<10 { sessions.append(Self.lift("row", Self.daysAgo(200 + week * 7), muscle: .back, [(8, 100)])) }
        let summary = DataSummary(sessions: sessions, today: Self.today, calendar: Self.calendar)
        #expect(summary.exercises.map(\.key) == ["squat", "bench", "row"])
        // The Strength card only shows lifts trained lately.
        #expect(summary.lifts.map(\.key) == ["squat", "bench"])
        let row = try #require(summary.exercises.last)
        #expect(row.trend.isEmpty && row.change == nil && row.now > 0)
        #expect(row.lastTrained == Self.daysAgo(200))
        // Squat got heavier every week, so its latest week is a record. Bench never changed.
        #expect(summary.recordKeys == ["squat"])
    }

    @Test("A lift's page pins only the standing record for each rep count from the last 30 days, in rep order")
    func newRecords() {
        let key = "row"
        let sessions = [
            Self.lift(key, Self.daysAgo(60), muscle: .back, [(7, 55), (9, 40), (12, 35)]),
            Self.lift(key, Self.daysAgo(35), muscle: .back, [(12, 45)]),
            Self.lift(key, Self.daysAgo(14), muscle: .back, [(7, 60), (9, 50)]),
            Self.lift(key, Self.daysAgo(7), muscle: .back, [(7, 65)]),
            Self.lift(key, Self.daysAgo(1), muscle: .back, [(7, 65), (9, 45)]),
        ]
        let today = Self.today
        let records = LiftSummary(key: key, sessions: sessions, today: today, calendar: Self.calendar).newRecords
        #expect(records.map(\.reps) == [7, 9])
        #expect(records.map(\.load) == [650, 500])
        #expect(records.map(\.date) == [Self.daysAgo(7), Self.daysAgo(14)])
        let curls = [
            Self.lift("curl", Self.daysAgo(45), muscle: .biceps, [(7, 20)]),
            Self.lift("curl", Self.daysAgo(3), muscle: .biceps, [(7, 25)]),
        ]
        let home = DataSummary(sessions: curls + sessions, today: today, calendar: Self.calendar)
        #expect(home.records.filter { $0.key == key } == records)
        #expect(home.records.map(\.reps) == [7, 7, 9])
        #expect(home.records.filter { $0.reps == 7 }.map(\.key) == ["curl", key])
        #expect(LiftSummary(key: key, sessions: Array(sessions.prefix(2)), today: today,
                            calendar: Self.calendar).newRecords.isEmpty)
    }

    @Test("Imported sets under half the day's top weight count as warm-ups")
    func importedWarmups() throws {
        let rows = [(5, 450), (5, 950), (3, 2050), (3, 2050), (3, 1100)].enumerated().map { order, set in
            let row = ImportedSet()
            row.sourceExercise = "Bench Press"
            row.exerciseName = "Bench Press"
            row.exerciseKey = "imported:bench"
            row.trainingDay = "2026-11-10"
            row.reps = set.0
            row.weightTenthsPounds = set.1
            row.sourceOrder = order
            return row
        }
        let history = ChartSearchFixture.history(imported: rows)
        let bench = try #require(history.sessions.first { $0.key == "imported:bench" })
        // 45 and 95 are under half of 205. 110 is over half, so it's a working set.
        #expect(bench.warmups.compactMap(\.load) == [450, 950])
        #expect(bench.sets.compactMap(\.load) == [2050, 2050, 1100])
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
