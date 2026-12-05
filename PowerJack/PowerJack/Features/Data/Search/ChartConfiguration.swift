import Foundation

struct GalleryCardID: Hashable {
    let study: TrainingStudy
    let exerciseKeys: [String]
    /// A direct answer can use the same chart as a ranked card below it.
    var isAnswer = false
    /// A starred chart opens with its own saved choices.
    var favorite: UUID?
}

/// One tile in the gallery: a chart, configured for the search, with its computed result.
struct GalleryCard: Identifiable {
    let id: GalleryCardID
    let options: StudyOptions
    let result: StudyResult
    var weightMovedMuscle: String?
}

/// Keep a search phrase only while its original selection still describes the chart.
struct StudySearchFocus: Equatable, Codable {
    let name: String
    let muscles: [Muscle]
    let exercises: [String]

    var byExercise: Bool?

    func describes(_ options: StudyOptions) -> Bool {
        Set(muscles) == Set(options.muscles) && Set(exercises) == Set(options.exerciseKeys)
    }
}

extension ChartQuery {
    var hasSingleMuscleSubject: Bool {
        lifts.isEmpty && muscleGroups.count == 1 && muscles.count < Muscle.allCases.count
    }

    /// The search's scope applied to one chart, starting from the chart's saved controls.
    /// Empty when the chart can't show that scope, such as a lift filter on a muscle-credit chart.
    /// A chart about one lift gets one configuration for each matching lift.
    func options(for study: TrainingStudy, saved: StudyOptions, history: StudyHistory) -> [StudyOptions] {
        var options = saved
        options.showsFullSearchTitle = true
        if let range { options.setRange(range, for: study) }
        // No chart takes a number. Load records show every rep count, so a rep count only picks that chart.
        guard parameters.keys.allSatisfy({ study == .records && $0 == .reps }) else { return [] }
        guard hasScope else { return [options] }
        options.searchFocus = nil
        options.muscles = []
        options.exerciseKeys = []
        options.secondExercise = nil

        if lifts.isEmpty, study.hasMuscleFocus {
            options.muscles = muscles
            options.searchFocus = StudySearchFocus(name: muscleGroups.map(\.name).formatted(.list(type: .and)),
                                                   muscles: muscles, exercises: [])
            if hasSingleMuscleSubject, [.muscleVolume, .weeklySets, .totalLifted].contains(study) {
                options.setRange(range ?? .threeMonths, for: study)
                if study != .totalLifted { options.searchFocus?.byExercise = true }
            }
            return [options]
        }
        func canShow(_ key: String) -> Bool {
            guard let session = history.sessions.first(where: { $0.key == key }) else { return true }
            return study.needsExternalLoad ? session.loaded : true
        }
        // A muscle search on a one-lift chart uses that muscle's most-logged lift.
        let keys = lifts.isEmpty ? Array(mostLoggedLift(for: muscles, in: history).prefix(1)) : exerciseKeys
        let eligible = keys.filter(canShow)
        // Muscle credits come from the log, which can't say which exercise earned them.
        guard !eligible.isEmpty, study != .weeklySets, study != .workouts else { return [] }

        if study.multipleExercises {
            options.exerciseKeys = eligible
            options.muscles = lifts.isEmpty ? muscles : []
            let name = (lifts.isEmpty ? muscleGroups.map(\.name) : lifts.map(\.name)).formatted(.list(type: .and))
            options.searchFocus = StudySearchFocus(name: name, muscles: options.muscles, exercises: eligible)
            return [options]
        }
        // One card for each lift named, on its most trained lift: "squat" is one card, "bench and squat" two.
        let named = lifts.isEmpty ? Array(eligible.prefix(1)) : lifts.compactMap { $0.exerciseKeys.first(where: canShow) }.uniqued()
        return named.map { key in
            var variant = options
            variant.exerciseKeys = [key]
            return variant
        }
    }

    private func mostLoggedLift(for muscles: [Muscle], in history: StudyHistory) -> [String] {
        let sessions = history.sessions.filter { $0.primary.map(muscles.contains) == true && !$0.done.isEmpty }
        let counts = Dictionary(grouping: sessions, by: \.key).mapValues(\.count)
        return counts.keys.sorted { (counts[$0] ?? 0, $1) > (counts[$1] ?? 0, $0) }
    }
}

extension TrainingStudy {
    /// Charts built from weight can't show a bodyweight-only lift.
    var needsExternalLoad: Bool { self == .records || self == .totalLifted }
}
