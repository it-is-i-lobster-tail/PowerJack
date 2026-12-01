import Foundation
import Testing

@testable import PowerJack

/// Load records by rep count always show every rep count; there is no target reps filter.
@MainActor
struct LoadRecordsTests {
    private func history() -> StudyHistory {
        let now = Date.now
        let program = UUID()
        let batch = UUID()
        let sets = [(5, 2250), (8, 1850), (10, 1550)]
        let records = sets.enumerated().map { index, set in
            var row = HistoryRow(programID: program)
            row.day = index + 1
            row.workoutEnded = now
            row.workoutStatus = "Complete"
            row.exerciseKey = StudyHistory.squat
            row.exerciseName = "Barbell Back Squat"
            row.equipment = Equipment.barbell.displayName
            row.setType = "Working"
            row.setStatus = "Complete"
            row.reps = set.0
            row.weightTenthsPounds = set.1
            return HistoryRecord(row, batchID: batch, savedAt: now, programStarted: now, order: index)
        }
        return StudyHistory(programs: [], archive: records.map(\.archived), logs: [], unit: .pounds, today: now)
    }

    @Test("The chart has no target reps setting")
    func noRepsSetting() {
        #expect(TrainingStudy.records.parameters.isEmpty)
    }

    @Test("A view saved with target reps still opens, showing every rep count with no reps in the title")
    func oldSavedTargetReps() throws {
        // Earlier versions saved the records chart's target reps with its other choices.
        let saved = Data(#"{"8":{"period":{"all":{}},"muscles":[],"exerciseKeys":[],"transpose":false,"presentation":"bar","parameters":["reps",8]}}"#.utf8)
        let options = SavedStudyViews(data: saved)[.records]
        #expect(options.period == .all && options.presentation == .bar)

        let result = history().result(for: .records, options: options)
        guard case .bars(let bars) = result.figure else {
            Issue.record("Expected a bar for each rep count")
            return
        }
        #expect(bars.map(\.label) == ["5", "8", "10"])
        #expect(result.displayTitle == "Records · All History")
        #expect(!result.galleryCaption.contains("8"))
    }

    @Test("A search that names a rep count opens the chart without filtering it")
    func searchRepCount() {
        let history = history()
        let query = ChartQuery("heaviest squat for 8 reps", history: history)
        #expect(query.parameters[.reps] == 8)
        let options = query.options(for: .records, saved: StudyOptions(), history: history)
        #expect(!options.isEmpty)
        for option in options {
            #expect(option.parameters[.reps] == nil)
            guard case .bars(let bars) = history.result(for: .records, options: option).figure else {
                Issue.record("Expected records")
                return
            }
            #expect(bars.count == 3)
        }
    }
}
