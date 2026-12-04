import Foundation
import Testing

@testable import PowerJack

/// The gallery puts the charts used most first, and charts the lifter dragged into place stay there.
@MainActor
struct ChartOrderTests {
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    let now = Date(timeIntervalSince1970: 1_796_000_000)

    func daysAgo(_ days: Int) -> Date { now.addingTimeInterval(-Double(days) * 86_400) }

    // MARK: Scoring

    @Test("A tap counts 0.7 in the last 30 days, 0.3 in days 31 to 90, and nothing after")
    func weights() {
        let usage = ChartUsage()
            .tapping("recent", now: daysAgo(0), calendar: calendar)
            .tapping("edge", now: daysAgo(29), calendar: calendar)
            .tapping("older", now: daysAgo(30), calendar: calendar)
            .tapping("oldest", now: daysAgo(89), calendar: calendar)
            .tapping("gone", now: daysAgo(90), calendar: calendar)
        #expect(usage.score("recent", now: now, calendar: calendar) == 0.7)
        #expect(usage.score("edge", now: now, calendar: calendar) == 0.7)
        #expect(usage.score("older", now: now, calendar: calendar) == 0.3)
        #expect(usage.score("oldest", now: now, calendar: calendar) == 0.3)
        #expect(usage.score("gone", now: now, calendar: calendar) == 0)
        #expect(usage.scores(now: now, calendar: calendar)["gone"] == nil)
    }

    @Test("30 seconds of looking equal a tap, and one look counts at most a minute")
    func viewingTime() {
        let usage = ChartUsage()
            .viewing("short", seconds: 30, now: now, calendar: calendar)
            .viewing("long", seconds: 600, now: now, calendar: calendar)
            .viewing("twice", seconds: 600, now: now, calendar: calendar)
            .viewing("twice", seconds: 600, now: now, calendar: calendar)
            .viewing("none", seconds: -5, now: now, calendar: calendar)
        #expect(usage.score("short", now: now, calendar: calendar) == 0.7)
        #expect(usage.score("long", now: now, calendar: calendar) == 1.4, "capped at 60 s, two taps' worth")
        #expect(abs(usage.score("twice", now: now, calendar: calendar) - 2.8) < 1e-9, "each look has its own cap")
        #expect(usage.days["none"] == nil)
    }

    @Test("Use older than 90 days is dropped from the store")
    func pruning() {
        let usage = ChartUsage()
            .tapping("old", now: daysAgo(120), calendar: calendar)
            .tapping("kept", now: daysAgo(10), calendar: calendar)
            .pruned(now: now, calendar: calendar)
        #expect(usage.days.keys.sorted() == ["kept"])
    }

    @Test("Usage round-trips, and unreadable data starts empty", arguments: [
        Data(), Data("not json".utf8), Data(#"{"version": 2, "days": {}}"#.utf8),
    ])
    func usagePersistence(bad: Data) {
        let usage = ChartUsage().tapping("a", now: now, calendar: calendar).viewing("a", seconds: 12, now: now, calendar: calendar)
        #expect(ChartUsage(data: usage.encoded) == usage)
        #expect(ChartUsage(data: bad) == ChartUsage())
    }

    // MARK: Order

    @Test("Most used first; unused and tied charts keep their gallery order")
    func scoreOrder() {
        let keys = ["a", "b", "c", "d"]
        #expect(ChartOrder.arranged(keys, scores: [:], pins: [:]) == keys)
        #expect(ChartOrder.arranged(keys, scores: ["c": 2, "d": 1, "b": 1], pins: [:]) == ["c", "b", "d", "a"])
    }

    @Test("A pinned chart holds its slot however much the others are used")
    func pinsHold() {
        let keys = ["a", "b", "c", "d", "e"]
        let scores = ["e": 9.0, "d": 8, "c": 7, "b": 6, "a": 5]
        #expect(ChartOrder.arranged(keys, scores: scores, pins: ["a": 1]) == ["e", "a", "d", "c", "b"])
        #expect(ChartOrder.arranged(keys, scores: scores, pins: ["a": 0, "b": 4]) == ["a", "e", "d", "c", "b"])
    }

    @Test("A pin past the end falls to the end, and pins of missing charts are ignored")
    func outOfRange() {
        #expect(ChartOrder.arranged(["a", "b", "c"], scores: [:], pins: ["a": 7]) == ["b", "c", "a"])
        #expect(ChartOrder.arranged(["a", "b"], scores: [:], pins: ["gone": 0]) == ["a", "b"])
        #expect(ChartOrder.arranged(["a", "b", "c"], scores: [:], pins: ["a": 5, "b": 3]) == ["c", "b", "a"])
    }

    @Test("New charts join by score, and a retired chart simply leaves")
    func joinAndLeave() {
        let pins = ["b": 0]
        #expect(ChartOrder.arranged(["new", "a", "b"], scores: [:], pins: pins) == ["b", "new", "a"])
        #expect(ChartOrder.arranged(["a"], scores: [:], pins: pins) == ["a"])
    }

    // MARK: Pins

    @Test("Dropping on a pinned slot moves that chart one slot later")
    func pinningCascades() {
        let pins = ChartPins()
            .pinning("a", at: 0, in: .charts)
            .pinning("b", at: 1, in: .charts)
            .pinning("c", at: 0, in: .charts)
        #expect(pins[.charts] == ["c": 0, "a": 1, "b": 2])
        let moved = pins.pinning("c", at: 3, in: .charts)
        #expect(moved[.charts] == ["c": 3, "a": 1, "b": 2], "moving a pin frees its old slot")
    }

    @Test("Each section keeps its own pins")
    func sections() {
        let pins = ChartPins().pinning("a", at: 2, in: .favorites).pinning("a", at: 0, in: .charts)
        #expect(pins[.favorites] == ["a": 2])
        #expect(pins[.charts] == ["a": 0])
    }

    @Test("Unstarring or deleting a chart drops its pin")
    func unpin() {
        let pins = ChartPins()
            .pinning(GalleryTileKey.favorite(UUID()), at: 0, in: .favorites)
            .pinning(GalleryTileKey.savedGraph(UUID()), at: 1, in: .charts)
            .pinning(GalleryTileKey.chart(.workouts), at: 0, in: .charts)
        let kept = pins
            .keeping(.favorites) { _ in false }
            .keeping(.charts) { !GalleryTileKey.isSavedGraph($0) }
        #expect(kept[.favorites].isEmpty)
        #expect(kept[.charts] == [GalleryTileKey.chart(.workouts): 0])
    }

    // MARK: Moving between sections

    @Test("Dragging a chart into Favorites drops its All charts pin and pins the favorite at the drop slot")
    func moveIntoFavorites() {
        let favorite = GalleryTileKey.favorite(UUID())
        let chart = GalleryTileKey.chart(.workouts)
        let pins = ChartPins()
            .pinning(chart, at: 2, in: .charts)
            .pinning("other", at: 0, in: .charts)
            .pinning("held", at: 1, in: .favorites)
            .moving(chart, from: .charts, to: favorite, at: 1, in: .favorites)
        #expect(pins[.charts] == ["other": 0])
        #expect(pins[.favorites] == [favorite: 1, "held": 2], "the favorite already there moves one slot later")
    }

    @Test("Dragging a favorite out unpins it in Favorites and pins its chart in All charts")
    func moveOutOfFavorites() {
        let favorite = GalleryTileKey.favorite(UUID())
        let chart = GalleryTileKey.chart(.workouts)
        let pins = ChartPins()
            .pinning(favorite, at: 0, in: .favorites)
            .moving(favorite, from: .favorites, to: chart, at: 3, in: .charts)
        #expect(pins[.favorites].isEmpty)
        #expect(pins[.charts] == [chart: 3])
        #expect(ChartOrder.arranged(["a", "b", "c", chart, "d"], scores: [chart: 0, "d": 9], pins: pins[.charts])
                == ["d", "a", "b", chart, "c"])
    }

    @Test("A saved graph keeps its key in both sections and takes the drop slot")
    func moveSavedGraph() {
        let graph = GalleryTileKey.savedGraph(UUID())
        let pins = ChartPins()
            .pinning(graph, at: 4, in: .charts)
            .moving(graph, from: .charts, to: graph, at: 0, in: .favorites)
        #expect(pins[.charts].isEmpty)
        #expect(pins[.favorites] == [graph: 0])
    }

    @Test("A chart dragged into Favorites is added once, and its favorite's id comes back")
    func addingFavorite() throws {
        let options = StudyOptions()
        let first = try FavoriteCharts(data: Data()).adding(.workouts, options: options, name: "Workout Time")
        let again = try FavoriteCharts(data: first.data).adding(.workouts, options: options, name: "Workout Time")
        let saved = FavoriteCharts(data: again.data)
        #expect(saved.charts.count == 1)
        #expect(again.id == first.id)
        #expect(saved.charts.first?.id == first.id)
    }

    @Test("Pins round-trip, and unreadable data starts empty", arguments: [
        Data(), Data("[]".utf8), Data(#"{"version": 9, "slots": {}}"#.utf8),
    ])
    func pinsPersistence(bad: Data) {
        let pins = ChartPins().pinning("a", at: 3, in: .favorites).pinning("b", at: 0, in: .charts)
        #expect(ChartPins(data: pins.encoded) == pins)
        #expect(ChartPins(data: bad) == ChartPins())
    }
}
