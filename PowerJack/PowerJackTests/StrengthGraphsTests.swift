import Foundation
import Testing

@testable import PowerJack

/// The Estimated 1RM page: the lifter picks its exercises, the ones they open most come first,
/// and the title stays short however many are ticked.
@MainActor
struct StrengthGraphsTests {
    private static let calendar = ChartSearchFixture.calendar
    private static let today = ChartSearchFixture.today
    private static let lifts = [
        ("imported:squat", "Barbell Squat", Muscle.quads, 6),
        ("imported:bench", "Barbell Bench Press", Muscle.chest, 5),
        ("imported:deadlift", "Barbell Deadlift", Muscle.hamstrings, 4),
        ("imported:row", "Dumbbell Row", Muscle.back, 3),
        ("imported:press", "Overhead Press", Muscle.shoulders, 2),
    ]

    /// Squat is trained most, then bench, deadlift, row and press.
    private func history() -> StudyHistory {
        var sessions: [StudySession] = []
        for (key, name, muscle, count) in Self.lifts {
            for index in 0..<count {
                let date = Self.calendar.date(byAdding: .day, value: -(5 + index * 7), to: Self.today)!
                let sets = Array(repeating: StudySet(reps: 5, load: 1000 + index * 50, status: .complete), count: 3)
                sessions.append(StudySession(date: date, workout: "\(key)\(index)", routine: "Imported", finished: true,
                                             slot: sessions.count, superset: false, key: key, name: name,
                                             primary: muscle, loaded: true, sets: sets))
            }
        }
        var parts = HistoryParts()
        parts.imported = sessions
        return StudyHistory(parts: parts, unit: .pounds, today: Self.today, calendar: Self.calendar)
    }

    @Test("Every exercise with an estimate can be added, most-trained first")
    func choices() {
        #expect(history().strengthChoices().map(\.key) == Self.lifts.map(\.0))
        #expect(history().strengthChoices().first?.name == "Barbell Squat")
    }

    @Test("Ticked exercises become the page's graphs and stay through a save and reload")
    func pickedExercisesPersist() throws {
        let picked = ["imported:row", "imported:squat", "imported:press", "imported:bench"]
        let saved = try SavedStudyViews(data: Data()).saving(StudyOptions(exerciseKeys: picked), for: .strength)
        let options = SavedStudyViews(data: saved)[.strength]
        #expect(options.exerciseKeys == picked)
        #expect(history().result(for: .strength, options: options).graphKeys == picked)
    }

    @Test("The exercises opened most come first. Ties keep the chosen order")
    func orderedByLooks() {
        let picked = ["imported:squat", "imported:bench", "imported:deadlift"]
        var interest = ChartInterest().noting(lifts: ["imported:deadlift"], muscles: [], now: Self.today)
        interest = interest.noting(lifts: ["imported:deadlift", "imported:bench"], muscles: [], now: Self.today)
        let cache = ChartResultCache()
        let ranked = cache.result(for: .strength, options: StudyOptions(exerciseKeys: picked), in: history(),
                                  rank: interest.liftScores(now: Self.today))
        #expect(ranked.graphKeys == ["imported:deadlift", "imported:bench", "imported:squat"])
        #expect(ranked.subject?.hasPrefix("Deadlift") == true)

        let plain = cache.result(for: .strength, options: StudyOptions(exerciseKeys: picked), in: history())
        #expect(plain.graphKeys == picked)
    }

    @Test("Looks fade, so one from long ago counts less than one today")
    func recentLooksWin() {
        let old = Self.calendar.date(byAdding: .day, value: -60, to: Self.today)!
        let interest = ChartInterest()
            .noting(lifts: ["imported:bench"], muscles: [], now: old)
            .noting(lifts: ["imported:bench"], muscles: [], now: old)
            .noting(lifts: ["imported:squat"], muscles: [], now: Self.today)
        let order = StudyHistory.ordered(["imported:bench", "imported:squat"], by: interest.liftScores(now: Self.today))
        #expect(order == ["imported:squat", "imported:bench"])
    }

    @Test("Many exercises keep a short title and count them in the subtitle")
    func shortTitles() {
        let all = Self.lifts.map(\.0)
        let many = history().result(for: .strength, options: StudyOptions(exerciseKeys: all))
        #expect(many.displayTitle == "Estimated 1RM")
        #expect(many.scope == "5 exercises")

        let two = history().result(for: .strength, options: StudyOptions(exerciseKeys: Array(all.prefix(2))))
        #expect(two.scope == "Squat and Bench Press")
        #expect(two.displayTitle.contains("Barbell Squat"))
    }
}
