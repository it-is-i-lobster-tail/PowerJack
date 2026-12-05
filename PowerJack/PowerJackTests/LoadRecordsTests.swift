import Foundation
import Testing

@testable import PowerJack

@MainActor
struct LoadRecordsTests {
    @Test("The retired records chart cannot open from its saved ID or appear in search",
          arguments: ["legs", "Dumbbell Romanian Deadlift", "heaviest squat for 5 reps"])
    func retiredRecords(query: String) {
        #expect(TrainingStudy(rawValue: 8) == nil)
        let history = ChartSearchFixture.history()
        let results = ChartSearch.results(for: ChartQuery(query, history: history), history: history,
                                          saved: SavedStudyViews(data: Data()))
        #expect(results.cards.allSatisfy { $0.id.study.rawValue != 8 })
    }
}
