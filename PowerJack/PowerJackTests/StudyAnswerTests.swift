import Foundation
import Testing
@testable import PowerJack

@MainActor
struct StudyAnswerTests {
    private let date = Date(timeIntervalSince1970: 1_750_000_000)

    private func history(key: String, workouts: [[[Int?]]], bodyweight: Bool = false,
                         imported: [ImportedSet] = []) -> StudyHistory {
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
        return StudyHistory(programs: [], archive: records.map(\.archived), logs: [], imported: imported, unit: .pounds,
                            today: date)
    }

    @Test("A bodyweight lift's strength line is its best set's reps each day")
    func pushupRows() {
        let source = history(key: "catalog:push-up", workouts: [[[3, 4], [5]], [[7, 8, 9]]], bodyweight: true)
        let result = source.result(for: .strength)
        guard case .liftPanels(let series) = result.figure else {
            Issue.record("Expected a push-up panel")
            return
        }
        // Both workouts fall on the same day, so the day's best set wins.
        #expect(series.first?.points.map(\.y) == [9])
        #expect(result.yLabel == "Best set reps")
        #expect(result.headline?.hasSuffix("reps") == true)
    }

    @Test("Estimated 1RM takes each day's best set, from workouts and imported days alike")
    func estimatedMaxEachDay() {
        let imported = ImportedSet()
        imported.trainingDay = "2025-06-01"
        imported.exerciseKey = StudyHistory.squat
        imported.exerciseName = "Squat"
        imported.weightTenthsPounds = 2000
        imported.reps = 5
        // Two workouts on one day give one point from the best set, 185 × 6, even though the first was rated easy.
        // Epley: 185 × (1 + 6/30) = 222, and the imported 200 × 5 = 233.3.
        let source = history(key: StudyHistory.squat, workouts: [[[5]], [[3, 6]]], imported: [imported])
        let result = source.result(for: .strength)
        #expect(result.displayTitle == "Estimated 1RM")
        guard case .liftPanels(let series) = result.figure else {
            Issue.record("Expected a squat panel")
            return
        }
        // A point a week, each the best day of the 4 weeks before it: the imported day stays the best.
        #expect(series.first?.points.map(\.y) == [233.3, 233.3, 233.3])
        #expect(series.first?.best?.value == "233 lb")
        #expect(series.first?.best?.label.hasPrefix("Best est. 1RM · 200 × 5 · ") == true)
        #expect(result.detail?.rows.count == 2)
    }

    @Test("Estimated 1RM counts high-rep sets too, by Epley capped at 12 reps")
    func estimatedMaxHighReps() {
        let source = history(key: StudyHistory.squat, workouts: [[[15]]])
        guard case .liftPanels(let series) = source.result(for: .strength).figure else {
            Issue.record("Expected a squat panel")
            return
        }
        #expect(series.first?.points.map(\.y) == [259])
    }

    @Test("A single is the lift's real max, and shows as lifted when it's the best")
    func liftedSingle() {
        let source = history(key: StudyHistory.squat, workouts: [[[1]]])
        guard case .liftPanels(let series) = source.result(for: .strength).figure else {
            Issue.record("Expected a squat panel")
            return
        }
        #expect(series.first?.best?.value == "185 lb")
        #expect(series.first?.best?.label.hasPrefix("Best 1RM, lifted") == true)
    }

    @Test("Total lifted adds weight × reps, and rep ranges count working sets")
    func workloadAnswers() {
        let source = history(key: StudyHistory.squat, workouts: [[[5, 5]], [[10, 10]]])
        let lifted = source.result(for: .totalLifted)
        #expect(lifted.summary.hasPrefix("5,550 lb"))
        #expect(lifted.headline?.hasSuffix("K lb") == true)
        let ranges = source.result(for: .repRanges)
        #expect(ranges.repRangeRows.first?.split.counts == [2, 2, 0, 0])
        #expect(ranges.summary.hasPrefix("30 reps"))
    }
}
