import Foundation
import Testing

@testable import PowerJack

/// Rep Ranges counts each muscle's and each lift's completed working sets by range,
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

    @Test("A muscle's page lists its lifts by sets, with lifts of under 3 sets apart")
    func perLift() {
        let page = sample.repRangeLifts(for: .shoulders)
        #expect(page.overall?.split.total == 11)
        #expect(page.lifts.map(\.name) == ["Lateral Raise", "Overhead Press"])
        #expect(page.lifts.map(\.split.counts) == [[0, 1, 2, 2], [3, 1, 0, 0]])
        #expect(page.few.map(\.name) == ["Face Pull"])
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
        #expect(result.repRangeRows == sample.repRangeMuscleRows(muscles: Muscle.allCases))
        #expect(result.usesRepRangeBars)
        #expect(result.detail?.rows.first == ["Shoulders", "3", "2", "4", "2"])
        #expect(result.summary.contains("1–5 reps: 5 sets"))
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
