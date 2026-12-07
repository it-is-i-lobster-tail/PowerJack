import Foundation
import Testing
@testable import PowerJack

@MainActor
struct ExactSetFilterTests {
    typealias Fixture = ChartSearchFixture
    let history = Fixture.history()

    private func search(_ text: String, history: StudyHistory) -> ChartSearchResults {
        ChartSearch.results(for: ChartQuery(text, history: history), history: history, saved: SavedStudyViews(data: Data()))
    }

    @Test func exactLoadRankingAndBroaderStandardReferences() throws {
        let results = search("Which exercise had the most reps in one set at 225lb?", history: history)
        let generated = try #require(results.generated)
        #expect(generated.config.settings.setFilter == ExactSetFilter(load: 2250))
        #expect(generated.graph.settings.metric == .maximumReps && generated.graph.settings.axis == .lift)
        #expect(generated.graph.names == [Fixture.squat.name])
        #expect(generated.graph.points.map(\.value) == [5])
        #expect(generated.graph.matchingSets == 3 && generated.graph.matchingWorkouts == 1)
        #expect(results.answer == nil)
        #expect(results.standardScopeNote != nil && results.cards.contains { $0.result.figure != nil })
        let month = search("Total squat reps in October", history: history)
        #expect(month.standardScopeNote?.contains("beyond October 2026") == true)
        #expect(month.standardScopeNote?.contains("exact filter") == false)
        let combined = search("Total squat reps in October at 225 lb", history: history)
        #expect(combined.standardScopeNote?.contains("beyond October 2026") == true)
        #expect(combined.standardScopeNote?.contains("outside the exact filter") == true)
        #expect(combined.generated?.config.settings.setFilter == ExactSetFilter(load: 2250))
    }

    @Test func answerAndGraphApplyBothPredicatesToTheSameSet() throws {
        // The curl is logged at 30 lb for both 10 and 12 reps, on two separate dates.
        let results = search("Total cable curl reps at 30 lb for exactly 12 reps", history: history)
        let result = try #require(results.generated)
        #expect(result.config.settings.setFilter == ExactSetFilter(load: 300, reps: 12))
        #expect(result.graph.measuredValue == 24 && result.graph.matchingSets == 2)
        guard case .table(let table) = results.answer?.result.figure else { Issue.record("Missing scoped scalar"); return }
        #expect(table.rows.first?[2] == "24" && table.rows.first?[3] == "2")

        let empty = search("Total bench reps at 185 lb for 12 reps", history: history)
        #expect(empty.generated?.graph.isEmpty == true)
        #expect(empty.generated?.graph.scopedSetCount == 0)
        guard case .table(let zeros) = empty.answer?.result.figure else { Issue.record("Missing zero"); return }
        #expect(zeros.rows.first?[2] == "0" && zeros.rows.first?[3] == "0")
    }

    @Test func canonicalLoadRoundTripsInKilogramsAndSavedGraphs() throws {
        let query = ChartQuery("total reps at 102.5kg", history: history)
        let exact = try #require(query.exactSetFilter)
        #expect(exact.load == WeightUnit.kilograms.tenthsPounds(from: 102.5))
        #expect(exact.description(unit: .kilograms) == "102.5 kg")
        #expect(query.parameters[.load] == ChartQuery("total reps at 226 lb", history: history).parameters[.load])
        let config = GraphConfig(settings: GraphSettings(metric: .reps, setFilter: exact))
        #expect(CustomGraphStore.scratch(CustomGraphStore.encode(config)).settings.setFilter == exact)
        let legacy = Data(#"{"settings":{"metric":"reps","axis":"date","grouping":"none","style":"bar","filter":"all"},"span":"all"}"#.utf8)
        #expect(try JSONDecoder().decode(GraphConfig.self, from: legacy).settings.setFilter == nil)
    }

    @Test func familiarSetPhrasesPreserveUnitsDatesAndEditableScopeChips() throws {
        let query = ChartQuery("How many squat sets of five at 225?", history: history)
        #expect(query.exactSetFilter == ExactSetFilter(load: 2250, reps: 5))
        let result = search(query.text, history: history)
        #expect(result.generated?.graph.measuredValue == 3)
        let reps = try #require(result.scope.first { $0.label == "5 reps" })
        #expect(ChartQuery(reps.removed, history: history).exactSetFilter == ExactSetFilter(load: 2250))
        for phrase in ["at exactly 225", "at 225 lb exactly", "with a weight of 225 pounds"] {
            let ranked = search("Which exercise had the most reps in one set \(phrase)?", history: history)
            #expect(ranked.generated?.config.settings.setFilter == ExactSetFilter(load: 2250), "\(phrase)")
            #expect(ranked.generated?.graph.measuredValue == 5, "\(phrase)")
        }
        let removed = ChartQuery("Total cable curl reps at 30 lb for exactly 12 reps", history: history)
            .scopeChips(unit: .pounds).first { $0.label == "12 reps" }?.removed
        #expect(removed == "total cable curl reps at 30 lb")

        let metricHistory = Fixture.history(unit: .kilograms)
        #expect(ChartQuery("total reps at 102.5", history: metricHistory).exactSetFilter?.load ==
                WeightUnit.kilograms.tenthsPounds(from: 102.5))
        #expect(ChartQuery("total reps at .5kg", history: history).exactSetFilter?.load ==
                WeightUnit.kilograms.tenthsPounds(from: 0.5))
        let october = ChartQuery("October 5 reps", history: history)
        #expect(october.periods.first?.label == "October 2026")
        #expect(october.exactSetFilter == ExactSetFilter(reps: 5))
        #expect(ChartQuery("sets of twenty five reps", history: history).exactSetFilter == nil)
        #expect(ChartQuery("at 225 stone", history: history).exactSetFilter == nil)
    }

    @Test func unsupportedNumericConditionsNeverProduceAnExactOrGlobalAnswer() {
        let invalid = ["over 225 lb", "at least 225 lb", "at 225 lb or higher", "not at 225 lb", "<225lb",
                       "at 185 lb or 225 lb", "between 185 and 225 lb", "at -225 lb", "for 5.5 reps",
                       "for 3x5", "at 225 lb or 5 reps", "for 5 reps or 10 reps", "for five reps and up", "at -.5kg"]
        for qualifier in invalid {
            let text = "How many bench sets \(qualifier)?"
            #expect(ChartQuery(text, history: history).exactSetFilter == nil, "\(text)")
            let results = search(text, history: history)
            #expect(results.generated == nil && results.answer == nil, "\(text)")
        }
        #expect(ChartQuery("bench 1 rep max", history: history).exactSetFilter?.isEmpty == true)
        #expect(ChartQuery("bench 1 rep max for 1 rep", history: history).exactSetFilter == ExactSetFilter(reps: 1))
    }
}
