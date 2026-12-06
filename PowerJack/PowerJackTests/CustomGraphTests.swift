import Foundation
import Testing

@testable import PowerJack

/// The Custom Graph groups completed working sets by any axis and measures them by any metric.
@MainActor
struct CustomGraphTests {
    private static let calendar = DataSummaryTests.calendar
    private static let today = DataSummaryTests.today

    private static func day(_ daysAgo: Int) -> Date {
        calendar.date(byAdding: .day, value: -daysAgo, to: today)!
    }

    private static func session(_ daysAgo: Int, _ key: String, muscle: Muscle, loaded: Bool = true,
                                _ sets: [(reps: Int, pounds: Int?)]) -> StudySession {
        StudySession(date: day(daysAgo), workout: "w\(daysAgo)", routine: "", block: nil, blockWeek: nil, seconds: nil,
                     finished: true, slot: 0, superset: false, key: key, name: key.capitalized, planned: nil,
                     primary: muscle, assisting: nil, loaded: loaded, targetRIR: nil,
                     sets: sets.map { StudySet(reps: $0.reps, load: $0.pounds.map { $0 * 10 }, status: .complete) })
    }

    private static let sets = GraphSet.sets(from: [
        session(1, "squat", muscle: .quads, [(5, 225), (5, 225), (3, 245)]),
        session(1, "bench", muscle: .chest, [(8, 185), (8, 185)]),
        session(3, "pullup", muscle: .back, loaded: false, [(10, nil), (9, nil)]),
        session(60, "squat", muscle: .quads, [(5, 205)]),
    ])

    private static func graph(_ settings: GraphSettings, interval: DateInterval? = nil) -> CustomGraph {
        CustomGraph(sets: sets, settings: settings, interval: interval, unit: .pounds, calendar: calendar, today: today)
    }

    private static func value(_ graph: CustomGraph, _ name: String) -> Double? {
        graph.points.first { $0.name == name }?.value
    }

    @Test("Sets by lift counts every completed set, largest first")
    func setsByLift() {
        let graph = Self.graph(GraphSettings(metric: .sets, axis: .lift))
        #expect(graph.names == ["Squat", "Bench", "Pullup"])
        #expect(Self.value(graph, "Squat") == 4)
        #expect(graph.title == "Total Sets by Exercise")
    }

    @Test("Weight metrics leave out sets without a weight")
    func weightMetrics() {
        let moved = Self.graph(GraphSettings(metric: .weightMoved, axis: .muscle))
        #expect(Self.value(moved, "Back") == nil)
        #expect(Self.value(moved, "Chest") == Double(2 * 8 * 1850))
        let heaviest = Self.graph(GraphSettings(metric: .heaviest, axis: .lift))
        #expect(Self.value(heaviest, "Squat") == 2450)
    }

    @Test("Set Duration averages the set clock in minutes, leaving out sets without one and long breaks")
    func setDuration() {
        var timed = Self.session(1, "squat", muscle: .quads, [(5, 225), (5, 225), (5, 225), (5, 225)])
        timed.sets[0].seconds = 120
        timed.sets[1].seconds = 180
        timed.sets[3].seconds = GraphSet.longestSet + 1
        let graph = CustomGraph(sets: GraphSet.sets(from: [timed]), settings: GraphSettings(metric: .setTime, axis: .lift),
                                interval: nil, unit: .pounds, calendar: Self.calendar)
        let raw = Self.value(graph, "Squat") ?? 0
        #expect(raw == 150)
        #expect(graph.shown(raw) == 2.5)
        #expect(GraphMetric.setTime.axisUnit(.pounds) == "min")
        #expect(graph.title == "Set Duration by Exercise")
    }

    @Test("Dates outside the range are left out, and a short range counts by day")
    func range() {
        let week = ChartRange.week.interval(today: Self.today, calendar: Self.calendar)
        let graph = Self.graph(GraphSettings(metric: .sets, axis: .date), interval: week)
        #expect(graph.bucket == .day)
        #expect(graph.points.reduce(0) { $0 + $1.value } == 7)
        #expect(graph.title == "Total Sets by Day")
    }

    @Test("Coloring splits each place into one series per group")
    func coloring() {
        let graph = Self.graph(GraphSettings(metric: .reps, axis: .reps, grouping: .lift))
        #expect(graph.groups == ["Pullup", "Squat", "Bench"])
        #expect(graph.points.first { $0.number == 5 && $0.group == "Squat" }?.value == 15)
    }

    @Test("Only additive partitions offer pies, and relationships use scatter")
    func resolvedStyle() {
        #expect(GraphSettings(metric: .estimatedMax, axis: .lift, style: .pie).resolved.style == .bar)
        #expect(GraphSettings(metric: .workouts, axis: .lift, style: .pie).resolved.style == .bar)
        #expect(GraphSettings(metric: .workouts, axis: .date, style: .pie).resolved.style == .pie)
        #expect(GraphSettings(metric: .heaviest, axis: .workoutReps, style: .line).resolved.style == .scatter)
        #expect(GraphSettings(metric: .sets, axis: .weekday, grouping: .lift, style: .pie).resolved.grouping == .none)
        #expect(GraphSettings(axis: .lift, grouping: .lift).resolved.grouping == .none)
    }

    @Test("A workout's metric along the bottom plots one point per workout, any metric against another")
    func metricAgainstMetric() {
        let graph = Self.graph(GraphSettings(metric: .sets, axis: .workoutReps, style: .scatter))
        #expect(graph.points.count == 3)
        #expect(graph.points.compactMap(\.number).sorted() == [5.0, 19, 29])
        #expect(graph.title == "Total Sets vs Workout Total Reps")
        // The same metric both ways would only draw a diagonal, so dates take the bottom instead.
        #expect(GraphSettings(metric: .reps, axis: .workoutReps).resolved.axis == .date)
        #expect(!GraphSettings.perWorkoutAxes(for: .reps).contains(.workoutReps))
        let moved = Self.graph(GraphSettings(metric: .sets, axis: .workoutMoved))
        // The pull-up workout moved no weight, so it has no place along the bottom.
        #expect(moved.points.map(\.value).sorted() == [1, 5])
    }

    @Test("Saved charts round-trip through storage")
    func savedRoundTrip() {
        var config = GraphConfig()
        config.settings = GraphSettings(metric: .heaviest, axis: .workoutMax, grouping: .lift, style: .line,
                                        filter: .muscle(.quads))
        config.span = .dates
        config.from = Self.day(30)
        let saved = [SavedGraph(name: "Squat days", config: config)]
        #expect(CustomGraphStore.saved(CustomGraphStore.encode(saved)) == saved)
        #expect(CustomGraphStore.scratch(Data()) == GraphConfig())
    }

    @Test("Saving keeps the chart and clears the unsaved graph, even when the same chart is saved twice")
    func saveResetsScratch() {
        var config = GraphConfig()
        config.settings = GraphSettings(metric: .reps, axis: .lift, style: .pie)
        var saved = Data()
        var scratch = CustomGraphStore.encode(config)
        let first = CustomGraphStore.save(config, named: "Reps", saved: &saved, scratch: &scratch)
        #expect(CustomGraphStore.scratch(scratch) == GraphConfig())
        let second = CustomGraphStore.save(config, named: "Reps", saved: &saved, scratch: &scratch)
        let all = CustomGraphStore.saved(saved)
        #expect(all.map(\.id) == [first, second])
        #expect(all.allSatisfy { $0.config == config && $0.name == "Reps" && !$0.isFavorite })
    }

    @Test("A saved chart can be starred and unstarred, and charts saved before favorites read as unstarred")
    func favoriteSavedChart() throws {
        var saved = Data()
        var scratch = Data()
        let id = CustomGraphStore.save(GraphConfig(), named: "Sets", saved: &saved, scratch: &scratch)
        CustomGraphStore.toggleFavorite(id, in: &saved)
        #expect(CustomGraphStore.saved(saved).first?.isFavorite == true)

        // An older save has no favorite field at all.
        var old = try #require(JSONSerialization.jsonObject(with: saved) as? [[String: Any]])
        #expect(old[0].removeValue(forKey: "favorite") != nil)
        let upgraded = CustomGraphStore.saved(try JSONSerialization.data(withJSONObject: old))
        #expect(upgraded.map(\.id) == [id])
        #expect(upgraded.first?.isFavorite == false)

        CustomGraphStore.toggleFavorite(id, in: &saved)
        #expect(CustomGraphStore.saved(saved).first?.isFavorite == false)
    }

    @Test("A lift or muscle filter keeps only its sets")
    func filter() {
        let graph = Self.graph(GraphSettings(metric: .sets, axis: .lift, filter: .muscle(.quads)))
        #expect(graph.names == ["Squat"])
        #expect(GraphFilter(saved: "lift:catalog:a") == .lift("catalog:a"))
        #expect(GraphFilter(saved: "muscle:nope") == .all)
    }

    @Test("The pie splits the total between the places along the bottom")
    func pie() {
        let pie = Self.graph(GraphSettings(metric: .sets, axis: .muscle, style: .pie)).pie()
        #expect(pie.slices.map(\.name) == ["Quads", "Back", "Chest"])
        #expect(pie.total == 8)
    }

    @Test("Logged totals include zero periods; recorded maxima keep gaps and bounded axes")
    func calendarContinuity() throws {
        let interval = try #require(ChartRange.week.interval(today: Self.today, calendar: Self.calendar))
        let settings = GraphSettings(metric: .sets, axis: .date, dateInterval: .day)
        let totals = CustomGraph(sets: Self.sets, settings: settings, interval: interval, unit: .pounds,
                                 calendar: Self.calendar, today: Self.today)
        #expect(totals.points.map(\.value) == [0, 0, 0, 2, 0, 5, 0])
        #expect(totals.matchingSets == 7 && totals.matchingWorkouts == 2)
        #expect(totals.dateDomain == interval.start...interval.end)
        #expect(totals.points.last?.partialPeriod == true)

        let strength = Self.graph(GraphSettings(metric: .heaviest, axis: .date, dateInterval: .week))
        #expect(strength.points.count == 2)
        #expect(strength.points.map(\.segment) == [0, 1])
        #expect(strength.points.allSatisfy { $0.observations > 0 && $0.value > 0 })
        let empty = CustomGraph(sets: [], settings: settings, interval: interval, unit: .pounds,
                                calendar: Self.calendar, today: Self.today)
        #expect(empty.isEmpty && empty.points.isEmpty)
    }

    @Test("Dense calendar generation stops at today and sparse multidecade searches stay bounded")
    func futureAndLongRanges() throws {
        let calendar = Self.calendar
        let future = try #require(calendar.date(byAdding: .year, value: 1, to: Self.today))
        let recent = DateInterval(start: calendar.startOfDay(for: Self.day(3)), end: future)
        let settings = GraphSettings(metric: .workouts, axis: .date, dateInterval: .day)
        let graph = CustomGraph(sets: Self.sets, settings: settings, interval: recent, unit: .pounds,
                                calendar: calendar, today: Self.today)
        #expect(graph.points.map(\.value) == [1, 0, 1, 0])
        #expect(graph.points.last?.date == calendar.startOfDay(for: Self.today))
        let old = try #require(calendar.date(byAdding: .year, value: -100, to: Self.today))
        let sparse = CustomGraph(sets: Self.sets, settings: settings, interval: DateInterval(start: old, end: future),
                                 unit: .pounds, calendar: calendar, today: Self.today)
        #expect(sparse.points.count == 3)
        #expect(sparse.notes.contains(where: { $0.contains("Only periods with logged sets") }))
        let futureRow = Self.session(-10, "squat", muscle: .quads, [(5, 225)])
        let loggedAhead = CustomGraph(sets: Self.sets + GraphSet.sets(from: [futureRow]), settings: settings,
                                      interval: recent, unit: .pounds, calendar: calendar, today: Self.today)
        #expect(loggedAhead.points.count == 5)
        #expect(loggedAhead.points.last?.observations == 1)
        #expect(loggedAhead.notes.contains("Includes future-dated working sets."))
    }

    @Test("An explicit week range labels clipped edge buckets")
    func partialCalendarBuckets() {
        let calendar = Self.calendar
        let start = calendar.startOfDay(for: Self.day(3))
        let end = calendar.startOfDay(for: Self.today)
        let graph = Self.graph(GraphSettings(metric: .sets, axis: .date, dateInterval: .week),
                               interval: DateInterval(start: start, end: end))
        #expect(!graph.points.isEmpty)
        let allPeriodsArePartial = graph.points.allSatisfy(\.partialPeriod)
        #expect(allPeriodsArePartial)
        #expect(graph.points.allSatisfy { graph.place($0).contains("partial") })
    }

    @Test("Max and average reps weight individual eligible sets; logged weights stay exact in kg and lb")
    func repStatisticsAndExactLoads() {
        let maximum = Self.graph(GraphSettings(metric: .maximumReps, axis: .lift))
        let mean = Self.graph(GraphSettings(metric: .averageReps, axis: .lift))
        #expect(Self.value(maximum, "Pullup") == 10.0)
        #expect(Self.value(mean, "Pullup") == 9.5)
        #expect(mean.valueText(9.5) == "9.5 reps")
        #expect(mean.valueText(0.006) == "0.006 reps")
        let rows = [1325, 1360].map { load in
            GraphSet(date: Self.today, workout: "w", key: "bench", lift: "Bench", muscle: .chest,
                     reps: 5, load: load, moved: 5 * load, estimate: nil)
        }
        for unit in [WeightUnit.pounds, .kilograms] {
            let graph = CustomGraph(sets: rows, settings: GraphSettings(metric: .sets, axis: .weight),
                                    interval: nil, unit: unit, calendar: Self.calendar)
            #expect(graph.points.compactMap(\.number) == [1325.0, 1360.0])
            #expect(graph.points.map(\.value) == [1, 1])
        }
    }

    @Test("Category shares combine all lifts and the pie retains every contribution")
    func groupedSharesAndPieTotals() {
        let lifts = (1...15).map { index in
            Self.session(1, "bench \(index)", muscle: .chest, [(6, 100)])
        }
        let sets = GraphSet.sets(from: lifts)
        let grouped = CustomGraph(sets: sets, settings: GraphSettings(metric: .sets, axis: .muscle, grouping: .lift),
                                  interval: nil, unit: .pounds, calendar: Self.calendar)
        #expect(grouped.groups.count == 6 && grouped.categoryCount == 1)
        #expect(grouped.highlight?.contains("100%") == true)
        let ranking = CustomGraph(sets: sets, settings: GraphSettings(metric: .sets, axis: .lift),
                                  interval: nil, unit: .pounds, calendar: Self.calendar)
        #expect(ranking.categoryCount == 15 && ranking.points.count == CustomGraph.categoryLimit)
        let pie = CustomGraph(sets: sets, settings: GraphSettings(metric: .sets, axis: .lift, style: .pie),
                              interval: nil, unit: .pounds, calendar: Self.calendar).pie()
        #expect(pie.total == 15 && pie.slices.count == 15)
    }

    @Test("Additive stacks preserve each muscle when its exercises have no dedicated color")
    func stackedCategoryRemainder() {
        let presses = (1...6).map { Self.session(1, "press \($0)", muscle: .chest, [(5, 100), (5, 100)]) }
        let rows = presses + [Self.session(1, "row", muscle: .back, [(5, 100)]),
                              Self.session(1, "squat", muscle: .quads, [(5, 100)])]
        let sets = GraphSet.sets(from: rows)
        for metric in [GraphMetric.sets, .reps, .weightMoved] {
            let graph = CustomGraph(sets: sets, settings: GraphSettings(metric: metric, axis: .muscle, grouping: .lift),
                                    interval: nil, unit: .pounds, calendar: Self.calendar, today: Self.today)
            #expect(graph.groups.count == CustomGraph.groupLimit)
            #expect(graph.groups.last == "Other exercises")
            #expect(graph.notes.contains("The remaining 3 exercises are grouped as “Other exercises”."))
            let back = graph.points.filter { $0.name == "Back" }
            #expect(back.count == 1 && back.first?.group == "Other exercises")
            for category in graph.names {
                let total = graph.points.filter { $0.name == category }.reduce(0) { $0 + $1.value }
                #expect(graph.categoryTotals[category] == total)
            }
            #expect(graph.points.reduce(0) { $0 + $1.value } == graph.measuredValue)
        }
        let maximum = CustomGraph(sets: sets, settings: GraphSettings(metric: .heaviest, axis: .muscle, grouping: .lift),
                                  interval: nil, unit: .pounds, calendar: Self.calendar, today: Self.today)
        #expect(!maximum.groups.contains("Other exercises"))
    }

    @Test("A renamed exercise keeps one trace and separate exercises sharing a name remain distinct")
    func liftIdentity() {
        var old = Self.session(9, "lift-a", muscle: .chest, [(5, 100)])
        old.name = "Former name"
        var recent = Self.session(1, "lift-a", muscle: .chest, [(5, 105)])
        recent.name = "Press"
        var separate = Self.session(1, "lift-b", muscle: .quads, [(8, 200)])
        separate.name = "Press"
        let sets = GraphSet.sets(from: [recent, old, separate])
        let graph = CustomGraph(sets: sets, settings: GraphSettings(metric: .sets, axis: .lift),
                                interval: nil, unit: .pounds, calendar: Self.calendar)
        #expect(graph.names == ["Press (Chest)", "Press (Quads)"])
        #expect(graph.points.map(\.value) == [2, 1])
    }

    @Test("Lift progress compares the same measured days for both lifts")
    func sharedComparisonWindow() {
        let rows = [
            Self.session(60, "bench", muscle: .chest, [(5, 50)]),
            Self.session(30, "bench", muscle: .chest, [(5, 100)]),
            Self.session(30, "squat", muscle: .quads, [(5, 200)]),
            Self.session(2, "bench", muscle: .chest, [(5, 125)]),
            Self.session(2, "squat", muscle: .quads, [(5, 220)]),
            Self.session(1, "squat", muscle: .quads, [(5, 250)]),
        ]
        let graph = CustomGraph(sets: GraphSet.sets(from: rows),
                                settings: GraphSettings(metric: .heaviest, axis: .date, grouping: .lift, dateInterval: .day),
                                interval: nil, unit: .pounds, calendar: Self.calendar, today: Self.today)
        #expect(graph.highlight?.contains("Bench +25%") == true)
        #expect(graph.highlight?.contains("Squat +10%") == true)
        let extra = Self.session(30, "curl", muscle: .biceps, [(6, 30)])
        let three = CustomGraph(sets: GraphSet.sets(from: rows + [extra]), settings: graph.settings,
                                interval: nil, unit: .pounds, calendar: Self.calendar, today: Self.today)
        #expect(three.highlight?.contains("2 of 3 plotted exercises logged") == true)
        #expect(three.highlight?.contains("+25%") == false)
    }

    @Test("Every menu subtitle and note fits on one line")
    func meaningsFitOneLine() {
        let subtitles = GraphMetric.allCases.map(\.meaning) + GraphAxis.allCases.map(\.meaning)
            + GraphGrouping.allCases.map(\.meaning)
        for line in subtitles { #expect(line.count <= GraphMeaning.limit, "\(line) is \(line.count) characters") }
        for line in [GraphMeaning.oneSide, "Top 12 exercises shown.", "Top 6 exercises colored."] {
            #expect(line.count <= GraphMeaning.noteLimit, "\(line) is \(line.count) characters")
        }
    }
}
