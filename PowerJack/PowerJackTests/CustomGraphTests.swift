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
        CustomGraph(sets: sets, settings: settings, interval: interval, unit: .pounds, calendar: calendar)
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

    @Test("Every style works with every axis, and a pie or a repeated axis drops coloring")
    func resolvedStyle() {
        #expect(GraphSettings(metric: .estimatedMax, axis: .lift, style: .pie).resolved.style == .pie)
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
        #expect(GraphFilter(saved: GraphFilter.lift("catalog:a").saved) == .lift("catalog:a"))
        #expect(GraphFilter(saved: "muscle:nope") == .all)
    }

    @Test("The pie splits the total between the places along the bottom")
    func pie() {
        let pie = Self.graph(GraphSettings(metric: .sets, axis: .muscle, style: .pie)).pie()
        #expect(pie.slices.map(\.name) == ["Quads", "Back", "Chest"])
        #expect(pie.total == 8)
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
