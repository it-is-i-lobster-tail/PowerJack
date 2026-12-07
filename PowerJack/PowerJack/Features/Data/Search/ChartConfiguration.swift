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
    /// Opens this page instead of the chart, such as a lift's page for its best set.
    var route: DataRoute?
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
    func options(for study: TrainingStudy, saved: StudyOptions, history: StudyHistory) -> [StudyOptions] {
        var options = saved
        options.showsFullSearchTitle = true
        if let range { options.setRange(range, for: study) }
        guard parameters.isEmpty else { return [] }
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
        guard study.multipleExercises else { return [] }
        let eligible = exerciseKeys.filter(canShow)
        guard !eligible.isEmpty else { return [] }
        options.exerciseKeys = eligible
        let name = lifts.map(\.name).formatted(.list(type: .and))
        options.searchFocus = StudySearchFocus(name: name, muscles: [], exercises: eligible)
        return [options]
    }
}

extension TrainingStudy {
    /// Charts built from weight can't show a bodyweight-only lift.
    var needsExternalLoad: Bool { self == .totalLifted }
}
