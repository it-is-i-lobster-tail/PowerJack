import Foundation

/// Ranks the gallery's charts by meaning, with the bundled sentence-embedding model.
///
/// Each chart is described by a few questions a lifter might ask. A search scores each chart by
/// its closest question, plus a small bonus for shared words, so rare words such as "tonnage" or
/// "RIR" count even when the model has a weak sense of them. To teach search a new phrasing,
/// add it to `searchPhrases`. Phrases never name a lift: lifts are scope, not intent.
struct ChartIndex {
    static let shared = ChartIndex(encoder: .bundled)

    /// Words that describe a measure, so search never reads them as part of a lift name.
    static let vocabulary: Set<String> = Set(TrainingStudy.allCases.flatMap { study in
        study.searchPhrases.flatMap(terms)
    }).union(synonyms.keys)

    private let encoder: ExerciseTextEncoder?
    private let vectors: [TrainingStudy: [[Float]]]
    private let chartTerms: [TrainingStudy: Set<String>]
    private let weights: [String: Float]

    init(encoder: ExerciseTextEncoder?) {
        self.encoder = encoder
        vectors = Dictionary(uniqueKeysWithValues: TrainingStudy.allCases.map { study in
            (study, encoder.map { encoder in study.searchPhrases.map(encoder.vector) } ?? [])
        })
        chartTerms = Dictionary(uniqueKeysWithValues: TrainingStudy.allCases.map { study in
            (study, Set(study.searchPhrases.flatMap(Self.terms)))
        })
        var counts: [String: Int] = [:]
        for terms in chartTerms.values {
            for term in terms { counts[term, default: 0] += 1 }
        }
        let charts = Float(TrainingStudy.allCases.count)
        weights = counts.mapValues { log(1 + charts / Float($0)) }
    }

    /// Every chart with its score, best first. An empty intent scores nothing.
    func scores(for intent: String) -> [(study: TrainingStudy, score: Float)] {
        let terms = Set(Self.terms(intent))
        guard !terms.isEmpty else { return [] }
        let query = encoder?.vector(for: intent) ?? []
        // Words no chart uses still count against a match, so "saxophone volume" ranks below "volume".
        let rarest = log(1 + Float(TrainingStudy.allCases.count))
        let total = terms.reduce(0) { $0 + (weights[$1] ?? rarest) }
        return TrainingStudy.allCases.map { study in
            let meaning = vectors[study]?.map { ExerciseTextEncoder.similarity(query, $0) }.max() ?? 0
            let shared = terms.intersection(chartTerms[study] ?? []).reduce(0) { $0 + (weights[$1] ?? 0) }
            return (study, meaning + 0.4 * shared / (1 + total))
        }
        .sorted { $0.score == $1.score ? $0.study.rawValue < $1.study.rawValue : $0.score > $1.score }
    }

    /// The top three charts, plus any others close to the best match, best first. Nil when the
    /// intent has no words to rank by, as in "arms October". Empty when nothing is close.
    /// `include` limits the ranking to charts that can show the search, so a push-up search
    /// ranks the bodyweight charts instead of losing its best matches to load-based ones.
    func relevant(for intent: String, limit: Int = 6,
                  where include: (TrainingStudy) -> Bool = { _ in true }) -> [TrainingStudy]? {
        guard !Self.terms(intent).isEmpty else { return nil }
        let scored = scores(for: intent).filter { include($0.study) }
        guard let best = scored.first?.score else { return [] }
        // Without the embedding model, scores come from shared words alone and run lower.
        guard best >= (encoder == nil ? 0.1 : Self.minimumScore) else { return [] }
        return scored.enumerated()
            .prefix { $0.offset < 3 || $0.element.score >= best - Self.margin }
            .prefix(limit).map(\.element.study)
    }

    static let minimumScore: Float = 0.3
    static let margin: Float = 0.2

    private static func terms(_ text: String) -> [String] {
        SearchWords.tokens(text).map(SearchWords.singular).filter { !SearchWords.stopWords.contains($0) }
            .map { synonyms[$0] ?? $0 }
    }

    /// Words lifters use for the same measure count as one word.
    private static let synonyms = ["pb": "pr", "record": "pr", "best": "pr", "1rm": "e1rm", "orm": "e1rm"]
}

extension TrainingStudy {
    /// Questions this chart answers, in a lifter's words. The first one also describes the chart to the language model.
    var searchPhrases: [String] {
        switch self {
        case .strength:
            ["Am I getting stronger?", "estimated one rep max trend", "is this lift improving",
             "strength progress over time", "e1rm 1rm estimated max", "are my bodyweight exercises improving",
             "bodyweight reps over time"]
        case .weeklySets:
            ["How many sets did each muscle get each week?", "weekly sets per muscle group", "set volume",
             "weekly training volume by muscle", "am I doing enough volume for this muscle",
             "which muscles am I neglecting", "sets by muscle", "sets per muscle group"]
        case .records:
            ["What is my heaviest set for this many reps?", "personal records by rep count", "my best lift ever",
             "PRs", "most weight I have lifted", "lifetime records"]
        case .repRanges:
            ["What rep ranges do I train in?", "sets by rep range", "do I train heavy or with high reps",
             "rep range distribution", "how many reps per set do I usually do"]
        case .workouts:
            ["How many workouts do I do each week?", "workouts per week", "how often do I train",
             "training frequency and consistency", "how many times did I go to the gym", "workout history",
             "workout time", "how long are my workouts", "time per exercise", "where does my workout time go"]
        case .totalLifted:
            ["How much weight did I lift in total?", "total weight lifted", "tonnage", "volume load",
             "weight times reps added up", "pounds moved", "weight moved", "tonnage by muscle"]
        case .changes:
            ["Which exercises gained or lost reps?", "change in reps between two periods", "did my reps go up or down"]
        case .muscleVolume:
            ["How is my training split between muscles?", "muscle volume", "volume", "pie chart split by muscle",
             "total reps by muscle", "rep count per muscle",
             "which muscle gets the most work"]
        }
    }
}
