import Foundation
import Testing

@testable import PowerJack

/// Direct answers against the hand-written log in `ChartSearchFixture`, where every expected
/// number can be checked by adding up the table there.
@MainActor
struct ChartAnswerTests {
    let history = ChartSearchFixture.history()

    /// The value column of the answer, one entry per subject and period.
    private func values(_ question: String) throws -> [String] {
        let query = ChartQuery(question, history: history)
        let metric = try #require(AnswerMetric(asking: query), "\(question) asks for a number")
        let result = ChartAnswer.result(metric, for: query, history: history)
        #expect(result.question == question)
        let table: StudyTable
        if case .table(let single) = result.figure {
            table = single
        } else {
            table = try #require(result.detail)
        }
        return table.rows.map { $0[2] }
    }

    @Test("Counts and totals for one lift in one month", arguments: [
        ("How many bench sets did I do in October?", 6.0),
        ("How many workouts did I finish in November?", 2),
        ("How many reps of cable curl in November?", 24),
        ("How many push ups did I do?", 40),
        ("What's the heaviest bench for 5 reps?", 195),
        ("Total weight lifted on squat in October", 6900),
        ("Average workout minutes in October", 50),
        ("Most reps in one set of push ups", 20),
    ])
    func single(question: String, expected: Double) throws {
        #expect(try values(question) == [expected.studyNumber], "\(question)")
    }

    @Test func scalarRepMeasuresRespectTheirDenominators() throws {
        let stale = ChartSearchPlan(charts: [], total: .maximumLoad)
        for (query, metric, expected) in [
            ("average cable curl reps", AnswerMetric.averageReps, 10.8),
            ("mean reps per set for cable curl", .averageReps, 10.8),
            ("cable curl reps per set", .averageReps, 10.8),
            ("max cable curl reps", .maximumReps, 12.0),
            ("total cable curl reps", .totalReps, 54.0)
        ] {
            let query = ChartQuery(query, history: history)
            #expect(AnswerMetric.named(by: query) == metric)
            let search = ChartSearch.results(for: query, plan: stale, history: history, saved: SavedStudyViews(data: Data()))
            let answer = try #require(search.answer)
            let graph = try #require(search.generated?.graph)
            #expect(graph.measuredValue == expected && graph.matchingSets == 5)
            guard case .table(let table) = answer.result.figure else { Issue.record("Expected scalar"); return }
            #expect(table.rows.first?[2] == expected.studyNumber)
            #expect(table.rows.first?[3] == "5")
        }
        for query in ["average reps per set by month", "average reps per set per week", "weekly max reps per set"] {
            #expect(!AnswerMetric.isAsked(by: ChartQuery(query, history: history)))
        }
    }

    @Test func scalarAndTrendUseTheSameLiftedLoads() throws {
        var bench = try #require(history.sessions.first { $0.key == ChartSearchFixture.bench.key })
        bench.sets = [StudySet(reps: 5, load: 1850, status: .complete), StudySet(reps: 0, load: 2250, status: .complete)]
        var timed = bench
        timed.timed = true
        timed.sets = [StudySet(reps: 60, load: 3000, status: .complete)]
        var parts = HistoryParts()
        parts.imported = [bench, timed]
        let log = StudyHistory(parts: parts, unit: .pounds, today: history.today, calendar: history.calendar)
        let result = ChartSearch.results(for: ChartQuery("heaviest set", history: log), history: log, saved: SavedStudyViews(data: Data()))
        let graph = try #require(result.generated?.graph)
        #expect(graph.measuredValue == 1850 && graph.matchingSets == 1)
        guard case .table(let table) = result.answer?.result.figure else { Issue.record("Expected the heaviest set"); return }
        #expect(table.rows.first?[2] == "185" && table.rows.first?[3] == "1")
    }

    @Test func timedHoldsWarmupsAndDumbbellPairs() throws {
        var lift = try #require(history.sessions.first)
        lift.key = "catalog:dumbbell-bench-press"
        lift.name = "Dumbbell Bench Press"
        lift.twoDumbbells = true
        lift.sets = [StudySet(reps: 6, load: 200, status: .complete), StudySet(reps: 10, load: 200, status: .complete)]
        lift.warmups = [StudySet(reps: 14, load: 100, status: .complete), StudySet(reps: 30, load: 100, status: .planned)]
        var hold = lift
        hold.key = "catalog:plank"
        hold.name = "Plank"
        hold.timed = true
        hold.sets = [StudySet(reps: 80, load: nil, status: .complete)]
        hold.warmups = []
        var parts = HistoryParts()
        parts.imported = [lift, hold]
        let log = StudyHistory(parts: parts, unit: .pounds, today: history.today, calendar: history.calendar)
        for (query, number, count) in [
            ("total reps", 16.0, 2), ("maximum reps", 10.0, 2), ("average reps per set", 8.0, 2),
            ("maximum reps including warmups", 14.0, 3), ("average reps excluding warmups", 8.0, 2),
            ("max reps including warm-ups", 14.0, 3), ("mean reps only warm ups", 14.0, 1),
            ("average warmup reps", 14.0, 1), ("total weight moved", 640.0, 2),
            ("total weight moved with warmups", 920.0, 3)
        ] {
            let result = ChartSearch.results(for: ChartQuery(query, history: log), history: log, saved: SavedStudyViews(data: Data()))
            let answer = try #require(result.answer, "\(query)")
            guard case .table(let table) = answer.result.figure else { Issue.record("Expected scalar"); return }
            #expect(table.rows.first?[2] == number.studyNumber, "\(query)")
            #expect(table.rows.first?[3] == String(count), "\(query)")
        }
    }

    @Test("Two months or two lifts get one value each")
    func comparisons() throws {
        #expect(try values("How many sets did I do in October versus November?") == ["19", "8"])
        #expect(try values("How many sets of bench and squat did I do?") == ["8", "9"])
    }

    @Test("A comparison is drawn as bars, one per subject")
    func comparisonFigure() throws {
        let query = ChartQuery("How many sets of bench and squat did I do?", history: history)
        let result = ChartAnswer.result(.workingSets, for: query, history: history)
        guard case .bars(let bars) = result.figure else {
            Issue.record("Expected bars")
            return
        }
        #expect(bars.map(\.value) == [8, 9])
    }

    @Test("An estimated max uses only the named lift")
    func estimate() throws {
        let squat = history.sessions.filter { $0.key == ChartSearchFixture.squat.key }
        let best = try #require(squat.compactMap(\.best?.tenthsPounds).max())
        #expect(try values("What's my best estimated max on squat?") == [history.weight(best).studyNumber])
    }

    @Test("A named lift with no logged sets answers zero rather than another lift's number")
    func unloggedLift() throws {
        #expect(try values("How many front squat sets have I done?") == ["0"])
    }

    @Test("Breakdowns and trends are charts, not one number", arguments: [
        "sets per week for chest", "bench progress", "Why did my volume change?", "How has my squat trended?",
        "arms October", "Show my squat chart",
    ])
    func notANumber(question: String) {
        #expect(AnswerMetric(asking: ChartQuery(question, history: history)) == nil, "\(question)")
    }

    @Test("Questions about things the log doesn't record say so", arguments: [
        "Did sleep help my bench?", "What's my resting heart rate?", "How much protein do I eat?",
        "How has my bodyweight changed?", "How long do I rest between sets?",
    ])
    func unrecorded(question: String) throws {
        let result = try #require(ChartAnswer.unrecorded(ChartQuery(question, history: history)), "\(question)")
        #expect(result.figure == nil)
        #expect(result.summary.hasPrefix("Not enough data."))
    }

    @Test("Bodyweight exercises are not mistaken for a missing bodyweight measurement")
    func bodyweightExercise() {
        #expect(ChartAnswer.unrecorded(ChartQuery("bodyweight exercise reps", history: history)) == nil)
    }
}
