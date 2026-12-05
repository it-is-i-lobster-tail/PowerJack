import Foundation

/// A search to offer before the lifter types: what to search, what it shows, and its symbol.
struct SearchIdea: Hashable {
    let text: String
    let detail: String
    let symbol: String
}

/// Searches to try, built from the lifter's own log so each one finds their data.
enum SearchIdeas {
    static func make(from history: StudyHistory) -> [SearchIdea] {
        let (first, second, muscle) = favorites(in: history)
        return [
            SearchIdea(text: "\(first) progress", detail: "Strength chart", symbol: "chart.line.uptrend.xyaxis"),
            SearchIdea(text: "\(muscle.capitalized) volume last month", detail: "Volume chart", symbol: "chart.bar.fill"),
            SearchIdea(text: "Training overview last month", detail: "Training days, muscles and exercises", symbol: "chart.bar.fill"),
            SearchIdea(text: "Heaviest \(second)", detail: "Top sets", symbol: "trophy"),
            SearchIdea(text: "Sets by exercise", detail: "Rank exercises by working sets", symbol: "chart.bar.xaxis"),
            SearchIdea(text: "\(first) weight vs reps", detail: "Compare the weight and reps of each set", symbol: "chart.dots.scatter"),
        ]
    }

    /// One-tap searches shown as chips under the search field. The detail is read by VoiceOver.
    static func chips(from history: StudyHistory) -> [SearchIdea] {
        let muscle = favorites(in: history).muscle
        return [
            SearchIdea(text: "Strength", detail: "Strength charts", symbol: "chart.line.uptrend.xyaxis"),
            SearchIdea(text: "Volume", detail: "Volume charts", symbol: "chart.bar.fill"),
            SearchIdea(text: muscle.capitalized, detail: "\(muscle.capitalized) charts", symbol: "figure.strengthtraining.traditional"),
            SearchIdea(text: "This Month", detail: "Charts for this month", symbol: "calendar"),
        ]
    }

    /// The two most logged loaded lifts and the most trained muscle, with defaults for an empty log.
    private static func favorites(in history: StudyHistory) -> (first: String, second: String, muscle: String) {
        let trained = history.sessions.filter { !$0.done.isEmpty }
        // Lifts with an external load, most logged first.
        let loaded = Dictionary(grouping: trained.filter(\.loaded), by: \.key)
            .sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }
            .compactMap { $0.value.last?.name }
        let muscle = Dictionary(grouping: trained.compactMap(\.primary), by: { $0 })
            .max { ($0.value.count, $1.key.rawValue) < ($1.value.count, $0.key.rawValue) }?.key
        let first = loaded.first ?? "Bench"
        let second = loaded.dropFirst().first ?? (loaded.isEmpty ? "Squat" : first)
        return (first, second, muscle?.rawValue ?? "chest")
    }
}
