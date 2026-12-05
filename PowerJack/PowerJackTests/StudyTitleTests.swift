import Foundation
import Testing

@testable import PowerJack

@MainActor
struct StudyTitleTests {
    private func history(unit: WeightUnit = .pounds) -> StudyHistory {
        StudyHistory(programs: [], archive: [], logs: [], unit: unit)
    }

    @Test("The gallery has 7 charts with short plain names")
    func genericNames() {
        let names = TrainingStudy.allCases.map(\.genericName)
        #expect(names == ["Estimated 1RM", "Set Volume", "Reps by Muscle", "Workout Time", "Weight Moved", "Changes",
                          "Muscle Volume"])
        for id in TrainingStudy.allCases {
            #expect(!id.explanation.isEmpty && id.explanation.hasSuffix("."))
            let history = history()
            var options = StudyOptions(transpose: true, presentation: .scatter)
            #expect(history.result(for: id, options: options).galleryCaption == id.genericName)
            options.range = .week
            let customized = history.result(for: id, options: options)
            #expect(customized.galleryCaption != id.genericName)
            #expect(customized.galleryAccessibilityLabel == customized.displayTitle)
            options = StudyOptions()
            let reset = history.result(for: id, options: options)
            #expect(reset.galleryCaption == id.genericName && reset.galleryAccessibilityLabel == id.genericName)
        }
    }

    @Test("Each chart names a range other than its default, even with no history", arguments: TrainingStudy.allCases)
    func ranges(_ id: TrainingStudy) {
        let history = history()
        let original = history.result(for: id)
        #expect(original.displayTitle == id.caption)
        #expect(history.result(for: id, options: .init(range: id.defaultRange)).displayTitle == id.caption)
        var labels: Set<String> = []
        var captions: Set<String> = []
        let others = id.ranges.filter { $0 != id.defaultRange }
        for range in others {
            let source = history.result(for: id, options: .init(range: range))
            #expect(source.displayTitle.localizedCaseInsensitiveContains(range.label))
            #expect((1...8).contains(source.galleryCaption.split(whereSeparator: \.isWhitespace).count))
            labels.insert(source.displayTitle)
            captions.insert(source.galleryCaption)
            #expect(source.presented(as: .table, transpose: true).title == source.title)
        }
        #expect(labels.count == others.count)
        #expect(captions.count == others.count)
    }

    @Test("Muscles and exercises are named together when both filters apply", arguments: TrainingStudy.allCases)
    func focus(_ id: TrainingStudy) {
        var options = StudyOptions(range: .week)
        options.exerciseKeys = ["catalog:single-arm-dumbbell-row"]
        if id.hasMuscleFocus { options.muscles = [.quads] }
        let history = history()
        let result = history.result(for: id, options: options)
        let title = result.displayTitle.lowercased()
        #expect(title.contains("single arm dumbbell row"))
        if id.hasMuscleFocus { #expect(title.contains("quads")) }
        #expect(result.galleryCaption.localizedCaseInsensitiveContains("last week"))
        #expect((1...8).contains(result.galleryCaption.split(whereSeparator: \.isWhitespace).count))
        #expect(result.displayTitle != history.result(for: id, options: .init(range: options.range)).displayTitle)
    }

    @Test("Muscle Volume names its dates and distinct muscle selections")
    func muscleVolumeTitles() {
        var options = StudyOptions(range: .month, muscles: [.quads])
        let history = history()
        let month = history.result(for: .muscleVolume, options: options)
        #expect(month.displayTitle == "Muscle Volume for Quads · Last Month")
        #expect(month.galleryCaption.lowercased().contains("quads"))
        options.muscles = [.quads, .glutes]
        let legs = history.result(for: .muscleVolume, options: options)
        options.muscles = [.biceps, .triceps]
        let arms = history.result(for: .muscleVolume, options: options)
        #expect(legs.galleryCaption != arms.galleryCaption)
        #expect(arms.displayTitle.contains("Biceps") && arms.displayTitle.contains("Triceps"))
        options.range = .all
        #expect(history.result(for: .muscleVolume, options: options).displayTitle.hasPrefix("Muscle Volume"))
    }

    @Test("Saved views survive reopening independently, including their full control selection")
    func savedControls() throws {
        let comparison = StudyOptions(
            range: .threeMonths, exerciseKeys: [StudyHistory.squat], secondExercise: StudyHistory.bench,
            presentation: .scatter)
        let reps = StudyOptions(
            range: .week, muscles: [.quads, .glutes],
            exerciseKeys: [StudyHistory.squat], transpose: true, presentation: .line)
        let record = StudyOptions(exerciseKeys: [StudyHistory.bench], presentation: .bar)
        // The earlier gallery stored the same chart IDs and options in a single JSON dictionary.
        let previouslySaved = try JSONEncoder().encode(["25": comparison])
        var data = try SavedStudyViews(data: previouslySaved).saving(reps, for: .muscleVolume)
        data = try SavedStudyViews(data: data).saving(record, for: .weeklySets)
        let restored = SavedStudyViews(data: data)
        #expect(restored[.muscleVolume] == reps)
        #expect(restored[.weeklySets] == record)
        #expect(restored[.workouts] == StudyOptions())
        let reset = SavedStudyViews(data: try restored.saving(StudyOptions(), for: .muscleVolume))
        #expect(reset[.weeklySets] == record)
        #expect(reset[.muscleVolume] == StudyOptions())
    }

    @Test("A chart saved by another version cannot erase a different card’s settings")
    func preservesUnrecognizedChart() throws {
        let incompatible = Data(#"{"2":{"period":{"futureRange":{}}},"5":false}"#.utf8)
        let chart = StudyOptions(range: .week)
        let data = try SavedStudyViews(data: incompatible).saving(chart, for: .weeklySets)
        let reopened = SavedStudyViews(data: data)
        #expect(reopened[.weeklySets] == chart)
        #expect(reopened[.muscleVolume] == StudyOptions())
        #expect(reopened[.repRanges] == StudyOptions())
        let entries = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(entries["2"] != nil && entries["5"] != nil)
    }

    @Test("A date range with no records keeps remembered chart and axis choices")
    func emptyViewRetainsDisplay() {
        let options = StudyOptions(range: .week, presentation: .line)
        let source = history().result(for: .strength, options: options)
        #expect(source.availablePresentations.contains(.line))
        let view = source.presented(as: options.presentation, transpose: options.transpose)
        #expect(view.figure == nil && view.presentation == .line)
        for id in TrainingStudy.allCases {
            let source = history().result(for: id)
            for choice in source.availablePresentations {
                let empty = source.presented(as: choice, transpose: false)
                #expect(empty.figure == nil && empty.presentation == choice)
            }
        }
    }
}
