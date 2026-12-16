import Foundation
import Testing

@testable import PowerJack

extension StudyResult {
    /// The muscle donut with this title, if the chart drew it.
    func pie(_ title: String) -> StudyPie? {
        guard case .pies(let pies, _) = figure else { return nil }
        return pies.first { $0.title == title }
    }
}

@MainActor
struct MuscleVolumeTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "GMT")!
        return calendar
    }()

    private func date(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
    }

    /// One working set per entry: lift key, muscle, weight in tenths of a pound (nil for none), reps.
    private func history(_ entries: [(key: String, muscle: String, tenths: Int?, reps: Int)],
                         warmup: Bool = false) -> StudyHistory {
        let program = UUID()
        let batch = UUID()
        let records = entries.enumerated().map { index, entry in
            var row = HistoryRow(programID: program)
            row.day = index + 1
            row.exerciseNumber = 1
            row.workoutEnded = date(3, 1 + index % 28)
            row.workoutStatus = "Complete"
            row.exerciseKey = entry.key
            row.exerciseName = entry.key
            row.primaryMuscle = entry.muscle
            row.equipment = entry.tenths == nil ? "Bodyweight" : "Barbell"
            row.setType = "Working"
            row.setStatus = "Complete"
            row.weightTenthsPounds = entry.tenths
            row.reps = entry.reps
            return HistoryRecord(row, batchID: batch, savedAt: date(6, 1), programStarted: date(3, 1), order: index)
        }
        return StudyHistory(programs: [], archive: records.map(\.archived), logs: [], unit: .pounds,
                            today: date(6, 1), calendar: calendar)
    }

    private var mixed: StudyHistory {
        history([
            ("squat", "Quads", 2250, 5), ("squat", "Quads", 2250, 5), ("rdl", "Hamstrings", 1850, 8),
            ("bench", "Chest", 1850, 5), ("row", "Back", 1350, 10), ("curl", "Biceps", 300, 12),
            ("pushdown", "Triceps", 400, 15), ("plank", "Abs", nil, 30),
        ])
    }

    @Test("A muscle volume search previews the lifts and opens the same breakdown")
    func backVolumeSearch() throws {
        let log = history([("bench", "Chest", 1850, 5), ("row", "Back", 800, 10),
                           ("pull up", "Back", nil, 6), ("row", "Back", 800, 8)])
        let results = ChartSearch.results(for: ChartQuery("back volume", history: log), history: log,
                                          saved: SavedStudyViews(data: Data()))
        #expect(results.cards.prefix(3).map(\.id.study) == [.muscleVolume, .weeklySets, .totalLifted])
        for card in results.cards.prefix(3) {
            #expect(card.options.range(for: card.id.study) == .threeMonths)
        }
        let weight = try #require(results.cards.first { $0.id.study == .totalLifted })
        let muscle = try #require(weight.weightMovedMuscle)
        let opened = try #require(log.weightMovedSlice(for: muscle, options: weight.options))
        #expect(opened.name == "Back")
        #expect(opened.pie.slices.map(\.name) == ["row"])
        #expect(opened.pie.total == 800 * 18)
        let trend = try #require(opened.weightTrend)
        let series = try #require(trend.series.first)
        #expect(trend.series.count == 1)
        #expect(series.slice == opened.pie.slices.first)
        #expect(series.values.count == trend.dates.count)
        #expect(series.values.first == 0)
        #expect(series.values.last == trend.unit.value(fromTenthsPounds: 800 * 18))
        let reps = try #require(results.cards.first?.result.pie("Reps"))
        #expect(reps.slices.map(\.name) == ["row", "pull up"])
        #expect(reps.slices.map(\.value) == [18, 6])
        let sets = try #require(results.cards.first { $0.id.study == .weeklySets }?.result)
        #expect(sets.pie("Total sets")?.slices.map(\.value) == [2, 1])
        #expect(sets.setVolumeWeeks == log.result(for: .weeklySets, options: StudyOptions(range: .threeMonths)).setVolumeWeeks)
    }

    @Test("Two pies of reps and sets, each adding up to 100%")
    func repsPie() throws {
        let result = mixed.result(for: .muscleVolume)
        guard case .pies(let pies, let note) = result.figure else {
            Issue.record("Expected pies")
            return
        }
        #expect(pies.map(\.title) == ["Reps"])
        #expect(note == nil)
        for pie in pies {
            let percents = pie.slices.map { (100 * pie.share($0)).rounded() }
            #expect(abs(percents.reduce(0, +) - 100) <= Double(pie.slices.count) / 2, "\(pie.title)")
            #expect(pie.slices.map(\.value) == pie.slices.map(\.value).sorted(by: >), "\(pie.title) largest first")
        }
        let reps = try #require(result.pie("Reps"))
        #expect(reps.total == 5 + 5 + 8 + 5 + 10 + 12 + 15 + 30)
        // Set Volume splits the sets.
        #expect(try #require(mixed.result(for: .weeklySets, options: StudyOptions(range: .yearToDate)).pie("Total sets")).total == 8)
    }

    @Test("Set Volume averages each muscle's sets per week and splits each muscle into its lifts")
    func setVolume() throws {
        let result = mixed.result(for: .weeklySets, options: StudyOptions(range: .yearToDate))
        #expect(result.usesSetVolume)
        // From the first log on March 1 through June 1: 93 days.
        #expect(result.setVolumeWeeks == 93.0 / 7)
        let quads = try #require(result.setVolumeRows.first)
        #expect(quads.muscle == .quads && quads.group == "Quads")
        #expect(quads.perWeek == 2 / result.setVolumeWeeks)
        #expect(result.setVolumeRows.count == 7)
        // With nothing chosen, the headline is every muscle's sets together.
        #expect(result.headline == "\((8 / result.setVolumeWeeks).studyNumber) sets a week")
        #expect(result.subject?.hasPrefix("Average · ") == true)
        // Each muscle's page lists its lifts. Abs and obliques share Core.
        #expect(result.setVolumeLifts["Quads"]?.slices.map(\.name) == ["squat"])
        #expect(result.setVolumeLifts["Core"]?.slices.map(\.name) == ["plank"])
        #expect(result.setVolumeRows.first { $0.muscle == .abs }?.group == "Core")
        let sets = try #require(result.pie("Total sets"))
        #expect(Set(sets.slices.map(\.name)) == ["Quads", "Hamstrings", "Chest", "Back", "Biceps", "Triceps", "Core"])
    }

    @Test("Set Volume with chosen muscles headlines the muscle with the most sets")
    func setVolumeChosenMuscles() throws {
        let result = mixed.result(for: .weeklySets, options: StudyOptions(range: .yearToDate, muscles: [.quads, .chest]))
        let top = try #require(result.setVolumeRows.first)
        #expect(result.headline == "\(top.muscle.rawValue.capitalized) \(top.perWeek.studyNumber) a week")
        #expect(result.subject?.hasPrefix("Most sets · ") == true)
    }

    @Test("Weight Moved splits its total by main muscle, leaving out lifts without weight")
    func weightMovedByMuscle() throws {
        let history = mixed.configured(for: StudyOptions(), study: .totalLifted)
        let totals = history.liftedTotals()
        let lifted = try #require(history.liftedByMuscle(totals.sessions))
        // The plank has no weight, so Core is missing.
        #expect(Set(lifted.slices.map(\.name)) == ["Quads", "Hamstrings", "Chest", "Back", "Biceps", "Triceps"])
        #expect(lifted.total == Double(totals.total))
        #expect(lifted.total == Double(2250 * 10 + 1850 * 8 + 1850 * 5 + 1350 * 10 + 300 * 12 + 400 * 15))
        // A muscle keeps its Set Volume color, and every muscle has its own.
        let sets = try #require(mixed.result(for: .weeklySets, options: StudyOptions(range: .yearToDate)).pie("Total sets"))
        for slice in lifted.slices {
            #expect(sets.slices.first { $0.name == slice.name }?.color == slice.color)
        }
        #expect(Set(sets.slices.compactMap(\.color)).count == sets.slices.count)
    }

    /// Each band only rises, starts at zero, and ends on its slice, so the stack ends on the pie's total.
    private func expectCumulative(_ trend: WeightMovedTrend, _ pie: StudyPie, total tenths: Int) {
        #expect(trend.series.map(\.slice) == pie.drawn)
        #expect(trend.dates == trend.dates.sorted())
        #expect(trend.dates.first == trend.range.start)
        for series in trend.series {
            #expect(series.values.count == trend.dates.count)
            #expect(series.values.first == 0)
            #expect(zip(series.values, series.values.dropFirst()).allSatisfy { $0 <= $1 }, "\(series.slice.name)")
            #expect(abs((series.values.last ?? 0) - trend.unit.value(fromTenthsPounds: Int(series.slice.value))) < 1e-9)
        }
        let stacked = trend.dates.indices.map { point in trend.series.reduce(0) { $0 + $1.values[point] } }
        #expect(zip(stacked, stacked.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(abs(trend.total - trend.unit.value(fromTenthsPounds: tenths)) < 1e-9)
        #expect(stacked.last == trend.total)
    }

    @Test("Weight over time piles each muscle up to the page's total, small muscles in Other")
    func weightMovedOverTimeByMuscle() throws {
        let log = history([
            ("squat", "Quads", 2250, 5), ("bench", "Chest", 1850, 5), ("row", "Back", 1350, 10),
            ("squat", "Quads", 2250, 5), ("calf raise", "Calves", 100, 2), ("wrist curl", "Forearms", 100, 2),
        ])
        let history = log.configured(for: StudyOptions(range: .yearToDate), study: .totalLifted)
        let totals = history.liftedTotals()
        let pie = try #require(history.liftedByMuscle(totals.sessions))
        let other = try #require(pie.drawn.first { $0.name == StudyPie.other })
        #expect(Set(other.parts.map(\.name)) == ["Calves", "Forearms"])
        let trend = history.liftedByMuscleTrend(pie, totals)
        #expect(trend.dates.count > 2)
        expectCumulative(trend, pie, total: totals.total)
    }

    @Test("A searched muscle's Weight over time piles each lift up to the page's total")
    func weightMovedOverTimeByExercise() throws {
        let log = history([("row", "Back", 800, 10), ("pulldown", "Back", 1200, 8), ("row", "Back", 900, 8),
                           ("shrug", "Back", 2000, 10), ("bench", "Chest", 1850, 5)])
        let options = StudyOptions(range: .yearToDate, muscles: [.back])
        let opened = try #require(log.weightMovedSlice(for: "Back", options: options))
        let trend = try #require(opened.weightTrend)
        #expect(opened.pie.slices.map(\.name) == ["shrug", "row", "pulldown"])
        expectCumulative(trend, opened.pie, total: Int(opened.pie.total))
        #expect(opened.pie.total == Double(800 * 10 + 1200 * 8 + 900 * 8 + 2000 * 10))
    }

    @Test("Opening a By muscle slice shows that muscle's lifts piling up to the slice's total")
    func weightMovedMuscleOpensBreakdown() throws {
        let log = history([("row", "Back", 800, 10), ("pulldown", "Back", 1200, 8), ("bench", "Chest", 1850, 5),
                           ("calf raise", "Calves", 100, 2), ("wrist curl", "Forearms", 100, 2)])
        let options = StudyOptions(range: .yearToDate)
        let history = log.configured(for: options, study: .totalLifted)
        let pie = try #require(history.liftedByMuscle(history.liftedTotals().sessions))
        let back = try #require(pie.slice(named: "Back"))
        let opened = try #require(log.weightMovedSlice(opening: back, options: options))
        #expect(opened.name == "Back")
        #expect(opened.pie.title == "By exercise")
        #expect(opened.pie.total == back.value)
        expectCumulative(try #require(opened.weightTrend), opened.pie, total: Int(back.value))
        // The same page a search for the muscle opens.
        #expect(opened == log.weightMovedSlice(for: "Back", options: StudyOptions(range: .yearToDate, muscles: [.back])))
        // "Other" keeps opening to the muscles it holds.
        #expect(log.weightMovedSlice(opening: try #require(pie.drawn.first { $0.name == StudyPie.other }), options: options) == nil)
    }

    @Test("By default the pies split by muscle group, with the top group's share on the tile")
    func defaultGroups() throws {
        let result = mixed.result(for: .muscleVolume)
        let reps = try #require(result.pie("Reps"))
        #expect(Set(reps.slices.map(\.name)) == ["Legs", "Chest", "Back", "Arms", "Core"])
        // Core has 30 of the 90 reps.
        #expect(reps.slices.first?.name == "Core")
        #expect(result.headline == "Core 33%")
        #expect(result.subject == "Most reps · YTD")
        #expect(result.scope.hasPrefix("All muscles"))
    }

    @Test("Total sets and Weight Moved open every muscle straight to its lifts, even a lone lift")
    func mainMusclesOpenToLifts() throws {
        let entries: [(key: String, muscle: String, tenths: Int?, reps: Int)] = [
            ("crunch", "Abs", 200, 15), ("twist", "Obliques", 200, 12), ("bench", "Chest", 1850, 5),
        ]
        let history = history(entries)
        let sets = try #require(history.result(for: .weeklySets, options: StudyOptions(range: .yearToDate)).pie("Total sets"))
        let weight = history.configured(for: StudyOptions(), study: .totalLifted)
        let lifted = try #require(weight.liftedByMuscle(weight.liftedTotals().sessions))
        for pie in [sets, lifted] {
            let core = try #require(pie.slice(named: "Core"))
            let chest = try #require(pie.slice(named: "Chest"))
            #expect(Set(core.parts.map(\.name)) == ["crunch", "twist"])
            #expect(chest.parts.map(\.name) == ["bench"])
        }
    }

    @Test("Choosing the arm muscles splits the pies by each muscle")
    func armsFilter() throws {
        let options = StudyOptions(muscles: [.biceps, .triceps, .forearms])
        let reps = try #require(mixed.result(for: .muscleVolume, options: options).pie("Reps"))
        #expect(reps.slices.map(\.name) == ["Triceps", "Biceps"])
        #expect(reps.total == 27)
    }

    @Test("Without any weight logged Weight Moved has no muscle donut")
    func noWeight() {
        let history = history([("plank", "Abs", nil, 30), ("pushup", "Chest", nil, 20)])
            .configured(for: StudyOptions(), study: .totalLifted)
        #expect(history.liftedByMuscle(history.liftedTotals().sessions) == nil)
    }

    @Test("A group opens into its muscles, a muscle into its lifts, and a split into one slice is skipped")
    func drillIn() throws {
        let entries: [(key: String, muscle: String, tenths: Int?, reps: Int)] = [
            ("curl", "Biceps", 300, 12), ("hammer", "Biceps", 300, 8), ("pushdown", "Triceps", 400, 15),
            ("bench", "Chest", 1850, 5),
        ]
        let reps = try #require(history(entries).result(for: .muscleVolume).pie("Reps"))
        let arms = try #require(reps.slice(named: "Arms"))
        let muscles = reps.drilled(into: arms)
        #expect(muscles.title == "Reps" && muscles.total == 35 && muscles.totalText == "35")
        #expect(muscles.slices.map(\.name) == ["Biceps", "Triceps"])
        #expect(muscles.slices[0].parts.map(\.name) == ["curl", "hammer"])
        #expect(muscles.slices[0].parts.map(\.color) == [0, 1])
        // Triceps has one lift and Chest one muscle with one lift, so neither opens further.
        #expect(muscles.slices[1].parts.isEmpty)
        #expect(try #require(reps.slice(named: "Chest")).parts.isEmpty)
    }

    @Test("Picking a slice in Other lights Other, and picking Other lights its rows")
    func pickInsideOther() throws {
        let pie = StudyPie(title: "Reps", slices: [
            .init(name: "Legs", value: 96, text: "96", color: 5), .init(name: "Arms", value: 2, text: "2", color: 3),
            .init(name: "Core", value: 2, text: "2", color: 4),
        ])
        let other = try #require(pie.slice(named: StudyPie.other))
        #expect(other.text == "4" && other.parts.map(\.name) == ["Arms", "Core"])
        #expect(pie.isPicked(other, by: "Core"))
        #expect(pie.isPicked(pie.slices[1], by: StudyPie.other))
        #expect(!pie.isPicked(pie.slices[0], by: StudyPie.other))
        #expect(pie.slice(atTurn: 0.5)?.name == "Legs" && pie.slice(atTurn: 0.99)?.name == StudyPie.other)
    }

    @Test("Small slices join Other in the pie but stay in the table")
    func otherSlice() {
        let pie = StudyPie(title: "Reps", slices: [
            .init(name: "Legs", value: 96, text: "96", color: 5), .init(name: "Arms", value: 2, text: "2", color: 3),
            .init(name: "Core", value: 2, text: "2", color: 4),
        ])
        #expect(pie.drawn.map(\.name) == ["Legs", "Other"])
        #expect(pie.drawn.last?.value == 4 && pie.drawn.last?.color == nil)
        #expect(pie.slices.count == 3)
    }

    @Test("Views saved for the old Reps Over Time chart still open as pies")
    func oldSavedViews() throws {
        let older = #"{"2":{"period":{"original":{}},"muscles":["biceps","triceps","forearms"],"exerciseKeys":[],"#
            + #""transpose":true,"presentation":"bar","parameters":[]}}"#
        let options = SavedStudyViews(data: Data(older.utf8))[.muscleVolume]
        #expect(options.presentation == .bar && options.transpose)
        let source = mixed.result(for: .muscleVolume, options: options)
        let shown = source.presented(as: options.presentation, transpose: options.transpose)
        #expect(shown.presentation == .original)
        #expect(shown.pie("Reps")?.slices.map(\.name) == ["Triceps", "Biceps"])
        #expect(source.availablePresentations == [.original, .table])
        // The table view lists each muscle's reps and sets.
        let table = source.presented(as: .table, transpose: false)
        guard case .table(let values) = table.figure else {
            Issue.record("Expected a table")
            return
        }
        #expect(values.columns == ["Muscle", "Reps"])
        #expect(values.rows.map(\.first) == ["Triceps", "Biceps"])
    }

    @Test("A starred Reps Over Time chart still opens")
    func oldFavorite() throws {
        let saved = #"{"version":1,"charts":[{"id":"6F1C2E2A-4B8D-4C1E-9F0A-2D6B7E3A9C10","study":2,"name":"Reps","#
            + #""options":{"period":{"original":{}},"muscles":["biceps"],"exerciseKeys":[],"transpose":true,"#
            + #""presentation":"line","parameters":[]}}]}"#
        let favorite = try #require(FavoriteCharts(data: Data(saved.utf8)).charts.first)
        #expect(favorite.study == .muscleVolume)
        let shown = mixed.result(for: favorite.study, options: favorite.options)
            .presented(as: favorite.options.presentation, transpose: favorite.options.transpose)
        #expect(shown.pie("Reps")?.slices.map(\.name) == ["Biceps"])
    }
}
