import Foundation
import Testing
@testable import PowerJack

@MainActor
struct SearchGraphStoryTests {
    typealias F = ChartSearchFixture

    private func story(_ text: String, history: StudyHistory) throws -> SearchGraphStory {
        let query = ChartQuery(text, history: history)
        let results = ChartSearch.results(for: query, history: history, saved: SavedStudyViews(data: Data()))
        let graph = try #require(results.generated, "\(text)")
        return SearchGraphStory(query, primary: graph, history: history)
    }

    private func checkCanReopen(_ panel: SearchGraphStory.Panel, history: StudyHistory) {
        let config = panel.config
        let reopened = CustomGraph(sets: GraphSet.sets(in: history), settings: config.settings,
                                   interval: config.interval(today: history.today, calendar: history.calendar),
                                   unit: history.unit, calendar: history.calendar, today: history.today)
        #expect(panel.graph == reopened)
    }

    @Test func octoberOverviewReconcilesAcrossAllThreeLevels() throws {
        let history = F.history()
        let result = try story("Where did my October training go?", history: history)
        #expect(result.primary.graph.settings.axis == .date)
        #expect(result.primary.graph.points.filter { $0.observations > 0 }.map(\.value) == [6, 5, 8])
        #expect(result.primary.graph.measuredValue == 19)
        let composition = try #require(result.secondary)
        #expect(composition.graph.categoryTotals == ["Chest": 10, "Quads": 6, "Biceps": 3])
        #expect(composition.graph.highlight?.contains("19 sets assigned to a primary muscle") == true)
        #expect(result.defaultMuscle == .chest)
        let chest = try #require(result.detail(for: nil))
        #expect(chest.graph.categoryTotals == [F.bench.name: 6, F.incline.name: 2, F.pushUp.name: 2])
        #expect(chest.graph.measuredValue == 10)
        let quads = try #require(result.detail(for: .quads))
        #expect(quads.graph.settings.axis == .weight)
        #expect(quads.graph.points.map(\.number) == [2250, 2350])
        #expect(quads.graph.points.map(\.value) == [3, 3])
        #expect(quads.graph.alongAxisTitle == "Set Weight (lb)")
        #expect(quads.graph.highlight?.contains("225 lb and 235 lb") == true)
        #expect(result.singleExercise(for: .quads) == F.squat.name)
        #expect(result.detail(for: .biceps) == nil && result.singleExercise(for: .biceps) == F.curl.name)
        #expect(result.detail(for: .back) == nil && result.singleExercise(for: .back) == nil)
        for panel in [result.primary, composition, chest, quads] {
            #expect(panel.config.from == result.primary.config.from && panel.config.to == result.primary.config.to)
            checkCanReopen(panel, history: history)
        }
    }

    @Test func exactRepScopeCarriesIntoEveryDrilldown() throws {
        let history = F.history()
        let result = try story("volume for 5 reps in October", history: history)
        let split = try #require(result.secondary)
        #expect(result.primary.graph.measuredValue == 12)
        #expect(split.graph.categoryTotals == ["Chest": 6, "Quads": 6])
        #expect(split.graph.highlight?.contains("Chest and Quads") == true)
        let chest = try #require(result.detail(for: .chest))
        #expect(chest.graph.points.map(\.number) == [1850, 1900])
        #expect(chest.graph.measuredValue == 6)
        for panel in [result.primary, split, chest] {
            #expect(panel.config.settings.setFilter?.reps == 5)
            checkCanReopen(panel, history: history)
        }
    }

    @Test func oneDayAndMissingMuscleAssignmentsChangeTheSameOverview() throws {
        func row(_ day: String, lift: F.Lift, muscle: String) -> ImportedSet {
            let set = ImportedSet()
            set.trainingDay = day
            set.sourceExercise = lift.name
            set.exerciseName = lift.name
            set.exerciseKey = lift.key
            set.muscle = muscle
            set.reps = 5
            set.weightTenthsPounds = 1350
            return set
        }
        func history(_ sets: [ImportedSet]) -> StudyHistory {
            StudyHistory(programs: [], archive: [], logs: [], imported: sets, unit: .pounds,
                         today: F.today, calendar: F.calendar)
        }
        let first = [row("2026-10-01", lift: F.bench, muscle: "chest"), row("2026-10-01", lift: F.squat, muscle: "quads")]
        let text = "October training overview"
        let oneDay = try story(text, history: history(first))
        #expect(oneDay.primary.graph.settings.axis == .muscle && oneDay.secondary == nil)
        let later = row("2026-10-04", lift: F.curl, muscle: "")
        let missing = try story(text, history: history(first + [later]))
        #expect(missing.primary.graph.settings.axis == .date)
        let byExercise = try #require(missing.secondary?.graph)
        #expect(byExercise.settings.axis == .lift && byExercise.measuredValue == 3)
        #expect(byExercise.categoryTotals == [F.bench.name: 1, F.squat.name: 1, F.curl.name: 1])
        #expect(missing.muscles.isEmpty)
    }

    @Test func progressPanelsNeedRepeatExposureAndIndependentVariation() throws {
        let history = F.history()
        let sparse = try story("push ups progress in October", history: history)
        #expect(sparse.primary.graph.measuredValue == 20 && sparse.secondary == nil)
        #expect(sparse.primary.graph.highlight?.contains("only day with a recorded value (20 reps)") == true)
        let constantReps = try story("bench progress", history: history)
        #expect(constantReps.primary.graph.settings.metric == .estimatedMax)
        #expect(constantReps.secondary?.graph.measuredValue == 8)
        #expect(constantReps.detail(for: nil) == nil)

        let added = ImportedSet()
        added.sourceExercise = F.bench.name
        added.exerciseName = F.bench.name
        added.exerciseKey = F.bench.key
        added.trainingDay = "2026-11-15"
        added.reps = 8
        added.weightTenthsPounds = 1650
        let varied = F.history(imported: [added])
        let result = try story("bench progress", history: varied)
        let scatter = try #require(result.detail(for: nil))
        #expect(result.muscles.isEmpty)
        #expect(scatter.graph.settings.axis == .eachSetReps && scatter.graph.settings.style == .scatter)
        #expect(scatter.graph.points.count == 4 && scatter.graph.matchingSets == 9)
        #expect(scatter.graph.points.contains { $0.number == 8 && $0.value == 1650 && $0.observations == 1 })
        checkCanReopen(scatter, history: varied)
    }

    @Test func explicitLayoutSparseDataAndUserEditsKeepTheirMeaning() throws {
        let history = F.history()
        for text in ["What exercise had the most working sets in October?", "October sets by muscle as a pie chart",
                     "bench vs squat by month", "sets over time in October"] {
            let query = ChartQuery(text, history: history)
            let original = try #require(SearchGraph(query, history: history), "\(text)")
            let result = SearchGraphStory(query, primary: original, history: history)
            #expect(result.primary.config == original.config && result.primary.graph == original.graph)
            #expect(result.secondary == nil && result.detail(for: nil) == nil)
        }
        let empty = try story("October training overview", history: F.empty)
        #expect(empty.primary.graph.isEmpty && empty.secondary == nil)
        let query = ChartQuery("October training overview", history: history)
        let edited = try #require(SearchGraph(ChartQuery("October sets by exercise as a pie chart", history: history),
                                              history: history))
        let result = SearchGraphStory(query, primary: edited, history: history, preservePrimary: true)
        #expect(result.primary.config == edited.config && result.primary.graph == edited.graph)
        #expect(result.secondary?.config.settings.axis == .date)
    }

    @Test func axisLabelsUseTheCalendarThatAssignedEachBucket() throws {
        let instant = try #require(F.calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 4)))
        for (zone, year, day) in [("America/Los_Angeles", "2025", "31"), ("Pacific/Auckland", "2026", "1")] {
            var calendar = F.calendar
            calendar.timeZone = try #require(TimeZone(identifier: zone))
            let graph = CustomGraph(sets: [], settings: GraphSettings(dateInterval: .day), interval: nil,
                                    unit: .pounds, calendar: calendar, today: instant)
            let label = graph.dateAxisLabel(instant)
            #expect(label.year == year && label.period.contains(day))
            let config = GraphConfig(span: .dates, from: instant, to: instant)
            let span = config.spanName(today: instant, calendar: calendar)
            #expect(span.contains(year) && span.contains(day))
            #expect(config.interval(today: instant, calendar: calendar)?.start == calendar.startOfDay(for: instant))
        }
    }

    @Test func timelineNamesShortTiesAcrossYearBoundariesAndSummarizesLongTies() throws {
        func highlight(_ dates: [Date]) throws -> String {
            let rows = dates.enumerated().map { index, date in
                GraphSet(date: date, workout: "\(index)", key: F.bench.key, lift: F.bench.name, muscle: .chest,
                         reps: 5, load: 1350, moved: 6750, estimate: nil)
            }
            let graph = CustomGraph(sets: rows, settings: GraphSettings(dateInterval: .day), interval: nil,
                                    unit: .pounds, calendar: F.calendar, today: F.today)
            return try #require(graph.highlight)
        }
        let tied = try highlight([F.date(10, 5, year: 2025), F.date(10, 5), F.date(10, 12)])
        #expect(tied.contains("1 set") && tied.contains("2025") && tied.contains("2026") && tied.contains("12"))
        let many = try highlight((1...5).map { F.date(10, $0) })
        #expect(many == "5 days tied at the high of 1 set.")
    }
}
