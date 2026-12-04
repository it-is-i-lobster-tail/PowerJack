import Foundation
import Testing

@testable import PowerJack

/// Reps by Muscle counts each group's, muscle's and exercise's reps and completed working sets by range,
/// and its draw-in is remembered only until the app quits.
@MainActor
@Suite(.serialized)
struct RepRangeCountTests {
    private static let calendar = ChartSearchFixture.calendar
    private static let today = ChartSearchFixture.today

    private func session(_ key: String, _ name: String, _ muscle: Muscle, reps: [Int], daysAgo: Int = 3,
                         warmups: [Int] = [], skipped: [Int] = []) -> StudySession {
        let date = Self.calendar.date(byAdding: .day, value: -daysAgo, to: Self.today)!
        let sets = reps.map { StudySet(reps: $0, load: 1000, status: .complete) }
            + skipped.map { StudySet(reps: $0, load: 1000, status: .skipped) }
        return StudySession(date: date, workout: "w\(daysAgo)\(key)", routine: "Test", finished: true, slot: 0,
                            superset: false, key: key, name: name, primary: muscle, loaded: true, sets: sets,
                            warmups: warmups.map { StudySet(reps: $0, load: 500, status: .complete) })
    }

    private func history(_ sessions: [StudySession]) -> StudyHistory {
        var parts = HistoryParts()
        parts.imported = sessions
        // Set to the chart's default range (last 3 months), as the chart page does.
        return StudyHistory(parts: parts, unit: .pounds, today: Self.today, calendar: Self.calendar)
            .configured(for: StudyOptions(), study: .repRanges)
    }

    private var sample: StudyHistory {
        history([
            session("press", "Overhead Press", .shoulders, reps: [5, 5, 5, 8], warmups: [10, 10], skipped: [5]),
            session("raise", "Lateral Raise", .shoulders, reps: [12, 15, 20, 20, 8]),
            session("face", "Face Pull", .shoulders, reps: [15, 15]),
            session("bench", "Bench Press", .chest, reps: [3, 3, 6]),
            session("old", "Old Press", .shoulders, reps: [5, 5, 5], daysAgo: 200),
        ])
    }

    @Test("Muscles count only completed working sets in the last 3 months, most sets first")
    func perMuscle() {
        let rows = sample.repRangeMuscleRows(muscles: Muscle.allCases)
        #expect(rows.map(\.name) == ["Shoulders", "Chest"])
        #expect(rows[0].split.counts == [3, 2, 4, 2], "warm-ups, skipped sets and old sets don't count")
        #expect(rows[1].split.counts == [2, 1, 0, 0])
        #expect(rows[0].link == .muscle(.shoulders))
    }

    @Test("A muscle's page lists every exercise by reps, even ones with only a few")
    func perLift() {
        let page = sample.repRangeLifts(for: .shoulders)
        #expect(page.overall?.split.total == 11)
        #expect(page.lifts.map(\.name) == ["Lateral Raise", "Face Pull", "Overhead Press"])
        #expect(page.lifts.map(\.split.counts).prefix(2) == [[0, 1, 2, 2], [0, 0, 2, 0]])
        #expect(page.lifts.map(\.reps) == [75, 30, 23])
        #expect(page.lifts.first?.link == .lift("raise"))
        #expect(sample.repRangeLifts(for: .calves).overall == nil)
    }

    @Test("Whole-percent shares always add up to 100")
    func sharesAddUp() {
        for reps in [[1, 6, 11], [1, 1, 6, 11, 16, 16, 16], [5], [3, 8, 8, 13, 13, 13, 20], Array(1...29)] {
            let split = RepRangeSplit(reps: reps)
            #expect(split.percents.reduce(0, +) == 100, "\(reps)")
            #expect(abs(split.fractions.reduce(0, +) - 1) < 0.000_001)
        }
        #expect(RepRangeSplit(reps: [1, 6, 11]).percents == [34, 33, 33, 0])
        #expect(RepRangeSplit(reps: []).percents == [0, 0, 0, 0])
    }

    @Test("The chart's rows and table come from the same counts")
    func chartMatchesHelper() {
        let result = sample.result(for: .repRanges)
        #expect(result.repRangeRows == sample.repRangeRows(parts: StudyHistory.mainMuscles, dots: true))
        #expect(result.usesRepRangeBars)
        #expect(result.detail?.rows.first == ["Shoulders", "91%", "128", "3", "2", "4", "2"])
        #expect(result.summary.hasPrefix("140 reps"))
    }

    @Test("Reps by Muscle rows are single muscles by reps, with share, change and their pie color")
    func groupRows() throws {
        let rows = history([
            session("curl", "Curl", .biceps, reps: [10, 10]),
            session("push", "Pushdown", .triceps, reps: [10, 10]),
            session("squat", "Squat", .quads, reps: [5, 5]),
            session("squat", "Squat", .quads, reps: [5, 5, 5, 5], daysAgo: 120),
            session("curl", "Curl", .biceps, reps: [10, 10, 10, 10, 10], daysAgo: 120),
        ]).result(for: .repRanges)
        #expect(Set(rows.repRangeRows.map(\.name)) == ["Biceps", "Triceps", "Quads"])
        let biceps = try #require(rows.repRangeRows.first { $0.name == "Biceps" })
        #expect(biceps.link == .muscle(.biceps))
        #expect(biceps.reps == 20)
        #expect(biceps.share == 0.4)
        #expect(biceps.change == -30, "20 reps now against 50 in the 3 months before")
        #expect(biceps.dot == StudyHistory.mainMuscles.firstIndex { $0.name == "Biceps" })
        #expect(rows.repRangeRows.last?.link == .muscle(.quads))
        #expect(rows.repRangeRows.last?.change == -10)
        let pie = try #require(rows.repsPie)
        #expect(pie.title == "All reps")
        #expect(Set(pie.slices.map(\.name)) == ["Biceps", "Triceps", "Quads"])
        #expect(pie.total == 50)
        #expect(pie.slices.first { $0.name == "Biceps" }?.color == biceps.dot, "a row's dot matches its slice")
    }

    @Test("A one-muscle group opens its muscle page; a group page lists its muscles")
    func groupLinks() throws {
        let result = sample.result(for: .repRanges)
        #expect(result.repRangeRows.map(\.link) == [.muscle(.shoulders), .muscle(.chest)])
        let arms = history([
            session("curl", "Curl", .biceps, reps: [10, 10, 10]),
            session("push", "Pushdown", .triceps, reps: [10]),
        ])
        let muscles = arms.repRangeMuscleRows(muscles: [.biceps, .triceps, .forearms])
        #expect(muscles.map(\.name) == ["Biceps", "Triceps"])
        #expect(muscles.map(\.share) == [0.75, 0.25])
        let page = arms.repRangeLifts(for: [.biceps, .triceps, .forearms], name: "Arms")
        #expect(page.overall?.reps == 40)
        #expect(page.overall?.share == 1)
        #expect(page.lifts.map(\.name) == ["Curl", "Pushdown"])
    }

    @Test("Changes and Muscle Volume leave the gallery but still open from saved favorites and views")
    func hiddenCharts() throws {
        #expect(TrainingStudy.galleryTiles.contains(.repRanges))
        #expect(!TrainingStudy.galleryTiles.contains(.changes))
        #expect(!TrainingStudy.galleryTiles.contains(.muscleVolume))
        let favorites = try FavoriteCharts(data: Data()).toggling(.muscleVolume, options: StudyOptions(range: .week), name: "Reps")
        #expect(FavoriteCharts(data: favorites).charts.first?.study == .muscleVolume)
        #expect(sample.result(for: .muscleVolume).figure != nil)
        #expect(sample.result(for: .changes).figure != nil)
    }

    @Test("Core joins abs and obliques in one row and one slice that opens its exercises")
    func coreRow() {
        let rows = history([
            session("crunch", "Crunch", .abs, reps: [15]),
            session("twist", "Twist", .obliques, reps: [10]),
        ]).result(for: .repRanges)
        #expect(rows.repRangeRows.map(\.name) == ["Core"])
        #expect(rows.repRangeRows.first?.link == .group("Core"))
        #expect(rows.repsPie?.slices.first?.parts.map(\.name).sorted() == ["Crunch", "Twist"])
    }

    @Test("All history has nothing before it, so no change shows")
    func allHidesChange() {
        var parts = HistoryParts()
        parts.imported = [session("curl", "Curl", .biceps, reps: [10, 10])]
        let all = StudyHistory(parts: parts, unit: .pounds, today: Self.today, calendar: Self.calendar)
            .configured(for: StudyOptions(range: .all), study: .repRanges)
        #expect(all.repRangeMuscleRows(muscles: Muscle.allCases).map(\.change) == [nil])
        #expect(all.repRangeLifts(for: .biceps).overall?.change == nil)
        #expect(all.result(for: .repRanges, options: StudyOptions(range: .all)).repRangeRows.first?.change == nil)
        #expect(all.result(for: .repRanges, options: StudyOptions(range: .all)).repRangeRows.first?.share == 1)
    }

    @Test("A chart draws in once per launch, remembered in memory only")
    func drawMemory() {
        ChartDrawMemory.forget()
        #expect(!ChartDrawMemory.hasDrawn("repRanges"))
        ChartDrawMemory.markDrawn("repRanges")
        #expect(ChartDrawMemory.hasDrawn("repRanges"))
        #expect(!ChartDrawMemory.hasDrawn("repRanges.shoulders.lifts"))
        ChartDrawMemory.forget()
        #expect(!ChartDrawMemory.hasDrawn("repRanges"), "a fresh launch starts empty")
    }
}
