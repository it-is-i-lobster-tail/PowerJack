import Foundation

/// What a chart shows before the lifter picks anything. Charts start on fixed lifts, such as back squat
/// or cable curl. When the lifter never logged those, or not lately, the chart tries the lifts and muscles
/// they do train instead, the ones they look at most first, and shows the first that has data.
enum ChartDefaults {
    /// Lifts or muscles tried for one chart.
    static let tries = 5

    /// The plain options when they already show data, or when nothing else does. `plain` is the plain
    /// chart's result when the caller already has it.
    static func options(for study: TrainingStudy, history: StudyHistory, interest: ChartInterest,
                        plain: StudyResult? = nil) -> StudyOptions {
        guard (plain ?? history.result(for: study)).figure == nil else { return StudyOptions() }
        return candidates(for: study, history: history, interest: interest)
            .first { history.result(for: study, options: $0).figure != nil } ?? StudyOptions()
    }

    /// The plain chart over all history, then each likely lift or muscle over the chart's own dates and all history.
    static func candidates(for study: TrainingStudy, history: StudyHistory, interest: ChartInterest) -> [StudyOptions] {
        let lifts = rankedLifts(for: study, history: history, interest: interest)
        var subjects: [StudyOptions] = []
        if study == .relationship {
            subjects = lifts.dropFirst().prefix(tries - 1).map {
                StudyOptions(exerciseKeys: [lifts[0]], secondExercise: $0)
            }
        } else if study.hasMuscleFocus {
            subjects = rankedMuscles(history: history, interest: interest).prefix(tries).map {
                StudyOptions(muscles: [$0])
            }
        } else if study.multipleExercises {
            subjects = lifts.isEmpty ? [] : [StudyOptions(exerciseKeys: Array(lifts.prefix(4)))]
        } else {
            let usesLoad = study.parameters.contains { $0.0 == .load }
            subjects = lifts.prefix(tries).map { key in
                var options = StudyOptions(exerciseKeys: [key])
                if usesLoad, let load = commonOpeningLoad(of: key, in: history) { options.parameters[.load] = load }
                return options
            }
        }
        let allHistory = subjects.map { subject in
            var options = subject
            options.period = .all
            return options
        }
        return [StudyOptions(period: .all)] + zip(subjects, allHistory).flatMap { [$0, $1] }
    }

    /// Lifts the chart can show, by interest, then sessions in the last 90 days, then all sessions.
    static func rankedLifts(for study: TrainingStudy, history: StudyHistory, interest: ChartInterest) -> [String] {
        var sessions: [String: (recent: Int, all: Int)] = [:]
        var usable: Set<String> = []
        for session in history.sessions where !session.done.isEmpty {
            let fits = study == .pushups ? session.repsOnly : !study.needsExternalLoad || session.loaded
            guard fits else { continue }
            usable.insert(session.key)
            let recent = history.days(session.date, history.today) < 90 ? 1 : 0
            sessions[session.key, default: (0, 0)].recent += recent
            sessions[session.key, default: (0, 0)].all += 1
        }
        return rank(Array(usable), score: { interest.score(lift: $0, now: history.today) },
                    counts: { sessions[$0] ?? (0, 0) })
    }

    /// Muscles with direct work, ranked the same way as lifts.
    static func rankedMuscles(history: StudyHistory, interest: ChartInterest) -> [Muscle] {
        var sessions: [Muscle: (recent: Int, all: Int)] = [:]
        for session in history.sessions where !session.done.isEmpty {
            guard let muscle = session.primary else { continue }
            sessions[muscle, default: (0, 0)].recent += history.days(session.date, history.today) < 90 ? 1 : 0
            sessions[muscle, default: (0, 0)].all += 1
        }
        let ranked = rank(Array(sessions.keys).map(\.rawValue), score: {
            Muscle(rawValue: $0).map { interest.score(muscle: $0, now: history.today) } ?? 0
        }, counts: { Muscle(rawValue: $0).flatMap { sessions[$0] } ?? (0, 0) })
        return ranked.compactMap(Muscle.init(rawValue:))
    }

    /// The load the lift's first working set used most often, the latest on a tie.
    static func commonOpeningLoad(of key: String, in history: StudyHistory) -> Int? {
        var counts: [Int: (count: Int, last: Date)] = [:]
        for session in history.lift(key) {
            guard let load = session.opening?.load else { continue }
            counts[load] = ((counts[load]?.count ?? 0) + 1, session.date)
        }
        return counts.max { ($0.value.count, $0.value.last) < ($1.value.count, $1.value.last) }?.key
    }

    private static func rank(_ keys: [String], score: (String) -> Double,
                             counts: (String) -> (recent: Int, all: Int)) -> [String] {
        keys.map { (key: $0, score: score($0), counts: counts($0)) }
            .sorted { a, b in
                if a.score != b.score { return a.score > b.score }
                if a.counts.recent != b.counts.recent { return a.counts.recent > b.counts.recent }
                if a.counts.all != b.counts.all { return a.counts.all > b.counts.all }
                return a.key < b.key
            }
            .map(\.key)
    }
}
