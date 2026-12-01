import Foundation
import Testing

@testable import PowerJack

/// Ranking with the bundled embedding model. Each question is worded differently from the phrases
/// in `TrainingStudy.searchPhrases`, so these check meaning, not copied text.
@MainActor
struct ChartIndexTests {
    let history = ChartSearchFixture.history()

    private func top(_ question: String, _ count: Int = 3) throws -> [TrainingStudy] {
        let index = try #require(ChartIndex.shared.relevant(for: ChartQuery(question, history: history).intent),
                                 "\(question) has words to rank by")
        return Array(index.prefix(count))
    }

    @Test("The bundled embedding model loads")
    func encoderLoads() {
        #expect(ExerciseTextEncoder.bundled != nil)
    }

    @Test("Lifters' questions find the chart that answers them in the top three", arguments: [
        ("Is my bench going up?", TrainingStudy.strength), ("squat progress", .strength),
        ("Am I getting stronger at deadlifts?", .strength), ("Are my push ups improving?", .strength),
        ("weekly volume for chest", .weeklySets), ("How many sets am I doing for back each week?", .weeklySets),
        ("What muscles have I been neglecting?", .weeklySets), ("total reps last month", .muscleVolume),
        ("Do I mostly do sets of five or sets of ten?", .repRanges), ("Did my rep counts change this month?", .changes),
        ("heaviest squat for 5 reps", .records), ("What's my bench PR?", .records), ("best deadlift ever", .records),
        ("How often do I go to the gym?", .workouts), ("How many workouts did I do this month?", .workouts),
        ("total tonnage", .totalLifted), ("How much weight did I move?", .totalLifted),
        ("Am I using heavier bands?", .bands), ("muscle volume", .muscleVolume), ("total reps", .muscleVolume),
        ("pie chart of sets by muscle", .muscleVolume), ("tonnage by muscle", .muscleVolume),
        ("split by muscle", .muscleVolume),
    ])
    func ranksTheAnsweringChart(question: String, chart: TrainingStudy) throws {
        let ranked = try top(question)
        #expect(ranked.contains(chart), "\(question): \(ranked)")
    }

    @Test("Unambiguous questions rank their chart first")
    func clearWinners() throws {
        for (question, chart) in [("total tonnage", TrainingStudy.totalLifted), ("workouts per week", .workouts),
                                  ("What rep ranges do I train in?", .repRanges), ("What's my bench PR?", .records),
                                  ("muscle volume", .muscleVolume)] {
            #expect(try top(question, 1) == [chart], "\(question)")
        }
    }

    @Test("Text with no lifting meaning finds no charts")
    func unrelated() {
        #expect(ChartIndex.shared.relevant(for: "saxophone wallpaper") == [])
    }

    @Test("A search made only of scope has nothing to rank, so every chart is narrowed instead")
    func scopeOnly() {
        #expect(ChartIndex.shared.relevant(for: ChartQuery("arms October", history: history).intent) == nil)
    }

    @Test("Without the embedding model, shared words still rank charts")
    func lexicalFallback() {
        let index = ChartIndex(encoder: nil)
        #expect(index.relevant(for: "rep ranges")?.first == .repRanges)
        #expect(index.relevant(for: "total weight lifted")?.first == .totalLifted)
    }

    @Test("Ranking a search takes a few milliseconds")
    func latency() {
        let index = ChartIndex.shared
        _ = index.scores(for: "warm up")
        let start = ContinuousClock.now
        for _ in 0..<50 { _ = index.scores(for: "Am I getting stronger on my main lifts this year?") }
        #expect(ContinuousClock.now - start < .milliseconds(500), "under 10 ms per search")
    }
}
