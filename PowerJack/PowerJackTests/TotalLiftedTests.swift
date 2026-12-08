import Foundation
import Testing

@testable import PowerJack

/// Total Lifted sums weight × reps over completed working sets, and old saved charts that are gone decode safely.
@MainActor
struct TotalLiftedTests {
    private static let calendar = DataSummaryTests.calendar
    private static let today = DataSummaryTests.today

    private static func session(_ date: Date, equipment: (loaded: Bool, repsOnly: Bool, bands: Bool) = (true, false, false),
                                _ sets: [StudySet], warmups: [StudySet] = []) -> StudySession {
        StudySession(date: date, workout: "w-\(date.timeIntervalSinceReferenceDate)", routine: "", block: nil,
                     blockWeek: nil, seconds: nil, finished: true, slot: 0, superset: false, key: "squat", name: "Squat",
                     planned: nil, primary: .quads, assisting: nil, loaded: equipment.loaded,
                     repsOnly: equipment.repsOnly, usesBands: equipment.bands, targetRIR: nil, sets: sets,
                     warmups: warmups)
    }

    private static func set(_ reps: Int, _ pounds: Int?, _ status: Status = .complete) -> StudySet {
        StudySet(reps: reps, load: pounds.map { $0 * 10 }, status: status)
    }

    @Test("Completed working sets add weight × reps. Warmups and skipped sets don't count")
    func workingSetsOnly() {
        let session = Self.session(Self.today, [Self.set(5, 225), Self.set(5, 225), Self.set(5, 225, .skipped)],
                                   warmups: [Self.set(5, 135)])
        #expect(TotalLifted.tenths(session) == 2 * 5 * 2250)
    }

    @Test("Bodyweight, reps-only and band sets are left out")
    func weightedLiftsOnly() {
        let bodyweight = Self.session(Self.today, equipment: (false, true, false), [Self.set(12, nil)])
        let added = Self.session(Self.today, equipment: (false, false, false), [Self.set(8, 25)])
        let bands = Self.session(Self.today, equipment: (false, true, true), [Self.set(15, nil)])
        #expect([bodyweight, added, bands].allSatisfy { TotalLifted.tenths($0) == 0 })
    }

    @Test("A dumbbell lift counts both dumbbells, unless it's one dumbbell held in both hands")
    func dumbbells() {
        var curl = Self.session(Self.today, [Self.set(10, 30)])
        #expect(TotalLifted.tenths(curl) == 10 * 300)
        curl.twoDumbbells = true
        #expect(TotalLifted.tenths(curl) == 2 * 10 * 300)

        #expect(TotalLifted.countsTwoDumbbells(.dumbbell, key: "catalog:dumbbell-curl"))
        #expect(TotalLifted.countsTwoDumbbells(.dumbbell, key: "catalog:one-arm-dumbbell-row"))
        #expect(TotalLifted.countsTwoDumbbells(.dumbbell, key: "own:\(UUID().uuidString)"))
        #expect(!TotalLifted.countsTwoDumbbells(.dumbbell, key: "catalog:dumbbell-goblet-squat"))
        #expect(!TotalLifted.countsTwoDumbbells(.barbell, key: "catalog:barbell-back-squat"))
        #expect(!TotalLifted.countsTwoDumbbells(.kettlebell, key: "catalog:kettlebell-swing"))
    }

    @Test("Totals show in the lifter's unit, exact on the page and compact on the tile")
    func units() {
        let tenths = 12_143_500
        #expect(TotalLifted.exact(tenths, .pounds) == "1,214,350 lb")
        #expect(TotalLifted.compact(tenths, .pounds) == "1.2M lb")
        #expect(TotalLifted.exact(10_000, .kilograms) == "454 kg")
        #expect(TotalLifted.compact(940 * 10, .pounds) == "940 lb")
    }

    @Test("A period's change compares it with the equally long span before")
    func periodChange() {
        #expect(TotalLifted.percentChange(1080, from: 1000) == 8)
        #expect(TotalLifted.percentChange(900, from: 1000) == -10)
        #expect(TotalLifted.percentChange(500, from: 0) == nil)
        let sessions = [Self.session(Self.calendar.date(byAdding: .day, value: -40, to: Self.today)!, [Self.set(10, 100)]),
                        Self.session(Self.calendar.date(byAdding: .day, value: -10, to: Self.today)!, [Self.set(10, 110)])]
        let start = Self.calendar.date(byAdding: .day, value: -30, to: Self.today)!
        let before = Self.calendar.date(byAdding: .day, value: -60, to: Self.today)!
        let now = TotalLifted.tenths(sessions, from: start, to: Self.today)
        let then = TotalLifted.tenths(sessions, from: before, to: start)
        #expect(TotalLifted.percentChange(now, from: then) == 10)
    }

    @Test("Top lifts are each lift's share of the total, largest first")
    func topLifts() {
        var bench = Self.session(Self.today, [Self.set(10, 100)])
        bench.key = "bench"
        bench.name = "Bench"
        let squat = Self.session(Self.today, [Self.set(10, 300)])
        let top = TotalLifted.topLifts([bench, squat])
        #expect(top.map(\.name) == ["Squat", "Bench"])
        #expect(top.map(\.share) == [0.75, 0.25])
    }

    @Test("The home card compares this month so far with the same days of last month")
    func homeCard() throws {
        // Today is Nov 24: Nov 1–24 against Oct 1–24. Oct 28 is past that point and doesn't count.
        let sessions = [
            Self.session(DataSummaryTests.date(11, 3), [Self.set(10, 110)]),
            Self.session(DataSummaryTests.date(10, 6), [Self.set(10, 100)]),
            Self.session(DataSummaryTests.date(10, 28), [Self.set(10, 500)]),
        ]
        let lifted = try #require(DataSummary.lifted(sessions, today: Self.today, calendar: Self.calendar))
        #expect(lifted.month == 11_000)
        #expect(lifted.lastMonth == 10_000)
        #expect(lifted.change == 10)
        #expect(lifted.months.count == 6)
        #expect(lifted.months.suffix(2) == [60_000, 11_000])
    }

    @Test("Favorites and saved views of charts that are gone are dropped, the rest kept")
    func retiredChartsDecode() throws {
        // As an earlier build wrote them: a duration chart (21), a volume-load chart (34), records (8), Estimated 1RM (7),
        // and Set Volume (1), which is still here.
        let favorites = #"{"version":1,"charts":["#
            + #"{"id":"6F1C2A8E-2B44-4C55-9A1B-1E2D3C4B5A60","study":21,"name":"Workout Completion Times","options":{"period":{"original":{}},"muscles":[],"exerciseKeys":[],"transpose":false,"presentation":"original","parameters":[]}},"#
            + #"{"id":"6F1C2A8E-2B44-4C55-9A1B-1E2D3C4B5A61","study":34,"name":"Changes in Volume Load","options":{"period":{"original":{}},"muscles":[],"exerciseKeys":[],"transpose":false,"presentation":"original","parameters":[]}},"#
            + #"{"id":"6F1C2A8E-2B44-4C55-9A1B-1E2D3C4B5A62","study":8,"name":"Squat Records","options":{"muscles":[],"exerciseKeys":[]}},"#
            + #"{"id":"6F1C2A8E-2B44-4C55-9A1B-1E2D3C4B5A63","study":7,"name":"Strength","options":{"period":{"all":{}},"muscles":[],"exerciseKeys":["catalog:barbell-back-squat"],"transpose":false,"presentation":"original","parameters":[]}},"#
            + #"{"id":"6F1C2A8E-2B44-4C55-9A1B-1E2D3C4B5A64","study":1,"name":"Set Volume","options":{"period":{"all":{}},"muscles":[],"exerciseKeys":["catalog:barbell-back-squat"],"transpose":false,"presentation":"original","parameters":[]}}"#
            + "]}"
        let decoded = FavoriteCharts(data: Data(favorites.utf8))
        #expect(decoded.charts.map(\.study) == [.weeklySets])
        #expect(decoded.charts.first?.options.exerciseKeys == ["catalog:barbell-back-squat"])
        // Starring another chart keeps the readable one.
        let toggled = try decoded.toggling(.totalLifted, options: StudyOptions(), name: "Total Lifted")
        #expect(FavoriteCharts(data: toggled).charts.map(\.study) == [.totalLifted, .weeklySets])

        let views = #"{"21":{"period":{"all":{}},"muscles":[],"exerciseKeys":[],"transpose":false,"presentation":"original","parameters":[]},"#
            + #""8":{},"7":{"period":{"all":{}},"muscles":[],"exerciseKeys":[],"transpose":false,"presentation":"original","parameters":[]},"#
            + #""1":{"period":{"all":{}},"muscles":[],"exerciseKeys":[],"transpose":false,"presentation":"original","parameters":[]}}"#
        let saved = SavedStudyViews(data: Data(views.utf8))
        #expect(saved[.weeklySets].range == .all)
        #expect(TrainingStudy.allCases.filter { saved.has($0) } == [.weeklySets])
        let gallery = ChartSearch.gallery(history: ChartSearchFixture.history(), saved: saved)
        #expect(gallery.cards.map(\.id.study) == TrainingStudy.galleryTiles)
    }

    @Test("Weight Moved leaves the gallery but still opens from its Data card, favorites and search")
    func hiddenFromGallery() throws {
        #expect(!TrainingStudy.galleryTiles.contains(.totalLifted))
        let gallery = ChartSearch.gallery(history: ChartSearchFixture.history(), saved: SavedStudyViews(data: Data()))
        #expect(!gallery.cards.map(\.id.study).contains(.totalLifted))
        // The Data home card still gets a full chart to open.
        let card = ChartSearch.card(for: .totalLifted, history: ChartSearchFixture.history(), saved: SavedStudyViews(data: Data()))
        #expect(card.id == GalleryCardID(study: .totalLifted, exerciseKeys: []))
        #expect(card.result.figure != nil)
        let favorites = try FavoriteCharts(data: Data()).toggling(.totalLifted, options: StudyOptions(), name: "Weight Moved")
        #expect(FavoriteCharts(data: favorites).charts.first?.study == .totalLifted)
        #expect(ChartIndex(encoder: nil).relevant(for: "total weight lifted")?.first == .totalLifted)
    }

    @Test("Every retired chart's number no longer names a chart")
    func retiredNumbers() {
        for raw in [3, 4, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 29, 30, 33, 34, 35] {
            #expect(TrainingStudy(rawValue: raw) == nil, "\(raw)")
        }
    }
}
