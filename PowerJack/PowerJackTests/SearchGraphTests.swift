import Foundation
import Testing
@testable import PowerJack

@MainActor
struct SearchGraphTests {
    typealias F = ChartSearchFixture
    let history = F.history()

    private func search(_ text: String) -> SearchGraph? {
        SearchGraph(ChartQuery(text, history: history), history: history)
    }

    @Test func scopeAndCalendarBucket() throws {
        let result = try #require(search("bench reps by week in October"))
        #expect(result.config.settings.metric == .reps)
        #expect(result.config.settings.dateInterval == .week)
        #expect(result.config.settings.filter.exercises == [F.bench.key])
        #expect(result.graph.points.filter { $0.observations > 0 }.map(\.value) == [15, 15])
        #expect(result.graph.matchingSets == 6)
        #expect(result.graph.matchingWorkouts == 2)
        let range = try #require(result.config.interval(today: F.today, calendar: F.calendar))
        #expect(range.start == F.calendar.startOfDay(for: F.date(10, 1)))
        #expect(range.end == F.calendar.startOfDay(for: F.date(11, 1)))
    }

    @Test func trainingOverviewUsesTheRequestedDates() throws {
        for phrase in ["Where did my October training go?", "Training overview in October"] {
            let query = ChartQuery(phrase, history: history)
            let result = ChartSearch.results(for: query, history: history, saved: SavedStudyViews(data: Data()))
            let overview = try #require(result.generated, "\(phrase)")
            #expect(overview.graph.measuredValue == 19 && overview.graph.matchingWorkouts == 3)
            #expect(result.cards.contains { $0.result.figure != nil })
        }
    }

    @Test func metricAndGroupingCompose() throws {
        let settings: [(String, GraphMetric, GraphAxis)] = [
            ("sets by exercise", .sets, .lift), ("sets by weight", .sets, .weight),
            ("reps by load", .reps, .weight), ("heaviest set by reps", .heaviest, .reps),
            ("weight moved by muscle", .weightMoved, .muscle), ("workouts per week", .workouts, .date)
        ]
        for (query, metric, axis) in settings {
            let requested = try #require(search(query)?.config.settings, "\(query)")
            #expect(requested.metric == metric && requested.axis == axis, "\(query): \(requested)")
        }
        let monthly = try #require(search("bench vs squat by month"))
        #expect(monthly.graph.groups.count == 2)
        #expect(monthly.config.settings.grouping == .lift && monthly.config.settings.dateInterval == .month)
        let weekdays = try #require(search("sets by weekday for bench vs squat"))
        #expect(weekdays.graph.groups.count == 2 && weekdays.graph.settings.axis == .weekday)
    }

    @Test func readsMeasurementsIndependentlyOfDimensionOrder() throws {
        let cases: [(String, GraphMetric)] = [
            ("For each exercise show total reps", .reps),
            ("Which exercise had the most working sets?", .sets),
            ("Rank exercises by weight moved", .weightMoved),
            ("Max reps by exercise", .maximumReps),
            ("Mean reps per set by exercise", .averageReps),
            ("Estimated one rep max by exercise", .estimatedMax), ("1 rep max by exercise", .estimatedMax)
        ]
        for (query, metric) in cases {
            let graph = try #require(search(query)?.graph, "\(query)")
            #expect(graph.settings.axis == .lift && graph.settings.metric == metric, "\(query)")
        }
        for query in ["push ups progress", "push ups strength", "push ups stronger by month"] {
            let graph = try #require(search(query)?.graph, "\(query)")
            #expect(graph.settings.metric == .maximumReps && graph.points.first?.value == 20, "\(query)")
        }
        #expect(search("bench and push ups strength") == nil)
        // Asking specifically for 1RM keeps the estimate, even for a lift with no qualifying measurements.
        let estimate = try #require(search("push ups 1rm by month")?.graph)
        #expect(estimate.settings.metric == .estimatedMax && estimate.isEmpty)
        let pushUpVolume = try #require(search("weekly push up reps")?.graph)
        #expect(pushUpVolume.settings.metric == .reps && pushUpVolume.measuredValue == 40)
        let total = ChartSearch.results(for: ChartQuery("push ups total reps", history: history),
                                        history: history, saved: SavedStudyViews(data: Data()))
        #expect(total.generated?.graph.measuredValue == 40 && total.answer?.result.summary.contains("40") == true)
        let maximum = try #require(search("max reps by exercise")?.graph)
        #expect(maximum.points.first?.value == 20)
        let average = try #require(search("average reps per set by exercise")?.graph)
        #expect(average.points.first(where: { $0.name == F.curl.name })?.value == 10.8)
    }

    @Test func explicitStylesAndSeriesSurviveInTheEditableConfig() throws {
        let cases: [(String, GraphStyle, GraphAxis, GraphGrouping)] = [
            ("bar chart of weekly sets", .bar, .date, .none),
            ("pie chart of sets by muscle", .pie, .muscle, .none),
            ("weekly sets by exercise", .bar, .date, .lift),
            ("weekly reps for bench vs squat", .line, .date, .lift),
            ("bar chart of weekly reps for bench vs squat", .bar, .date, .lift),
            ("strength over time", .line, .date, .lift),
            ("sets by weekday colored by muscle", .bar, .weekday, .muscle)
        ]
        for (query, style, axis, grouping) in cases {
            let config = try #require(search(query)?.config, "\(query)")
            #expect(config.settings.style == style && config.settings.axis == axis
                    && config.settings.grouping == grouping, "\(query): \(config.settings)")
            #expect(config.settings == config.settings.resolved)
        }
    }

    @Test func unrepresentableQueriesDoNotGetApproximateCharts() {
        for query in ["sets by weekday per month", "sets by exercise by muscle", "weekly sets by day",
                      "sets by exercise and muscle", "sets by weekday by reps", "bench excluding incline",
                      "reps and weight moved by week", "sets and workouts by week", "median reps by exercise", "minimum reps by week",
                      "workouts vs weight moved", "bench sets vs sets", "total workout minutes in October",
                      "pie chart of heaviest set by exercise", "line chart of reps by muscle",
                      "bar chart of bench weight vs reps", "reps in October vs November"] {
            #expect(search(query) == nil, "\(query)")
        }
    }

    @Test func preservesSameSetPairsAndCountsOverlaps() throws {
        let graph = try #require(search("bench load vs reps")?.graph)
        #expect(graph.settings.style == .scatter && graph.settings.axis == .eachSetReps)
        #expect(graph.points.map(\.number) == [5, 5, 5])
        #expect(graph.points.map(\.value) == [1850, 1900, 1950])
        #expect(graph.points.map(\.observations) == [3, 3, 2])
        #expect(Set(graph.points.map(\.id)).count == graph.points.count)
    }

    @Test func workoutPairsUseEachMeasuresEligibleSets() throws {
        let graph = try #require(search("total sets vs weight moved")?.graph)
        // October 8 has 3 loaded curl sets and 2 bodyweight sets.
        let point = try #require(graph.points.first { $0.workoutDate.map { F.calendar.isDate($0, inSameDayAs: F.date(10, 8)) } == true })
        #expect(point.value == 5)
        let movedInTenths = try #require(point.number)
        #expect(movedInTenths == 9_000.0)
        #expect(point.observations == 5)
        let workouts = try #require(search("workouts by month")?.graph)
        #expect(workouts.points.map(\.value) == [3, 2])
    }

    @Test func missingValuesAndUnsupportedQueries() throws {
        let result = try #require(search("push ups weight moved by month"))
        #expect(result.graph.isEmpty)
        for query in ["sleep vs bench", "bench over 225 lb by week", "bench sets including warmups",
                      "workout duration over time", "sets per workout", "reps by year",
                      "bench October vs November", "how many bench sets including warmups",
                      "sets between November and October", "saxophone wallpaper"] {
            #expect(search(query) == nil, "\(query)")
        }
    }

    @Test func searchResultCarriesTheEditableWorkoutRelationship() throws {
        let query = ChartQuery("weight moved vs workout sets", history: history)
        let results = ChartSearch.results(for: query, history: history, saved: SavedStudyViews(data: Data()))
        let result = try #require(results.generated)
        #expect(result.config.settings.axis == .workoutSets && result.config.settings.metric == .weightMoved)
        #expect(result.graph.highlight?.contains("correlation") == true)
        #expect(results.answer == nil && !results.isEmpty)
        let restored = CustomGraph(sets: GraphSet.sets(in: history), settings: result.config.settings,
                                   interval: result.config.interval(today: history.today, calendar: history.calendar),
                                   unit: history.unit, calendar: history.calendar, today: history.today)
        #expect(restored == result.graph)
    }

    @Test func aCachedScalarPlanCannotReplaceAGeneratedRanking() throws {
        let query = ChartQuery("Which exercise had the most reps in one set?", history: history)
        let stale = ChartSearchPlan(charts: [.estimatedMaxTrend], total: .maximumLoad)
        let ranked = ChartSearch.results(for: query, plan: stale, history: history, saved: SavedStudyViews(data: Data()))
        let graph = try #require(ranked.generated?.graph)
        #expect(ranked.answer == nil)
        #expect(graph.settings.axis == .lift && graph.settings.metric == .maximumReps)
        #expect(graph.points.first?.name == F.pushUp.name)

        let scalar = ChartSearch.results(for: ChartQuery("How many bench sets?", history: history),
                                         plan: stale, history: history, saved: SavedStudyViews(data: Data()))
        #expect(scalar.generated?.config.settings.metric == .sets && scalar.answer != nil)
    }

    @Test func builtInChartsAndCustomGraphsShareSearchResults() throws {
        let saved = SavedStudyViews(data: Data())
        for (text, first) in [("bench weight vs reps", TrainingStudy.strength), ("bench 1 rep max by month", .strength)] {
            let results = ChartSearch.results(for: ChartQuery(text, history: history), plan: ChartSearchPlan(charts: [.totalWeightLifted], total: nil), history: history,
                                              saved: saved, index: ChartIndex(encoder: nil))
            #expect(results.generated != nil)
            let layout = GalleryLayout(results: results, searching: true, showsAll: false, limit: 6)
            #expect(layout.shown.first?.id.study == first)
            #expect(layout.shown.contains { $0.id.study == .strength && $0.options.exerciseKeys == [F.bench.key] })
            #expect(Set(results.cards.map(\.id)).count == results.cards.count)
            #expect(!results.scope.contains { $0.label == "1 reps" })
        }
        let count = ChartSearch.results(for: ChartQuery("how many bench sets in October", history: history), history: history, saved: saved)
        let graph = try #require(count.generated?.graph)
        #expect(graph.settings.axis == .date && graph.settings.metric == .sets)
        #expect(graph.points.reduce(0) { $0 + $1.value } == 6 && count.answer?.result.summary.contains("6") == true)
        #expect(count.cards.contains { $0.result.figure != nil })
        let filtered = ChartQuery("bench 1 rep max for 1 rep", history: history)
        #expect(filtered.parameters[.reps] == 1 && SearchGraph(filtered, history: history)?.config.settings.setFilter?.reps == 1)
        let ranking = ChartSearch.results(for: ChartQuery("Which exercise had the most reps at 225 lb?", history: history),
                                              history: history, saved: saved)
        #expect(ranking.answer == nil && ranking.generated?.graph.points.first?.name == F.squat.name)
        let arms = try #require(search("how many arms sets")?.graph)
        #expect(arms.groups.isEmpty && arms.measuredValue == 5)
    }

    @Test func lookingUpAStandardChartOffersItsEditableCompanion() throws {
        let saved = SavedStudyViews(data: Data())
        for study in TrainingStudy.allCases {
            let query = ChartQuery(study.genericName, history: history)
            let result = ChartSearch.results(for: query, history: history, saved: saved)
            let generated = try #require(result.generated, "\(study.genericName)")
            #expect(result.cards.contains { $0.id.study == study })
            #expect(!generated.graph.isEmpty, "\(study.genericName)")
            #expect(result.answer == nil, "\(study.genericName)")
        }
        let records = try #require(search("records for bench"))
        #expect(records.config.settings.metric == .heaviest && records.config.settings.axis == .reps)
        #expect(records.config.settings.filter.exercises == [F.bench.key])
        let workouts = try #require(search("workout time"))
        #expect(workouts.config.settings.metric == .workouts && workouts.config.settings.dateInterval == .week)
    }

    @Test func generatedDraftRoundTripsWithoutChangingScratch() throws {
        let config = try #require(search("bench vs squat by month")?.config)
        var saved = Data()
        let scratch = CustomGraphStore.encode(GraphConfig(settings: GraphSettings(metric: .setTime)))
        let id = CustomGraphStore.save(config, named: "Monthly comparison", saved: &saved)
        let kept = try #require(CustomGraphStore.saved(saved).first)
        #expect(kept.id == id && kept.config == config)
        #expect(CustomGraphStore.scratch(scratch).settings.metric == .setTime)
        let legacy = Data(#"{"settings":{"metric":"sets","axis":"date","grouping":"none","style":"bar","filter":"lift:catalog:abc"},"span":"all"}"#.utf8)
        let old = try JSONDecoder().decode(GraphConfig.self, from: legacy)
        #expect(old.settings.dateInterval == nil && old.settings.filter == .lift("catalog:abc"))
    }
}
