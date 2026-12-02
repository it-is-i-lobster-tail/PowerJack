import Foundation
import SwiftData
import Testing

@testable import PowerJack

/// Weight Moved over a made-up history shaped like a real export: a first workout logged before
/// workouts were timed, skipped sets that still hold a weight, a workout ended just before midnight
/// on the last day of a month, a workout in progress with values filled in but not logged, and
/// dumbbell lifts, which log one dumbbell and count twice.
@MainActor
struct WeightMovedHistoryTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    /// 11 PM on Dec 1, the lifter's time.
    private static let today = utc("2026-12-02T07:00:00Z")

    private static func utc(_ text: String) -> Date {
        try! Date(text, strategy: .iso8601)
    }

    /// One set: pounds × reps, its status and when it was logged.
    private struct Logged {
        var pounds: Int
        var reps: Int
        var status = Status.complete
        var at: String?
    }

    /// One workout of one lift. Nil times are a workout from before workouts were timed.
    private struct Day {
        var lift: String
        var status: Status
        var started: String?
        var ended: String?
        var sets: [Logged]
    }

    private static let days = [
        // Untimed: only its sets carry times. One-arm, so both sides: 2 × (35 × 13 + 35 × 10) = 1,610.
        Day(lift: "one-arm-dumbbell-row", status: .complete, started: nil, ended: nil, sets: [
            Logged(pounds: 35, reps: 13, at: "2026-10-26T17:16:59Z"), Logged(pounds: 35, reps: 10, at: "2026-10-26T17:20:49Z"),
        ]),
        // 100 × 12 + 100 × 10 = 2,200. The skipped set's weight doesn't count.
        Day(lift: "leg-extension", status: .complete, started: "2026-10-31T02:57:41Z", ended: "2026-10-31T03:53:07Z", sets: [
            Logged(pounds: 100, reps: 12, at: "2026-10-31T03:00:28Z"), Logged(pounds: 100, reps: 10, at: "2026-10-31T03:10:00Z"),
            Logged(pounds: 100, reps: 8, status: .skipped),
        ]),
        // Ended at 9:28 PM on Nov 30 local, already Dec 1 in UTC: it counts in November. Two dumbbells: 2 × 50 × 10 × 2 = 2,000.
        Day(lift: "dumbbell-romanian-deadlift", status: .complete, started: "2026-11-21T03:04:52Z", ended: "2026-12-01T05:28:45Z", sets: [
            Logged(pounds: 50, reps: 10, at: "2026-12-01T05:20:00Z"), Logged(pounds: 50, reps: 10, at: "2026-12-01T05:28:12Z"),
        ]),
        // 110 × 10 = 1,100.
        Day(lift: "leg-extension", status: .complete, started: "2026-12-01T08:34:24Z", ended: "2026-12-02T01:17:21Z", sets: [
            Logged(pounds: 110, reps: 10, at: "2026-12-02T00:24:26Z"),
        ]),
        // In progress: the set shows a weight but isn't logged yet.
        Day(lift: "one-arm-dumbbell-row", status: .active, started: "2026-12-02T05:24:18Z", ended: nil, sets: [
            Logged(pounds: 60, reps: 10, status: .active),
        ]),
    ]

    private static let expected = (october: 1_610.0 + 2_200, november: 2_000.0, december: 1_100.0)

    @Test("A live program's total, monthly bars and muscle pie agree, the untimed first workout included")
    func liveProgram() throws {
        let container = PowerJackSeed.makeInMemoryContainer()
        let program = try Self.program(in: container.mainContext)
        let history = StudyHistory(programs: [program], archive: [], logs: [], unit: .pounds,
                                   today: Self.today, calendar: Self.calendar)
        try Self.expectWeightMoved(history)
    }

    @Test("Saved rows of a deleted program, as the export writes them, give the same totals")
    func archivedRows() throws {
        let history = StudyHistory(programs: [], archive: Self.rows().map(\.archived), logs: [], unit: .pounds,
                                   today: Self.today, calendar: Self.calendar)
        try Self.expectWeightMoved(history)
    }

    @Test("A workout from before workouts were timed is dated by its last logged set")
    func untimedWorkoutDate() throws {
        let container = PowerJackSeed.makeInMemoryContainer()
        let program = try Self.program(in: container.mainContext)
        let untimed = try #require(program.programWeeks.first?.workouts.first)
        #expect(untimed.startedAt == nil && untimed.endedAt == nil)
        #expect(HistoryParts.date(of: untimed) == Self.utc("2026-10-26T17:20:49Z"))
    }

    private static func expectWeightMoved(_ history: StudyHistory) throws {
        let configured = history.configured(for: StudyOptions(), study: .totalLifted)
        let totals = configured.liftedTotals()
        let all = expected.october + expected.november + expected.december
        #expect(Double(totals.total) / 10 == all)

        let result = history.result(for: .totalLifted)
        guard case .bars(let bars) = result.figure else {
            Issue.record("Expected monthly bars")
            return
        }
        #expect(bars.suffix(3).map(\.value) == [expected.october, expected.november, expected.december])
        #expect(bars.reduce(0) { $0 + $1.value } == all)

        let pie = try #require(configured.liftedByMuscle(totals.sessions))
        #expect(pie.total == Double(totals.total))
        #expect(TotalLifted.topLifts(totals.sessions).first?.name == "Leg Extension")
    }

    /// The days as one program's first week.
    private static func program(in context: ModelContext) throws -> Program {
        let template = TemplateProgram(templateName: "Test Program", workoutsPerWeek: days.count,
                                       templateMuscleFocus: [], templateType: .hypertrophy)
        context.insert(template)
        let program = Program(programLengthWeeks: 1, templateProgram: template)
        program.statusValue = .active
        program.programWeeksValue = [ProgramWeek(order: 0)]
        context.insert(program)
        var lifts: [String: Exercise] = [:]
        var workouts: [Workout] = []
        for (order, day) in days.enumerated() {
            if lifts[day.lift] == nil {
                let made = try #require(ExerciseCatalog.entries.first { $0.id == day.lift }).makeExercise()
                context.insert(made)
                lifts[day.lift] = made
            }
            let exercise = try #require(lifts[day.lift])
            let seeds = day.sets.map { set in
                PowerJackSeed.SeedSet(plannedReps: set.reps, plannedWeightTenthsPounds: set.pounds * 10,
                                      actualReps: set.reps, actualWeightTenthsPounds: set.pounds * 10,
                                      status: set.status == .complete ? .active : set.status)
            }
            let workout = PowerJackSeed.makeWorkout(order: order, exercises: [exercise], sets: [seeds])
            let sets = try #require(workout.workoutExercises.first).workingSets
            for (set, logged) in zip(sets, day.sets) where logged.status == .complete {
                set.complete(at: utc(try #require(logged.at)))
            }
            workout.start()
            if day.status == .complete { workout.complete() }
            workout.assignSyncIDs()
            var state = try #require(workout.syncState)
            state.startedAt = day.started.map(utc)
            state.endedAt = day.ended.map(utc)
            workout.apply(state, exercises: [:])
            workouts.append(workout)
        }
        program.programWeeks[0].workoutsValue = workouts
        try context.save()
        return program
    }

    /// The days as the export's rows, saved for a program that was deleted.
    private static func rows() -> [HistoryRecord] {
        let program = UUID()
        let batch = UUID()
        var records: [HistoryRecord] = []
        for (index, day) in days.enumerated() {
            let entry = ExerciseCatalog.entries.first { $0.id == day.lift }!
            for (number, set) in day.sets.enumerated() {
                var row = HistoryRow(programID: program)
                row.week = 1
                row.day = index + 1
                row.workoutStatus = day.status.rawValue.capitalized
                row.workoutStarted = day.started.map(utc)
                row.workoutEnded = day.ended.map(utc)
                row.exerciseNumber = 1
                row.exerciseName = entry.name
                row.exerciseKey = "catalog:\(entry.id)"
                row.equipment = entry.equipment.displayName
                row.primaryMuscle = entry.primaryMuscle.rawValue.capitalized
                row.setType = "Working"
                row.setNumber = number + 1
                row.setStatus = set.status.rawValue.capitalized
                row.reps = set.reps
                row.weightTenthsPounds = set.pounds * 10
                row.setLogged = set.at.map(utc)
                records.append(HistoryRecord(row, batchID: batch, savedAt: today, programStarted: nil,
                                             order: records.count))
            }
        }
        return records
    }
}
