import Foundation
import SwiftData
import SwiftUI
import Testing

@testable import PowerJack

@MainActor
struct TrainingStudyTests {
    @Test("All 9 charts have short unique names and respect missing data")
    func emptyGallery() {
        let history = StudyHistory(programs: [], archive: [], logs: [], unit: .pounds)
        let studies = TrainingStudy.allCases
        #expect(studies.count == 9)
        #expect(Set(studies.map(\.caption)).count == 9)
        for study in studies {
            #expect((1...3).contains(study.caption.split(separator: " ").count))
            #expect(history.result(for: study).figure == nil)
        }
    }

    #if DEBUG && targetEnvironment(simulator)
        @Test("The sample history supplies all 9 charts through real model rows")
        func populatedGallery() throws {
            let store = PowerJackStore(inMemory: true)
            let context = store.container!.mainContext
            let date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 24)))
            try SimulatorTrainingHistory.populate(in: context, now: date)
            let programs = try context.fetch(FetchDescriptor<Program>())
            let history = StudyHistory(
                programs: programs, archive: try HistoryArchive.records(in: context),
                logs: try context.fetch(FetchDescriptor<WorkoutLog>()), unit: .pounds, today: date)
            for study in TrainingStudy.allCases {
                let result = history.result(for: study)
                #expect(result.figure != nil, "\(study.caption) needs matching sample history")
                for presentation in result.availablePresentations {
                    for transpose in result.supportsTranspose ? [false, true] : [false] {
                        let displayed = result.presented(as: presentation, transpose: transpose)
                        #expect(
                            displayed.readingExample?.isEmpty == false,
                            "\(study.caption) needs a reading example for \(presentation), transposed: \(transpose)")
                    }
                }
                let preview = StudyFigureView(study: result, compact: true).frame(width: 158, height: 90)
                let image = try #require(ImageRenderer(content: preview).cgImage)
                // A transparent bitmap can be returned even if none of the chart's marks actually drew.
                let mask = try #require(
                    CGContext(
                        data: nil, width: 40, height: 24, bitsPerComponent: 8, bytesPerRow: 40,
                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
                mask.setFillColor(gray: 1, alpha: 1)
                mask.fill(CGRect(x: 0, y: 0, width: 40, height: 24))
                mask.draw(image, in: CGRect(x: 0, y: 0, width: 40, height: 24))
                let bytes = try #require(mask.data).assumingMemoryBound(to: UInt8.self)
                let ink = UnsafeBufferPointer(start: bytes, count: 40 * 24).filter { $0 < 245 }
                #expect(ink.count > 5, "\(study.caption) needs visible chart marks")
            }
            let year = try #require(ChartRange.yearToDate.interval(today: history.today, calendar: history.calendar))
            let direct = history.sessions.filter { s in
                year.contains(s.date) && s.primary.map(StudyHistory.arms.contains) == true
            }
            let expected = direct.flatMap(\.done).compactMap(\.reps).reduce(0, +)
            guard case .bars(let months) = history.result(for: .repsOverTime).figure else {
                Issue.record("Expected monthly rep bars")
                return
            }
            #expect(expected > 0)
            #expect(months.map(\.value).reduce(0, +) == Double(expected))
        }
    #endif

    @Test("Calendar, exercise, muscle and target controls recompute archived workout data")
    func customizedArchive() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "GMT"))
        func date(_ month: Int, _ day: Int, year: Int = 2026) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
        }
        let entries: [(Date, String, String, String, Int, Int)] = [
            (date(12, 15, year: 2025), StudyHistory.squat, "Back Squat", "Quads", 2450, 5),
            (date(3, 1), StudyHistory.squat, "Back Squat", "Quads", 2100, 5),
            (date(3, 12), StudyHistory.squat, "Back Squat", "Quads", 2050, 5),
            (date(4, 2), StudyHistory.squat, "Back Squat", "Quads", 1850, 5),
            (date(4, 10), StudyHistory.squat, "Back Squat", "Quads", 1950, 10),
            (date(4, 15), StudyHistory.curl, "Cable Curl", "Biceps", 300, 12),
            (date(5, 7), StudyHistory.squat, "Back Squat", "Quads", 2250, 5),
        ]
        let program = UUID()
        let batch = UUID()
        let records = entries.enumerated().map { index, entry in
            var row = HistoryRow(programID: program)
            row.day = index + 1
            row.exerciseNumber = 1
            row.workoutEnded = entry.0
            row.workoutStatus = "Complete"
            row.exerciseKey = entry.1
            row.exerciseName = entry.2
            row.primaryMuscle = entry.3
            row.equipment = "Barbell"
            row.setType = "Working"
            row.setStatus = "Complete"
            row.weightTenthsPounds = entry.4
            row.reps = entry.5
            return HistoryRecord(row, batchID: batch, savedAt: date(6, 1), programStarted: entries[0].0, order: index)
        }
        let history = StudyHistory(
            programs: [], archive: records.map(\.archived), logs: [], unit: .pounds, today: date(4, 30), calendar: calendar)
        var selection = StudyOptions(range: .month)
        selection.muscles = [.quads]
        let monthly = history.result(for: .repsOverTime, options: selection)
        guard case .bars(let days) = monthly.figure else {
            Issue.record("Expected daily rep totals")
            return
        }
        #expect(monthly.xLabel == "Day")
        // March 31 through April 30.
        #expect(days.count == 31)
        #expect(days.map(\.value).reduce(0, +) == 15)
        #expect(days.allSatisfy { $0.group == "Quads" })

        let change = history.result(for: .changes, options: selection)
        guard case .bars(let deltas) = change.figure else {
            Issue.record("Missing comparison")
            return
        }
        // March 31–April 30 compares against March 1–30: 15 reps against 10.
        #expect(change.scope == "Quads · Last month vs the month before")
        #expect(deltas.map(\.value) == [5])

        selection.muscles = [.biceps]
        selection.exerciseKeys = [StudyHistory.curl]
        guard case .bars(let curls) = history.result(for: .repsOverTime, options: selection).figure else {
            Issue.record("Missing filtered curls")
            return
        }
        #expect(curls.map(\.value).reduce(0, +) == 12)

        selection.muscles = []
        selection.exerciseKeys = [StudyHistory.squat]
        selection.range = .all
        guard case .bars(let records) = history.result(for: .records, options: selection).figure else {
            Issue.record("Expected squat records")
            return
        }
        #expect(records.map(\.label) == ["5", "10"])
        #expect(records.map { history.unit.tenthsPounds(from: $0.value) } == [2450, 1950])
    }

    @Test("A range starts exactly at midnight and runs through the last fractional second of today")
    func periodBoundaryPrecision() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "GMT"))
        let end = try #require(calendar.date(from: DateComponents(year: 2026, month: 5, day: 1)))
        let start = try #require(calendar.date(byAdding: .day, value: -7, to: end))
        let program = UUID()
        let batch = UUID()
        let records = [end.addingTimeInterval(-0.25), start.addingTimeInterval(-0.25)].enumerated().map { index, date in
            var row = HistoryRow(programID: program)
            row.day = index + 1
            row.workoutEnded = date
            row.workoutStatus = "Complete"
            row.exerciseName = "Barbell Back Squat"
            row.exerciseKey = StudyHistory.squat
            row.primaryMuscle = "Quads"
            row.equipment = "Barbell"
            row.setType = "Working"
            row.setStatus = "Complete"
            row.reps = 5
            row.weightTenthsPounds = index == 0 ? 1850 : 2050
            return HistoryRecord(row, batchID: batch, savedAt: end, programStarted: end, order: index)
        }
        let history = StudyHistory(programs: [], archive: records.map(\.archived), logs: [], unit: .pounds,
                                   today: end.addingTimeInterval(-0.1), calendar: calendar)
        var options = StudyOptions(range: .week)
        options.exerciseKeys = [StudyHistory.squat]
        guard case .bars(let records) = history.result(for: .records, options: options).figure else {
            Issue.record("Missing the workout late today")
            return
        }
        #expect(records.map { history.unit.tenthsPounds(from: $0.value) } == [1850])
    }

    @Test("Reps-only comparisons preserve the difference between bodyweight and added resistance")
    func repsOnlyVariants() {
        let now = Date.now
        let program = UUID()
        let batch = UUID()
        let equipment = [Equipment.bodyweight, .loadableBodyweight]
        var records: [HistoryRecord] = []
        for (index, equipment) in equipment.enumerated() {
            for set in 1...3 {
                var row = HistoryRow(programID: program)
                row.day = index + 1
                row.workoutEnded = now
                row.workoutStatus = "Complete"
                row.exerciseName = "Pull-up"
                row.exerciseKey = "pull-up-\(index)"
                row.equipment = equipment.displayName
                row.setType = "Working"
                row.setStatus = "Complete"
                row.reps = 8
                row.weightTenthsPounds = index == 0 ? nil : 250
                records.append(HistoryRecord(row, batchID: batch, savedAt: now, programStarted: now, order: index * 3 + set))
            }
        }
        let history = StudyHistory(programs: [], archive: records.map(\.archived), logs: [], unit: .pounds, today: now)
        var options = StudyOptions()
        options.exerciseKeys = ["pull-up-0"]
        let reps = history.result(for: .strength, options: options)
        #expect(reps.figure != nil)
        #expect(reps.yLabel == "Best set reps")
        options.exerciseKeys = ["pull-up-1"]
        #expect(history.result(for: .strength, options: options).figure == nil)
    }

    @Test("Archived sets supply literal reps once and omit unsupported assisting credits")
    func archivedReps() {
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 4, day: 2))!
        let id = UUID()
        var row = HistoryRow(programID: id)
        row.workoutEnded = day
        row.workoutStatus = "Complete"
        row.exerciseName = "Curl"
        row.primaryMuscle = "Biceps"
        row.setType = "Working"
        row.setStatus = "Complete"
        row.reps = 11
        let records = [1, 2].map {
            HistoryRecord(row, batchID: UUID(), savedAt: day.addingTimeInterval(Double($0)), programStarted: day, order: 0)
        }
        let history = StudyHistory(programs: [], archive: records.map(\.archived), logs: [], unit: .pounds, today: day)
        #expect(history.sessions.count == 1)
        #expect(history.sessions.first?.assisting == nil)
        guard case .bars(let bars) = history.result(for: .repsOverTime).figure else {
            Issue.record("Missing archive reps")
            return
        }
        #expect(bars.map(\.value).reduce(0, +) == 11)
    }
}
