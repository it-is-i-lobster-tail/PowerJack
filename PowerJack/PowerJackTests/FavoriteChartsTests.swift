import Foundation
import Testing

@testable import PowerJack

/// Starred charts are kept on this device with their exact choices, and bad data never breaks them.
@MainActor
struct FavoriteChartsTests {
    let bench = StudyOptions(range: .yearToDate, exerciseKeys: [StudyHistory.bench], presentation: .original)

    @Test("Starring saves the chart with its choices, newest first, and starring again removes it")
    func toggle() throws {
        var data = try FavoriteCharts(data: Data()).toggling(.strength, options: bench, name: "Bench max")
        data = try FavoriteCharts(data: data).toggling(.weeklySets, options: StudyOptions(muscles: [.quads]), name: "Quad sets")
        let saved = FavoriteCharts(data: data)
        #expect(saved.charts.map(\.name) == ["Quad sets", "Bench max"])
        #expect(saved.favorite(.strength, options: bench)?.options == bench)
        #expect(saved.favorite(.strength, options: StudyOptions()) == nil, "other choices are another chart")

        let removed = FavoriteCharts(data: try saved.toggling(.strength, options: bench, name: "Bench max"))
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
        let data = try FavoriteCharts(data: Data()).toggling(.strength, options: bench, name: "Bench max")
        var saved = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        saved["charts"] = [["study": 9999, "name": "From a newer app"]] + (saved["charts"] as? [Any] ?? [])
        let mixed = try JSONSerialization.data(withJSONObject: saved)
        #expect(FavoriteCharts(data: mixed).charts.map(\.name) == ["Bench max"])
    }

    @Test("One graph of a several-graph page is narrowed to its lift and keeps the page's other choices")
    func narrowedGraph() throws {
        let page = StudyOptions(range: .yearToDate, muscles: [.quads], presentation: .scatter,
                                searchFocus: StudySearchFocus(name: "legs", muscles: [.quads], exercises: []))
        let graph = page.narrowed(to: StudyHistory.squat)
        #expect(graph.exerciseKeys == [StudyHistory.squat])
        #expect(graph.muscles.isEmpty && graph.searchFocus == nil)
        #expect(graph.range == page.range && graph.presentation == page.presentation)

        let history = ChartSearchSampleHistoryTests.history
        let legs = history.result(for: .strength)
        guard case .liftPanels(let panels) = legs.figure else { Issue.record("legs show one graph per lift"); return }
        #expect(panels.count > 1)
        #expect(legs.graphKeys.count == panels.count)
        let key = try #require(legs.graphKeys.first)
        let single = history.result(for: .strength, options: StudyOptions().narrowed(to: key))
        guard case .liftPanels(let only) = single.figure else { Issue.record("still a lift graph"); return }
        #expect(only.count == 1 && only.first?.exerciseKey == key)
        #expect(only.first?.points == panels.first?.points, "the graph shows the same sessions on its own")
    }

    @Test("Starring one graph saves it as its own favorite, apart from the whole page, and shows in Favorites")
    func graphToggle() throws {
        let history = ChartSearchSampleHistoryTests.history
        let page = StudyOptions(range: .all)
        let keys = history.result(for: .strength, options: page).graphKeys
        let key = try #require(keys.first)

        let data = try FavoriteCharts(data: Data())
            .toggling(.strength, options: page.narrowed(to: key), name: "Barbell Back Squat · Estimated max (lb)")
        let saved = FavoriteCharts(data: data)
        #expect(saved.starredGraphs(.strength, options: page, keys: keys) == [key])
        #expect(saved.favorite(.strength, options: page) == nil, "the whole page is not starred")
        #expect(saved.charts.first?.name == "Barbell Back Squat · Estimated max (lb)")

        let cards = saved.cards { history.result(for: $0, options: $1) }
        let card = try #require(cards.first)
        #expect(cards.count == 1 && card.id.study == .strength && card.id.exerciseKeys == [key])
        #expect(card.id.favorite == saved.charts.first?.id)
        guard case .liftPanels(let only) = card.result.figure else { Issue.record("opens as a lift graph"); return }
        #expect(only.count == 1, "it opens as a single-graph page")

        let removed = FavoriteCharts(data: try saved.toggling(.strength, options: page.narrowed(to: key), name: ""))
        #expect(removed.starredGraphs(.strength, options: page, keys: keys).isEmpty)
    }

    @Test("Favorites saved before single graphs still open")
    func olderFavorites() throws {
        let old = #"{"version":1,"charts":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","study":\#(TrainingStudy.strength.rawValue),"name":"Leg lifts","options":{"period":{"all":{}},"muscles":[],"exerciseKeys":[],"transpose":false,"presentation":"original","parameters":[]}}]}"#
        let saved = FavoriteCharts(data: Data(old.utf8))
        #expect(saved.charts.map(\.name) == ["Leg lifts"])
        #expect(saved.charts.first?.options.range == .all)
    }

    @Test("A favorite or saved view of the retired Bands chart is dropped and the rest stay")
    func retiredBandsChart() throws {
        let options = #"{"period":{"all":{}},"muscles":[],"exerciseKeys":[],"transpose":false,"presentation":"original","parameters":[]}"#
        let old = #"{"version":1,"charts":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","study":36,"name":"Bands","options":\#(options)},{"id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","study":\#(TrainingStudy.strength.rawValue),"name":"Bench max","options":\#(options)}]}"#
        #expect(TrainingStudy(rawValue: 36) == nil)
        let saved = FavoriteCharts(data: Data(old.utf8))
        #expect(saved.charts.map(\.name) == ["Bench max"])
        let toggled = FavoriteCharts(data: try saved.toggling(.weeklySets, options: bench, name: "Set Volume"))
        #expect(toggled.charts.map(\.name) == ["Set Volume", "Bench max"])

        let views = SavedStudyViews(data: Data(#"{"36":\#(options)}"#.utf8))
        #expect(TrainingStudy.allCases.allSatisfy { !views.has($0) })
        #expect(try views.replacingExercise([StudyHistory.bench], with: "x") == nil)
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
