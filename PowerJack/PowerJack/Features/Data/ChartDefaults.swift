import Foundation

/// What a chart shows before the lifter picks anything. Charts start on fixed lifts, such as back squat
/// or cable curl. When the lifter never logged those, or not lately, the chart tries the lifts and muscles
/// they do train instead, the ones they look at most first, and shows the first that has data.
///
/// Built once for a history, since it reads every session to rank the lifts and muscles.
struct ChartDefaults {
    /// Lifts or muscles tried for one chart.
    static let tries = 3
    /// Lifts trained within this many days try the chart's own dates before all history.
    static let recentDays = 90

    private struct Subject {
        let key: String
        var loaded = false
        var repsOnly = false
        var recent = 0
        var all = 0
        var last = Date.distantPast
        var score = 0.0
    }

    private let history: StudyHistory
    /// Lifts and muscles, most likely first.
    private let lifts: [Subject]
    private let muscles: [Subject]
    /// Whole lifts' opening loads, counted with the latest date for ties.
    private let openingLoads: [String: [Int: (count: Int, last: Date)]]
    /// The lifts and muscles tried first. Picks change only when these do.
    var leaders: [String] { lifts.prefix(Self.tries + 1).map(\.key) + muscles.prefix(Self.tries).map(\.key) }
    /// Charts built from what only PowerJack logs, which this history has.
    private let appOnly: Set<TrainingStudy>

    init(history: StudyHistory, interest: ChartInterest) {
        self.history = history
        var lifts: [String: Subject] = [:]
        var muscles: [String: Subject] = [:]
        var loads: [String: [Int: (count: Int, last: Date)]] = [:]
        var appOnly: Set<TrainingStudy> = []
        for session in history.sessions where !session.done.isEmpty {
            let recent = history.days(session.date, history.today) < Self.recentDays ? 1 : 0
            func count(_ subject: inout Subject) {
                subject.recent += recent
                subject.all += 1
                subject.last = max(subject.last, session.date)
            }
            var lift = lifts[session.key] ?? Subject(key: session.key)
            count(&lift)
            lift.loaded = lift.loaded || session.loaded
            lift.repsOnly = lift.repsOnly || session.repsOnly
            lifts[session.key] = lift
            if let muscle = session.primary { count(&muscles[muscle.rawValue, default: Subject(key: muscle.rawValue)]) }
            if let load = session.opening?.load {
                loads[session.key, default: [:]][load] = ((loads[session.key]?[load]?.count ?? 0) + 1, session.date)
            }
            if session.targetRIR != nil { appOnly.insert(.effort) }
            if session.planned != nil && session.planned != session.key { appOnly.insert(.substitutions) }
            if session.block != nil { appOnly.insert(.blocks) }
            if session.seconds != nil { appOnly.insert(.duration) }
            if session.done.contains(where: { $0.logged != nil }) { appOnly.insert(.exerciseOrder) }
            if session.sets.contains(where: { $0.target != nil }) { appOnly.formUnion([.skipped, .repeatBench, .squatSuccess]) }
        }
        for key in lifts.keys { lifts[key]?.score = interest.score(lift: key, now: history.today) }
        for key in muscles.keys {
            muscles[key]?.score = Muscle(rawValue: key).map { interest.score(muscle: $0, now: history.today) } ?? 0
        }
        self.lifts = Self.ranked(lifts.values)
        self.muscles = Self.ranked(muscles.values)
        openingLoads = loads
        self.appOnly = appOnly
    }

    /// The plain options when they already show data, or when nothing else does. `plain` is the plain
    /// chart's result when the caller already has it.
    func options(for study: TrainingStudy, plain: StudyResult? = nil) -> StudyOptions {
        guard (plain ?? history.result(for: study)).figure == nil else { return StudyOptions() }
        return candidates(for: study).first { history.result(for: study, options: $0).figure != nil } ?? StudyOptions()
    }

    /// The plain chart over all history, then each likely lift or muscle. A lift trained lately tries the
    /// chart's own dates first. One trained long ago goes straight to all history.
    func candidates(for study: TrainingStudy) -> [StudyOptions] {
        if study.appOnlyEmptyReason != nil && !appOnly.contains(study) { return [] }
        let lifts = self.lifts.filter { study == .pushups ? $0.repsOnly : !study.needsExternalLoad || $0.loaded }
        var subjects: [(options: StudyOptions, last: Date)] = []
        if study == .relationship {
            // Each pair is slow to chart, so try fewer.
            subjects = lifts.dropFirst().prefix(2).map {
                (StudyOptions(exerciseKeys: [lifts[0].key], secondExercise: $0.key), min(lifts[0].last, $0.last))
            }
        } else if study.hasMuscleFocus {
            subjects = muscles.prefix(Self.tries).compactMap { subject in
                Muscle(rawValue: subject.key).map { (StudyOptions(muscles: [$0]), subject.last) }
            }
        } else if study.multipleExercises {
            let top = Array(lifts.prefix(4))
            subjects = top.isEmpty ? [] : [(StudyOptions(exerciseKeys: top.map(\.key)), top.map(\.last).max()!)]
        } else {
            let usesLoad = study.parameters.contains { $0.0 == .load }
            subjects = lifts.prefix(Self.tries).map { lift in
                var options = StudyOptions(exerciseKeys: [lift.key])
                if usesLoad, let load = commonOpeningLoad(of: lift.key) { options.parameters[.load] = load }
                return (options, lift.last)
            }
        }
        let recent = history.calendar.date(byAdding: .day, value: -Self.recentDays, to: history.today) ?? history.today
        // The chart's own lift over all history, unless it was never logged.
        let ownLift = study.defaultLift.map { key in self.lifts.contains { $0.key == key } } ?? true
        return (ownLift ? [StudyOptions(period: .all)] : []) + subjects.flatMap { subject in
            var allHistory = subject.options
            allHistory.period = .all
            return subject.last >= recent ? [subject.options, allHistory] : [allHistory]
        }
    }

    /// The load the lift's first working set used most often, the latest on a tie.
    func commonOpeningLoad(of key: String) -> Int? {
        openingLoads[key]?.max { ($0.value.count, $0.value.last) < ($1.value.count, $1.value.last) }?.key
    }

    /// By interest, then sessions in the last 90 days, then all sessions.
    private static func ranked(_ subjects: some Sequence<Subject>) -> [Subject] {
        subjects.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.recent != b.recent { return a.recent > b.recent }
            if a.all != b.all { return a.all > b.all }
            return a.key < b.key
        }
    }
}

extension TrainingStudy {
    /// The one lift a chart shows by default, if it shows one.
    var defaultLift: String? {
        switch self {
        case .records, .fixedSquat, .milestones, .substitutions, .returnToSquat, .blocks, .goal, .relationship,
            .squatSuccess, .missingEstimates, .tonnage, .effort, .duration:
            StudyHistory.squat
        case .repeatBench, .benchSets, .repMix, .typicalBench, .forecast: StudyHistory.bench
        case .lastCurl, .exerciseOrder: StudyHistory.curl
        case .pushups: "catalog:push-up"
        default: nil
        }
    }
}
