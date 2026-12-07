import Foundation
import Testing

@testable import PowerJack

/// Starred charts are kept on this device with their exact choices, and bad data never breaks them.
@MainActor
struct FavoriteChartsTests {
    let bench = StudyOptions(range: .yearToDate, exerciseKeys: [StudyHistory.bench], presentation: .original)

    @Test("Starring saves the chart with its choices, newest first, and starring again removes it")
    func toggle() throws {
        var data = try FavoriteCharts(data: Data()).toggling(.totalLifted, options: bench, name: "Bench max")
        data = try FavoriteCharts(data: data).toggling(.weeklySets, options: StudyOptions(muscles: [.quads]), name: "Quad sets")
        let saved = FavoriteCharts(data: data)
        #expect(saved.charts.map(\.name) == ["Quad sets", "Bench max"])
        #expect(saved.favorite(.totalLifted, options: bench)?.options == bench)
        #expect(saved.favorite(.totalLifted, options: StudyOptions()) == nil, "other choices are another chart")

        let removed = FavoriteCharts(data: try saved.toggling(.totalLifted, options: bench, name: "Bench max"))
        #expect(removed.charts.map(\.name) == ["Quad sets"])
        let id = try #require(removed.charts.first?.id)
        #expect(FavoriteCharts(data: try removed.removing(id)).charts.isEmpty)
    }

    @Test("Every range round-trips")
    func ranges() throws {
        for range in ChartRange.allCases {
            let options = StudyOptions(range: range)
            let data = try FavoriteCharts(data: Data()).toggling(.muscleVolume, options: options, name: "Reps")
            #expect(FavoriteCharts(data: data).charts.first?.options == options)
        }
    }

    @Test("Garbage, another version, or one broken entry never loses the readable favorites", arguments: [
        Data(), Data("not json".utf8), Data("[1, 2]".utf8), Data(#"{"version": 2, "charts": []}"#.utf8),
        Data(#"{"version": 1, "charts": "nope"}"#.utf8),
    ])
    func unreadable(data: Data) {
        #expect(FavoriteCharts(data: data).charts.isEmpty)
    }

    @Test("One unreadable favorite is skipped and the rest stay")
    func oneBrokenEntry() throws {
        let data = try FavoriteCharts(data: Data()).toggling(.totalLifted, options: bench, name: "Bench max")
        var saved = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        saved["charts"] = [["study": 9999, "name": "From a newer app"]] + (saved["charts"] as? [Any] ?? [])
        let mixed = try JSONSerialization.data(withJSONObject: saved)
        #expect(FavoriteCharts(data: mixed).charts.map(\.name) == ["Bench max"])
    }

    @Test("Favorites saved by older versions still open")
    func olderFavorites() throws {
        let old = #"{"version":1,"charts":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","study":\#(TrainingStudy.totalLifted.rawValue),"name":"Leg lifts","options":{"period":{"all":{}},"muscles":[],"exerciseKeys":[],"transpose":false,"presentation":"original","parameters":[]}}]}"#
        let saved = FavoriteCharts(data: Data(old.utf8))
        #expect(saved.charts.map(\.name) == ["Leg lifts"])
        #expect(saved.charts.first?.options.range == .all)
    }

    @Test("A favorite or saved view of the retired Bands chart is dropped and the rest stay")
    func retiredBandsChart() throws {
        let options = #"{"period":{"all":{}},"muscles":[],"exerciseKeys":[],"transpose":false,"presentation":"original","parameters":[]}"#
        let old = #"{"version":1,"charts":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","study":36,"name":"Bands","options":\#(options)},{"id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","study":\#(TrainingStudy.totalLifted.rawValue),"name":"Bench max","options":\#(options)}]}"#
        #expect(TrainingStudy(rawValue: 36) == nil)
        let saved = FavoriteCharts(data: Data(old.utf8))
        #expect(saved.charts.map(\.name) == ["Bench max"])
        let toggled = FavoriteCharts(data: try saved.toggling(.weeklySets, options: bench, name: "Set Volume"))
        #expect(toggled.charts.map(\.name) == ["Set Volume", "Bench max"])

        let views = SavedStudyViews(data: Data(#"{"36":\#(options)}"#.utf8))
        #expect(TrainingStudy.allCases.allSatisfy { !views.has($0) })
        #expect(try views.replacingExercise([StudyHistory.bench], with: "x") == nil)
    }

    @Test("A favorite or saved view of the retired Estimated 1RM chart is dropped and the rest stay")
    func retiredEstimatedMaxChart() throws {
        let options = #"{"period":{"all":{}},"muscles":[],"exerciseKeys":["\#(StudyHistory.bench)"],"transpose":false,"presentation":"original","parameters":[]}"#
        let old = #"{"version":1,"charts":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","study":7,"name":"Bench max","options":\#(options)},{"id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","study":\#(TrainingStudy.weeklySets.rawValue),"name":"Set Volume","options":\#(options)}]}"#
        #expect(TrainingStudy(rawValue: 7) == nil)
        let saved = FavoriteCharts(data: Data(old.utf8))
        #expect(saved.charts.map(\.name) == ["Set Volume"])
        let toggled = FavoriteCharts(data: try saved.toggling(.totalLifted, options: bench, name: "Weight Moved"))
        #expect(toggled.charts.map(\.name) == ["Weight Moved", "Set Volume"])

        let views = SavedStudyViews(data: Data(#"{"7":\#(options),"1":\#(options)}"#.utf8))
        #expect(views.has(.weeklySets))
        #expect(TrainingStudy.allCases.filter { views.has($0) } == [.weeklySets])
    }

    @Test("Search ideas and chips come from the lifter's own log, and each one finds charts")
    func searchIdeas() {
        let history = ChartSearchSampleHistoryTests.history
        let ideas = SearchIdeas.make(from: history)
        #expect(ideas.count == 6)
        #expect(ideas.contains { $0.text == "Training overview last month" })
        #expect(ideas.first?.text == "Barbell Back Squat progress" || ideas.first?.text == "Barbell Bench Press progress", "\(ideas)")
        for idea in (ideas + SearchIdeas.chips(from: history)).map(\.text) {
            let results = ChartSearch.results(for: ChartQuery(idea, history: history), history: history,
                                              saved: SavedStudyViews(data: Data()))
            #expect(results.cards.contains { $0.result.figure != nil }, "\(idea)")
        }
        #expect(SearchIdeas.make(from: ChartSearchFixture.empty).count == ideas.count, "an empty log still has ideas")
    }
}
