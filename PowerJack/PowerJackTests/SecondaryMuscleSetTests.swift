import Foundation
import SwiftData
import Testing

@testable import PowerJack

/// Every Data tab count of sets per muscle credits a lift's secondary muscles too, at
/// `StudySession.assistingSetCredit` (half a set), Custom Graph included. Reps, weight and maxes still count main muscles only.
@MainActor
struct SecondaryMuscleSetTests {
    private let container = PowerJackSeed.makeInMemoryContainer()
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "GMT")!
        calendar.firstWeekday = 2
        return calendar
    }()
    /// Wednesday.
    private static let today = date(6, 3)

    private static func date(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
    }

    private static let press = "catalog:test-incline-press"
    private static let pushdown = "catalog:test-pushdown"

    /// Monday of this week: 4 sets of an incline press (chest, assisted by triceps and shoulders)
    /// and 2 sets of a pushdown (triceps).
    private func history() throws -> StudyHistory {
        let context = container.mainContext
        let press = Exercise(exerciseName: "Incline Press", exerciseEquipment: .dumbbell, primaryMuscleFocus: .chest,
                             secondaryMuscles: [.triceps, .shoulders])
        press.catalogID = "test-incline-press"
        let pushdown = Exercise(exerciseName: "Pushdown", exerciseEquipment: .cable, primaryMuscleFocus: .triceps)
        pushdown.catalogID = "test-pushdown"
        context.insert(press)
        context.insert(pushdown)
        var rows: [ImportedSet] = []
        for (key, count) in [(Self.press, 4), (Self.pushdown, 2)] {
            for _ in 0..<count {
                let row = ImportedSet()
                row.exerciseKey = key
                row.exerciseName = key
                row.trainingDay = "2026-06-01"
                row.reps = 10
                row.weightTenthsPounds = 500
                row.sourceOrder = rows.count
                rows.append(row)
            }
        }
        return StudyHistory(programs: [], archive: [], logs: [], imported: rows, exercises: [press, pushdown],
                            unit: .pounds, today: Self.today, calendar: Self.calendar)
    }

    private var tricepsFocus: StudyOptions {
        var options = StudyOptions(range: .threeMonths)
        options.muscles = [.triceps]
        options.searchFocus = StudySearchFocus(name: "Triceps", muscles: [.triceps], exercises: [], byExercise: true)
        return options
    }

    @Test("A set counts whole for the main muscle and half for each muscle it assists")
    func credit() throws {
        let press = try #require(try history().sessions.first { $0.key == Self.press })
        #expect(press.setCredit(for: .chest) == 1)
        #expect(press.setCredit(for: .triceps) == StudySession.assistingSetCredit)
        #expect(StudySession.assistingSetCredit == 0.5)
        #expect(press.setCredit(for: .biceps) == 0)
        #expect(press.sets(for: [.triceps]) == 2)
        #expect(press.creditedMuscles == [.chest, .shoulders, .triceps])
    }

    @Test("Triceps sets per week by exercise lists a press that assists the triceps, at half")
    func setsByExercise() throws {
        let result = try history().result(for: .weeklySets, options: tricepsFocus)
        #expect(result.title?.full == "Triceps Sets per Week by Exercise")
        let pie = try #require(result.pie("Total sets"))
        #expect(pie.slices.map(\.name) == ["Incline Press", "Pushdown"])
        #expect(pie.slices.map(\.value) == [2, 2])
    }

    @Test("Triceps reps by exercise still counts only lifts with the triceps as main muscle")
    func repsByExercise() throws {
        let pie = try #require(try history().result(for: .muscleVolume, options: tricepsFocus).pie("Reps"))
        #expect(pie.slices.map(\.name) == ["Pushdown"])
        #expect(pie.total == 20)
    }

    @Test("Set Volume's rows, pie and lift lists credit assisted muscles")
    func setVolume() throws {
        let result = try history().result(for: .weeklySets, options: StudyOptions(range: .threeMonths))
        let weeks = result.setVolumeWeeks
        let rows = Dictionary(uniqueKeysWithValues: result.setVolumeRows.map { ($0.muscle, $0.perWeek) })
        #expect(rows[.chest] == 4 / weeks)
        #expect(rows[.triceps] == 4 / weeks)
        #expect(rows[.shoulders] == 2 / weeks)
        let pie = try #require(result.pie("Total sets"))
        #expect(pie.slices.first { $0.name == "Triceps" }?.value == 4)
        #expect(pie.slices.first { $0.name == "Shoulders" }?.value == 2)
        #expect(pie.totalText == "10")
        let triceps = try #require(result.setVolumeLifts["Triceps"])
        #expect(Dictionary(uniqueKeysWithValues: triceps.slices.map { ($0.name, $0.value) })
                == ["Pushdown": 2, "Incline Press": 2])
    }

    @Test("Half sets read as one decimal place")
    func halfSetText() {
        #expect(StudyPie.Measure.count.exact(11.5) == 11.5.studyNumber)
        #expect(StudyPie.Measure.count.exact(12) == "12")
    }

    @Test("Muscle Volume and rep ranges stay main-muscle only")
    func repsChartsUnchanged() throws {
        let log = try history()
        let reps = try #require(log.result(for: .muscleVolume, options: StudyOptions(range: .threeMonths)).pie("Reps"))
        // 40 press reps for Chest, 20 pushdown reps for Arms. Nothing extra for the press's triceps.
        #expect(reps.total == 60)
        #expect(reps.slices.first { $0.name == "Arms" }?.value == 20)
        let ranges = log.repRangeMuscleRows(muscles: [.triceps])
        #expect(ranges.map(\.reps) == [20])
    }

    @Test("The Data home card and its usual week credit assisted muscles")
    func dataHome() throws {
        let log = try history()
        let summary = DataSummary(sessions: log.sessions, today: Self.today, calendar: Self.calendar)
        let sets = Dictionary(uniqueKeysWithValues: summary.muscles.map { ($0.muscle, $0.sets) })
        #expect(sets[.triceps] == 4)
        #expect(sets[.chest] == 4)
        #expect(sets[.shoulders] == 2)
        #expect(DataSummary.setsByMuscle(log.sessions)[.triceps] == 4)
    }

    @Test("A muscle's page counts lifts that assist it, at half")
    func musclePage() throws {
        let log = try history()
        let page = MuscleSummary(muscle: .triceps, sessions: log.sessions, range: .threeMonths,
                                 today: Self.today, calendar: Self.calendar)
        #expect(page.weeks.last?.sets == 4)
        #expect(Dictionary(uniqueKeysWithValues: page.lifts.map { ($0.name, $0.sets) })
                == ["Pushdown": 2, "Incline Press": 2])
    }

    @Test("A search for a muscle's working sets credits lifts that assist it")
    func searchAnswer() throws {
        let log = try history()
        let answer = ChartAnswer.result(.workingSets, for: ChartQuery("how many triceps sets", history: log), history: log)
        #expect(answer.summary.hasPrefix("triceps: 4."), "\(answer.summary)")
        // Reps stay main-muscle only.
        let reps = ChartAnswer.result(.totalReps, for: ChartQuery("how many triceps reps", history: log), history: log)
        #expect(reps.summary.hasPrefix("triceps: 20."), "\(reps.summary)")
    }

    private func graph(_ settings: GraphSettings) throws -> CustomGraph {
        CustomGraph(sets: GraphSet.sets(from: try history().sessions), settings: settings, interval: nil,
                    unit: .pounds, calendar: Self.calendar, today: Self.today)
    }

    @Test("Custom Graph sets by muscle credit assisted muscles at half, counting each logged set once")
    func customGraphSets() throws {
        let byMuscle = try graph(GraphSettings(metric: .sets, axis: .muscle))
        #expect(byMuscle.categoryTotals == ["Chest": 4, "Triceps": 4, "Shoulders": 2])
        #expect(byMuscle.matchingSets == 6)
        #expect(byMuscle.notes.contains { $0.contains("half for each muscle it assists") })
        let triceps = try graph(GraphSettings(metric: .sets, axis: .lift, filter: .muscle(.triceps)))
        #expect(triceps.categoryTotals == ["Pushdown": 2, "Incline Press": 2])
        #expect(triceps.measuredValue == 4)
        #expect(triceps.matchingSets == 6 && triceps.scopedSetCount == 6)
        // Without a muscle in the graph, sets count once each.
        #expect(try graph(GraphSettings(metric: .sets, axis: .lift)).categoryTotals == ["Pushdown": 2, "Incline Press": 4])
    }

    @Test("Custom Graph headlines say sets were counted when assisted muscles earn half")
    func customGraphWording() throws {
        #expect(GraphAxis.muscle.meaning == "By muscle worked")
        let shoulders = try graph(GraphSettings(metric: .sets, axis: .lift, filter: .muscle(.shoulders)))
        #expect(shoulders.highlight == "Incline Press accounts for 100% of the 2 sets counted.", "\(shoulders.highlight ?? "")")
        let all = try graph(GraphSettings(metric: .sets, axis: .lift))
        #expect(all.highlight?.hasSuffix("of the 6 sets logged.") == true, "\(all.highlight ?? "")")
        let reps = try graph(GraphSettings(metric: .reps, axis: .muscle))
        #expect(reps.highlight?.hasSuffix("assigned to a primary muscle.") == true, "\(reps.highlight ?? "")")
    }

    @Test("Custom Graph reps, weight and estimated max by muscle stay main-muscle only")
    func customGraphOtherMeasures() throws {
        #expect(try graph(GraphSettings(metric: .reps, axis: .muscle)).categoryTotals == ["Chest": 40, "Triceps": 20])
        let moved = try graph(GraphSettings(metric: .weightMoved, axis: .muscle)).categoryTotals
        #expect(Set(moved.keys) == ["Chest", "Triceps"] && moved["Triceps"] == 20 * 500)
        let maxes = try graph(GraphSettings(metric: .estimatedMax, axis: .muscle))
        #expect(Set(maxes.categoryTotals.keys) == ["Chest", "Triceps"])
        let reps = try graph(GraphSettings(metric: .reps, axis: .date, filter: .muscle(.triceps)))
        #expect(reps.measuredValue == 20 && reps.matchingSets == 2)
        #expect(reps.notes.contains("Sets are assigned to each exercise’s primary muscle."))
    }
}
