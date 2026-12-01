import Foundation
import Testing
@testable import PowerJack

@MainActor
struct StudyAnswerTests {
    private let date = Date(timeIntervalSince1970: 1_750_000_000)

    private func history(key: String, workouts: [[[Int?]]], bodyweight: Bool = false) -> StudyHistory {
        let program = UUID()
        let batch = UUID()
        var records: [HistoryRecord] = []
        for (workout, slots) in workouts.enumerated() {
            for (slot, reps) in slots.enumerated() {
                for (set, actual) in reps.enumerated() {
                    var row = HistoryRow(programID: program)
                    row.day = workout + 1
                    row.exerciseNumber = slot + 1
                    row.setNumber = set + 1
                    row.workoutEnded = date
                    row.workoutStatus = "Complete"
                    row.exerciseKey = key
                    row.exerciseName = key
                    row.primaryMuscle = Muscle.quads.rawValue
                    row.equipment = (bodyweight ? Equipment.bodyweight : .barbell).displayName
                    row.setType = "Working"
                    row.setStatus = actual == nil ? "Skipped" : "Complete"
                    row.rirTarget = "2"
                    row.effort = workout == 0 ? RepsInReserve.fiveOrMore.label : ""
                    row.targetReps = 5
                    row.targetWeightTenthsPounds = bodyweight ? nil : 1850
                    row.weightTenthsPounds = actual == nil || bodyweight ? nil : 1850
                    row.reps = actual
                    records.append(HistoryRecord(row, batchID: batch, savedAt: date, programStarted: date, order: records.count))
                }
            }
        }
        return StudyHistory(programs: [], archive: records.map(\.archived), logs: [], unit: .pounds, today: date)
    }

    @Test("A bodyweight lift's strength line is its best set's reps in each workout")
    func pushupRows() {
        let source = history(key: "catalog:push-up", workouts: [[[3, 4], [5]], [[7, 8, 9]]], bodyweight: true)
        let result = source.result(for: .strength)
        guard case .liftPanels(let series) = result.figure else {
            Issue.record("Expected a push-up panel")
            return
        }
        #expect(series.first?.points.map(\.y).sorted() == [5, 9])
        #expect(result.yLabel == "Best set reps")
        #expect(result.headline?.hasSuffix("reps") == true)
    }

    @Test("Total lifted adds weight × reps, and rep ranges count working sets")
    func workloadAnswers() {
        let source = history(key: StudyHistory.squat, workouts: [[[5, 5]], [[10, 10]]])
        let lifted = source.result(for: .totalLifted)
        #expect(lifted.summary.hasPrefix("5,550 lb"))
        #expect(lifted.headline?.hasSuffix("K lb") == true)
        let ranges = source.result(for: .repRanges)
        #expect(ranges.summary.contains("1–5 reps: 2 sets"))
        #expect(ranges.summary.contains("6–10 reps: 2 sets"))
    }
}
