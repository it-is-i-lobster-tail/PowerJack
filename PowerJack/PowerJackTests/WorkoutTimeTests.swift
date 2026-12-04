import Foundation
import Testing

@testable import PowerJack

@MainActor
struct WorkoutTimeTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "GMT")!
        calendar.firstWeekday = 2
        return calendar
    }()

    /// Monday March 2, 2026 at 6 PM.
    private var start: Date { calendar.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 18))! }

    private struct Logged {
        let exercise: Int
        let key: String
        let muscle: String
        /// Seconds after the workout starts.
        let at: TimeInterval
    }

    /// Finished workouts on the given days after `start`, each lasting `minutes`, with its sets.
    private func history(_ workouts: [(day: Int, minutes: Double, sets: [Logged])]) -> StudyHistory {
        let program = UUID()
        let batch = UUID()
        var order = 0
        let records = workouts.flatMap { workout in
            let began = start.addingTimeInterval(TimeInterval(workout.day) * 86_400)
            return workout.sets.map { set in
                var row = HistoryRow(programID: program)
                row.day = workout.day + 1
                row.exerciseNumber = set.exercise
                row.workoutStatus = "Complete"
                row.workoutStarted = began
                row.workoutEnded = began.addingTimeInterval(workout.minutes * 60)
                row.workoutSeconds = workout.minutes * 60
                row.exerciseKey = set.key
                row.exerciseName = set.key
                row.primaryMuscle = set.muscle
                row.equipment = "Barbell"
                row.setType = "Working"
                row.setStatus = "Complete"
                row.weightTenthsPounds = 1350
                row.reps = 8
                row.setLogged = began.addingTimeInterval(set.at)
                order += 1
                return HistoryRecord(row, batchID: batch, savedAt: start, programStarted: start, order: order)
            }
        }
        return StudyHistory(programs: [], archive: records.map(\.archived), logs: [], unit: .pounds,
                            today: start.addingTimeInterval(20 * 86_400), calendar: calendar)
    }

    private var twoWorkouts: StudyHistory {
        history([
            (0, 40, [Logged(exercise: 1, key: "squat", muscle: "Quads", at: 120), Logged(exercise: 1, key: "squat", muscle: "Quads", at: 300),
                     Logged(exercise: 2, key: "bench", muscle: "Chest", at: 2000)]),
            (9, 20, [Logged(exercise: 1, key: "bench", muscle: "Chest", at: 600)]),
        ])
    }

    @Test("Each workout keeps its length, exercises and sets")
    func sessions() throws {
        let calendar = TrainingCalendar(history: twoWorkouts)
        #expect(calendar.sessions.count == 2)
        let first = try #require(calendar.sessions.min { $0.date < $1.date })
        #expect(first.minutes == 40)
        #expect(first.exercises == 2)
        #expect(first.sets == 3)
    }

    @Test("Weekly time adds up each week's workouts, with empty weeks at zero")
    func weeklyMinutes() {
        let calendar = TrainingCalendar(history: twoWorkouts)
        let weeks = calendar.minutesByWeek(calendar.weeks(from: start))
        #expect(weeks.map(\.minutes) == [40, 20, 0])
    }

    @Test("Each set takes the time since the set before it, capped at 15 minutes, by its muscle")
    func timeByMuscle() throws {
        let pie = try #require(twoWorkouts.timePie(from: start))
        let quads = try #require(pie.slices.first { $0.name == "Quads" })
        let chest = try #require(pie.slices.first { $0.name == "Chest" })
        // Squat: 2 min from the start, then 3 min. Bench: a 28 min gap capped at 15, then 10 min in the second workout.
        #expect(quads.value == 300)
        #expect(chest.value == 900 + 600)
        #expect(pie.measure == .time)
        #expect(chest.text == "25m")
    }

    @Test("Every slice is one main muscle, with abs and obliques together as Core")
    func mainMuscleSlices() {
        #expect(Set(StudyHistory.mainMuscles.map(\.name)) == [
            "Chest", "Shoulders", "Back", "Biceps", "Triceps", "Core", "Forearms",
            "Quads", "Adductors", "Glutes", "Calves", "Hamstrings",
        ])
        // Every muscle is in exactly one slice.
        #expect(StudyHistory.mainMuscles.flatMap(\.muscles).sorted { $0.rawValue < $1.rawValue }
            == Muscle.allCases.sorted { $0.rawValue < $1.rawValue })
        #expect(StudyHistory.mainMuscles.first { $0.name == "Core" }?.muscles == [.abs, .obliques])
        let pie = history([
            (0, 30, [Logged(exercise: 1, key: "squat", muscle: "Quads", at: 60), Logged(exercise: 2, key: "rdl", muscle: "Hamstrings", at: 120),
                     Logged(exercise: 3, key: "curl", muscle: "Biceps", at: 180), Logged(exercise: 4, key: "crunch", muscle: "Abs", at: 240),
                     Logged(exercise: 5, key: "twist", muscle: "Obliques", at: 300)]),
        ]).timePie(from: start)
        #expect(Set(pie?.slices.map(\.name) ?? []) == ["Quads", "Hamstrings", "Biceps", "Core"])
        // Each muscle keeps its own color, so no two slices share one.
        #expect(Set(pie?.slices.compactMap(\.color) ?? []).count == 4)
    }

    @Test("Every slice opens straight to its exercises, even with one exercise")
    func slicesOpenToExercises() throws {
        let pie = try #require(history([
            (0, 30, [Logged(exercise: 1, key: "squat", muscle: "Quads", at: 60), Logged(exercise: 2, key: "lunge", muscle: "Quads", at: 120),
                     Logged(exercise: 3, key: "crunch", muscle: "Abs", at: 180), Logged(exercise: 4, key: "twist", muscle: "Obliques", at: 240),
                     Logged(exercise: 5, key: "bench", muscle: "Chest", at: 300)]),
        ]).timePie(from: start))
        let quads = try #require(pie.slices.first { $0.name == "Quads" })
        #expect(Set(quads.parts.map(\.name)) == ["squat", "lunge"])
        let core = try #require(pie.slices.first { $0.name == "Core" })
        #expect(Set(core.parts.map(\.name)) == ["crunch", "twist"])
        #expect(core.parts.allSatisfy { $0.parts.isEmpty })
        let chest = try #require(pie.slices.first { $0.name == "Chest" })
        #expect(chest.parts.map(\.name) == ["bench"])
    }

    @Test("Nothing logged before the start date counts")
    func timeFromStart() {
        #expect(twoWorkouts.timePie(from: start.addingTimeInterval(30 * 86_400)) == nil)
    }

    @Test("The fitted line goes through points on a line, and needs more than one x")
    func fit() throws {
        let line = try #require(WorkoutSizeChart.fit([(1, 15), (2, 25), (3, 35)]))
        #expect(abs(line.slope - 10) < 0.0001)
        #expect(abs(line.base - 5) < 0.0001)
        #expect(WorkoutSizeChart.fit([(4, 30), (4, 50)]) == nil)
        #expect(WorkoutSizeChart.fit([(4, 30)]) == nil)
    }

    @Test("Time reads as hours and minutes")
    func text() {
        #expect(WorkoutTime.text(minutes: 112) == "1h 52m")
        #expect(WorkoutTime.text(minutes: 45) == "45m")
        #expect(StudyPie.Measure.time.short(3900) == "1h 5m")
    }
}
