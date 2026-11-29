//
//  TemplateRules.swift
//  PowerJack
//
//  The guardrails every Build for Me template passes (G1-G12). Each rule is a pure function of the
//  plan, the request and the candidates, returning what it found wrong. The builder and its repair
//  rely on these alone, never on the model following them.
//

import Foundation

struct TemplateViolation: Hashable, Sendable, CustomStringConvertible {
    enum Rule: Int, Hashable, Sendable {
        case g1 = 1, g2, g3, g4, g5, g6, g7, g8, g9, g10, g11
        case g13 = 13
    }

    let rule: Rule
    /// The day it's on, as an index, when it's about one day.
    var day: Int? = nil
    var muscle: Muscle? = nil
    var exerciseID: String? = nil
    var pattern: PowerJackPattern? = nil
    let detail: String
    /// How far off a counted rule is, so a repair that gets closer counts as better.
    var amount: Double = 0
    /// True when taking something out fixes it, false when something has to go in.
    var tooMuch = false

    var description: String {
        "G\(rule.rawValue)\(day.map { " day \($0 + 1)" } ?? ""): \(detail)"
    }
}

struct TemplateRules: Sendable {
    static let minimumExercises = 3
    static let maximumExercises = 8
    static let maximumHighFatigue = 2
    static let maximumWeeklyDirect = 6
    // G3's estimate. Three sets, as the engines start at 2 and add more, so the day still fits weeks in.
    static let estimateSets = 3
    static let workSeconds = 40
    static let setupSeconds = 60
    static let warmupSeconds = 300
    /// G6 asks less of sessions this short.
    static let shortSessionMinutes = 45
    static let majorMuscles: [Muscle] = [.chest, .back, .shoulders, .quads, .hamstrings, .glutes]
    static let bigThree: Set<String> = [StrengthLifts.squatID, StrengthLifts.benchID, StrengthLifts.deadliftID]
    static let powerJackPatterns: [PowerJackPattern] = [.squat, .hinge, .horizontalPush, .verticalPush]

    let request: TemplateRequest
    let candidates: BuilderCandidates
    /// The days the builder may change, by index. Fill the Rest pins the lifter's own days: their
    /// exercises count toward the weekly totals, but a rule never reports a problem on them, nor a
    /// weekly one the built days have no room left to fix.
    let editable: [Bool]
    /// The pinned days' exercises, which needn't be candidates.
    let pinnedExercises: [String: BuilderExercise]
    /// Days planned as full body, by index, which G13 holds to the main muscles.
    let fullBodyDays: Set<Int>

    /// - Parameter fullBodyDays: Days planned as full body. Nil for the standard split's.
    init(request: TemplateRequest, candidates: BuilderCandidates, editable: [Bool]? = nil,
         pinnedExercises: [String: BuilderExercise] = [:], fullBodyDays: Set<Int>? = nil) {
        self.request = request
        self.candidates = candidates
        self.editable = editable ?? Array(repeating: true, count: request.workoutsPerWeek)
        self.pinnedExercises = pinnedExercises
        self.fullBodyDays = fullBodyDays ?? Self.fullBodyDays(in: TemplateSplit.days(for: request.workoutsPerWeek).map { $0.slots.map(\.muscle) })
    }

    /// The session length's cap on a day's exercises: 5 at 45 minutes, up to 8 at 90.
    static func maximumExercises(forMinutes minutes: Int) -> Int {
        min(maximumExercises, max(minimumExercises, minutes / 15 + 2))
    }

    /// Most exercises a day may hold for this session length.
    var maximumPerDay: Int { Self.maximumExercises(forMinutes: request.sessionMinutes) }

    /// What a full-body day trains at least: chest, back, quads, and hamstrings or glutes.
    static let fullBodyGroups: [[Muscle]] = [[.chest], [.back], [.quads], [.hamstrings, .glutes]]

    /// The days whose muscles cover every full-body group.
    static func fullBodyDays(in split: [[Muscle]]) -> Set<Int> {
        Set(split.indices.filter { day in fullBodyGroups.allSatisfy { !Set($0).isDisjoint(with: split[day]) } })
    }

    /// A lift a trim or swap never takes from its day: a Strength day's opener or the squat, bench
    /// press or deadlift, which the engine makes priority lifts, or a PowerJack pattern's main lift:
    /// the week's first of it, or the day's first without the week. (A PowerJack day reopens with
    /// another main-lift pattern when its opener goes.)
    func isMainLift(_ exercise: BuilderExercise, in day: [BuilderExercise], week: Week? = nil) -> Bool {
        switch request.type {
        case .hypertrophy: false
        case .strength: day.first?.id == exercise.id || Self.bigThree.contains(exercise.id)
        case .powerJack:
            exercise.powerJackMainPattern.map { pattern in
                (week.map { mainLift(for: pattern, in: $0) } ?? day.first { $0.powerJackMainPattern == pattern })?.id == exercise.id
            } == true
        }
    }

    /// True when some days are the lifter's own.
    var isFilling: Bool { editable.contains(false) }

    func isEditable(_ day: Int) -> Bool { !editable.indices.contains(day) || editable[day] }

    /// The plan's exercises, counted once for the rules that read the whole week.
    struct Week {
        let plan: TemplatePlan
        let days: [[BuilderExercise]]
        /// 1 for each exercise a muscle leads, half for each it assists.
        let exposures: [Muscle: Double]
        /// Exercises each muscle leads.
        let direct: [Muscle: Int]
        let placement: Placement

        init(_ plan: TemplatePlan, rules: TemplateRules) {
            self.plan = plan
            let days = plan.days.map { rules.resolve($0) }
            self.days = days
            var exposures: [Muscle: Double] = [:]
            var direct: [Muscle: Int] = [:]
            for exercise in days.joined() {
                exposures[exercise.primary, default: 0] += 1
                direct[exercise.primary, default: 0] += 1
                for muscle in exercise.secondaries { exposures[muscle, default: 0] += 0.5 }
            }
            self.exposures = exposures
            self.direct = direct
            placement = Placement(days, direct: direct, rules: rules)
        }
    }

    func violations(_ plan: TemplatePlan) -> [TemplateViolation] {
        let week = resolve(plan)
        return g1(plan) + g2(plan) + g3(plan) + g4(plan, week) + g5(week) + g6(plan, week)
            + g7(week) + g8(week) + g9(plan) + g10(week) + g11(week) + g13(week)
    }

    // MARK: - What can be picked

    /// G1. Only candidates.
    func g1(_ plan: TemplatePlan) -> [TemplateViolation] {
        plan.days.enumerated().filter { isEditable($0.offset) }.flatMap { index, day in
            day.exerciseIDs.filter { !candidates.contains($0) }.map {
                TemplateViolation(rule: .g1, day: index, exerciseID: $0, detail: "\($0) isn't a candidate", tooMuch: true)
            }
        }
    }

    /// G2. No exercise twice in a day, nor on back-to-back days unless it's a Strength or PowerJack main lift.
    func g2(_ plan: TemplatePlan) -> [TemplateViolation] {
        var found: [TemplateViolation] = []
        for (index, day) in plan.days.enumerated() {
            var seen = Set<String>()
            for id in day.exerciseIDs where !seen.insert(id).inserted && isEditable(index) {
                found.append(TemplateViolation(rule: .g2, day: index, exerciseID: id, detail: "\(id) twice in one day", tooMuch: true))
            }
            // Back-to-back is on the day the builder can change, and two pinned days are the lifter's.
            guard index > 0, let editableDay = [index, index - 1].first(where: isEditable) else { continue }
            let yesterday = Set(plan.days[index - 1].exerciseIDs)
            for id in Set(day.exerciseIDs).intersection(yesterday).sorted() where !(lookup(id).map(canRepeatDaily) ?? false) {
                found.append(TemplateViolation(rule: .g2, day: editableDay, exerciseID: id, detail: "\(id) on back-to-back days", tooMuch: true))
            }
        }
        return found
    }

    // MARK: - How much fits

    /// G3. The day's time estimate fits the session. A day at G4's minimum always passes.
    func g3(_ plan: TemplatePlan) -> [TemplateViolation] {
        plan.days.enumerated().compactMap { index, day in
            let over = seconds(day) - request.sessionSeconds
            guard isEditable(index), over > 0, day.exerciseIDs.count > Self.minimumExercises else { return nil }
            return TemplateViolation(rule: .g3, day: index, detail: "\(over / 60 + 1) min over", amount: Double(over) / 60, tooMuch: true)
        }
    }

    /// G4. One day per workout, 3 exercises each up to the session length's cap (5 at 45 minutes,
    /// 8 at 90), at most 2 High fatigue.
    func g4(_ plan: TemplatePlan, _ week: Week) -> [TemplateViolation] {
        var found: [TemplateViolation] = []
        if plan.days.count != request.workoutsPerWeek {
            found.append(TemplateViolation(rule: .g4, detail: "\(plan.days.count) days for \(request.workoutsPerWeek) workouts",
                                           amount: Double(abs(plan.days.count - request.workoutsPerWeek))))
        }
        for (index, day) in plan.days.enumerated() where isEditable(index) {
            let count = day.exerciseIDs.count
            // With pinned days, a short day counts only while something more still fits on it.
            let tooFew = count < Self.minimumExercises && canStillAdd({ _ in true }, onDays: [index], in: week)
            if tooFew || count > maximumPerDay {
                found.append(TemplateViolation(
                    rule: .g4, day: index,
                    detail: tooFew ? "\(count) exercises, at least \(Self.minimumExercises)" : "\(count) exercises, at most \(maximumPerDay)",
                    amount: Double(tooFew ? Self.minimumExercises - count : count - maximumPerDay),
                    tooMuch: !tooFew
                ))
            }
            let high = week.placement.high[index]
            if high > Self.maximumHighFatigue {
                found.append(TemplateViolation(rule: .g4, day: index, detail: "\(high) High fatigue lifts",
                                               amount: Double(high - Self.maximumHighFatigue), tooMuch: true))
            }
        }
        return found
    }

    // MARK: - Weekly balance

    /// G5. Chest, back, shoulders, quads, hamstrings and glutes twice a week with 3+ days, once with 2.
    /// A muscle with no candidate can't be trained, so it's left out, and so is one with no room left
    /// for it on any day under the session's cap.
    func g5(_ week: Week) -> [TemplateViolation] {
        return Self.majorMuscles.compactMap { muscle in
            let exposure = exposure(of: muscle, in: week)
            guard exposure < weeklyExposureNeeded, hasCandidate(for: muscle),
                  fits({ $0.primary == muscle }, in: week) else { return nil }
            let needed = weeklyExposureNeeded
            return TemplateViolation(rule: .g5, muscle: muscle, detail: "\(muscle.rawValue) under \(Int(needed))x a week",
                                     amount: needed - exposure)
        }
    }

    /// G5's exposures for each big muscle.
    var weeklyExposureNeeded: Double { request.workoutsPerWeek >= 3 ? 2 : 1 }

    /// G6. Each focus muscle gets at least one more exercise a week than the average non-focus muscle,
    /// unless no more of it can go anywhere, and isn't last on its day while its tier has other work.
    /// Only direct exercises count here: abs and forearms get half of nearly every squat and row, which
    /// would put the average out of reach. 45-minute sessions can't fit the extra beside G5's coverage,
    /// so there it's at least the average in whole exercises.
    func g6(_ plan: TemplatePlan, _ week: Week) -> [TemplateViolation] {
        let others = Muscle.allCases.filter { !request.focus.contains($0) && hasCandidate(for: $0) }
        let total = others.reduce(0) { $0 + week.direct[$1, default: 0] }
        let average = others.isEmpty ? 0 : Double(total) / Double(others.count)
        let needed = request.sessionMinutes > Self.shortSessionMinutes ? average + 1 : average.rounded(.down)
        var found: [TemplateViolation] = request.focus.compactMap { muscle in
            let count = Double(week.direct[muscle, default: 0])
            // Focus work asks while a day has room for it under the session's cap, or a spare
            // accessory to give up for it. With pinned days, a focus push also waits while pulls
            // can't keep up, as G8 outweighs it.
            guard count < needed, hasCandidate(for: muscle), !isSaturated(muscle, in: week),
                  fits({ $0.primary == muscle }, in: week) || canSwapIn(muscle, in: week),
                  canStillAdd({ $0.primary == muscle && ($0.direction != .push || pulls(in: week) > pushes(in: week)) }, in: week)
            else { return nil }
            return TemplateViolation(rule: .g6, muscle: muscle, detail: "focus \(muscle.rawValue) not above the rest",
                                     amount: needed - count)
        }
        for (index, day) in plan.days.enumerated() where isEditable(index) {
            let blocks = orderedBlocks(day)
            guard let last = blocks.last, isFocus(last) else { continue }
            let tier = tier(of: last)
            if blocks.dropLast().contains(where: { self.tier(of: $0) == tier && !isFocus($0) }) {
                found.append(TemplateViolation(rule: .g6, day: index, detail: "a focus muscle is last"))
            }
        }
        return found
    }

    /// G7. At most 6 direct exercises per muscle a week, or none added to pinned days already past it.
    func g7(_ week: Week) -> [TemplateViolation] {
        let pinned = week.days.indices.filter { !isEditable($0) }.flatMap { week.days[$0] }
        return Muscle.allCases.compactMap { muscle in
            let count = week.direct[muscle, default: 0]
            let limit = max(Self.maximumWeeklyDirect, pinned.count { $0.primary == muscle })
            guard count > limit else { return nil }
            return TemplateViolation(rule: .g7, muscle: muscle, detail: "\(count) \(muscle.rawValue) exercises",
                                     amount: Double(count - limit), tooMuch: true)
        }
    }

    /// G8. At least as much pulling as pushing each week, unless no more pulling fits anywhere, as with
    /// a barbell and bench alone, where rows are the only pull, or under the session's cap.
    func g8(_ week: Week) -> [TemplateViolation] {
        let pushes = pushes(in: week), pulls = pulls(in: week)
        guard pulls < pushes else { return [] }
        let canPullMore = candidates.ranked.contains { exercise in
            exercise.direction == .pull && week.days.indices.contains { isEditable($0) && week.placement.allows(exercise, onDay: $0) }
        }
        guard canPullMore, fits({ $0.direction == .pull }, in: week) else { return [] }
        return [TemplateViolation(rule: .g8, detail: "\(pushes) pushes, \(pulls) pulls", amount: Double(pushes - pulls))]
    }

    // MARK: - Order and type

    /// G9. High fatigue, then compounds, then isolation, focus muscles first in each (a Strength or
    /// PowerJack day's opening lift is G10's and G11's). Supersets pair two neighboring Low or Moderate
    /// accessories on different muscles, within the day's cap.
    func g9(_ plan: TemplatePlan) -> [TemplateViolation] {
        var found: [TemplateViolation] = []
        for (index, day) in plan.days.enumerated() where isEditable(index) {
            let keys = orderedBlocks(day).map(orderKey)
            if zip(keys, keys.dropFirst()).contains(where: { $0 > $1 }) {
                found.append(TemplateViolation(rule: .g9, day: index, detail: "out of order", tooMuch: true))
            }
            if !day.supersets.isEmpty && !request.supersets {
                found.append(TemplateViolation(rule: .g9, day: index, detail: "supersets weren't asked for", tooMuch: true))
            }
            if day.supersets.count > SupersetStyle.maxPerWorkout {
                found.append(TemplateViolation(rule: .g9, day: index, detail: "\(day.supersets.count) supersets", tooMuch: true))
            }
            var paired = Set<String>()
            for superset in day.supersets {
                let valid = paired.insert(superset.first).inserted && paired.insert(superset.second).inserted
                    && isNextTo(superset, in: day) && canSuperset(superset.first, superset.second)
                if !valid {
                    found.append(TemplateViolation(rule: .g9, day: index, exerciseID: superset.second,
                                                   detail: "\(superset.first) + \(superset.second) can't be a superset", tooMuch: true))
                }
            }
        }
        return found
    }

    /// G10. Strength: every day opens with a loaded compound, and with a barbell and bench the squat,
    /// bench press and deadlift each come at least once a week.
    func g10(_ week: Week) -> [TemplateViolation] {
        guard request.type == .strength else { return [] }
        var found = week.days.enumerated().compactMap { index, day in
            !isEditable(index) || day.first?.isStrengthMainLift == true || !canOpen(day: index, with: \.isStrengthMainLift, in: week) ? nil
                : TemplateViolation(rule: .g10, day: index, exerciseID: opener(forDay: index, with: \.isStrengthMainLift, in: week),
                                    detail: "doesn't open with a loaded compound")
        }
        if request.equipment.contains(.barbell), request.setups.contains(.bench) {
            let used = Set(week.days.joined().map(\.id))
            for id in Self.bigThree.sorted() where candidates.contains(id) && !used.contains(id)
                && canStillAdd({ $0.id == id }, in: week) {
                found.append(TemplateViolation(rule: .g10, exerciseID: id, detail: "no \(id)"))
            }
        }
        return found
    }

    /// G11. PowerJack: every day opens with a lift that can be a main lift, and with 4+ days each main
    /// pattern's main lift comes twice a week, for its heavy and volume slots.
    func g11(_ week: Week) -> [TemplateViolation] {
        guard request.type == .powerJack else { return [] }
        var found = week.days.enumerated().compactMap { index, day in
            !isEditable(index) || day.first?.powerJackMainPattern != nil
                || !canOpen(day: index, with: { $0.powerJackMainPattern != nil }, in: week) ? nil
                : TemplateViolation(rule: .g11, day: index, exerciseID: opener(forDay: index, with: { $0.powerJackMainPattern != nil }, in: week),
                                    detail: "doesn't open with a main lift")
        }
        guard request.workoutsPerWeek >= 4 else { return found }
        for pattern in Self.powerJackPatterns where candidates.ranked.contains(where: { $0.powerJackMainPattern == pattern }) {
            let main = mainLift(for: pattern, in: week)
            let days = main.map { main in week.days.filter { $0.contains { $0.id == main.id } }.count } ?? 0
            let canAdd = canStillAdd({ exercise in main.map { exercise.id == $0.id } ?? (exercise.powerJackMainPattern == pattern) }, in: week)
            if days < 2 && canAdd {
                found.append(TemplateViolation(rule: .g11, exerciseID: main?.id, pattern: pattern,
                                               detail: "a main lift on \(days) days", amount: Double(2 - days)))
            }
        }
        return found
    }

    func pushes(in week: Week) -> Int { week.days.joined().count { $0.direction == .push } }
    func pulls(in week: Week) -> Int { week.days.joined().count { $0.direction == .pull } }

    // G12. Hypertrophy has nothing beyond G1-G9.

    /// G13. A full-body day trains chest, back, quads, and hamstrings or glutes, each led by one of
    /// its exercises, where a candidate can.
    func g13(_ week: Week) -> [TemplateViolation] {
        fullBodyDays.sorted().filter(isEditable).flatMap { index -> [TemplateViolation] in
            let trained = Set(week.days.indices.contains(index) ? week.days[index].map(\.primary) : [])
            return Self.fullBodyGroups.compactMap { group in
                guard trained.isDisjoint(with: group), group.contains(where: hasCandidate),
                      canStillReach(group, onDay: index, in: week) else { return nil }
                return TemplateViolation(rule: .g13, day: index, muscle: group.first { hasCandidate(for: $0) },
                                         detail: "full body without \(group.map(\.rawValue).joined(separator: " or "))", amount: 1)
            }
        }
    }

    /// Whether a focus lift can take a spare accessory's place (`isSpareForFocus`) on a built day,
    /// keeping the push and pull balance and the session's time.
    func canSwapIn(_ muscle: Muscle, in week: Week) -> Bool {
        let focus = candidates.ranked.filter { $0.primary == muscle }
        let pulls = pulls(in: week), pushes = pushes(in: week)
        // Pulls minus pushes after the swap, which mustn't fall below zero, or below where it was.
        func balance(adding added: BuilderExercise, removing removed: BuilderExercise) -> Int {
            func lean(_ lift: BuilderExercise) -> Int { lift.direction == .pull ? 1 : lift.direction == .push ? -1 : 0 }
            return pulls - pushes + lean(added) - lean(removed)
        }
        return week.days.indices.contains { index in
            guard isEditable(index) else { return false }
            let spares = week.days[index].filter { isSpareForFocus($0, onDay: index, in: week) }
            return focus.contains { exercise in
                spares.contains { spare in
                    guard week.placement.allows(exercise, onDay: index, removing: spare),
                          balance(adding: exercise, removing: spare) >= min(0, pulls - pushes) else { return false }
                    var swapped = week.plan.days[index]
                    swapped.exerciseIDs.removeAll { $0 == spare.id }
                    swapped.supersets.removeAll { $0.contains(spare.id) }
                    swapped.exerciseIDs.append(exercise.id)
                    return seconds(swapped) <= request.sessionSeconds
                }
            }
        }
    }

    /// A lift a focus lift may take the place of: a non-focus accessory, or a non-focus lift whose
    /// muscle the day trains with another lift too, that isn't a main lift, the day's only lift for a
    /// full-body muscle, nor one a big muscle needs to stay trained as often as G5 asks.
    func isSpareForFocus(_ lift: BuilderExercise, onDay index: Int, in week: Week) -> Bool {
        let day = week.days[index]
        let doubled = day.count { $0.primary == lift.primary } > 1
        return (lift.isAccessory || doubled) && !request.focus.contains(lift.primary) && !isMainLift(lift, in: day, week: week)
            && !(fullBodyDays.contains(index) && Self.fullBodyGroups.contains { group in
                group.contains(lift.primary) && day.count { group.contains($0.primary) } == 1
            })
            && !(Self.majorMuscles.contains(lift.primary) && exposure(of: lift.primary, in: week) - 1 < weeklyExposureNeeded)
    }

    /// Whether a lift for the group can still go on the day: added under the session's cap, or
    /// swapped for a lift that isn't a main lift nor the day's only one for another full-body group.
    private func canStillReach(_ group: [Muscle], onDay index: Int, in week: Week) -> Bool {
        let day = week.days[index]
        let spare = day.filter { lift in
            !isMainLift(lift, in: day, week: week) && !Self.fullBodyGroups.contains { other in other.contains(lift.primary) && day.count { other.contains($0.primary) } == 1 }
        }
        return candidates.ranked.contains { exercise in
            group.contains(exercise.primary)
                && ((day.count < maximumPerDay && week.placement.allows(exercise, onDay: index))
                    || spare.contains { week.placement.allows(exercise, onDay: index, removing: $0) })
        }
    }

    // MARK: - Shared readings

    func resolve(_ plan: TemplatePlan) -> Week {
        Week(plan, rules: self)
    }

    func resolve(_ day: TemplatePlan.Day) -> [BuilderExercise] {
        day.exerciseIDs.compactMap(lookup)
    }

    /// A candidate, or one of the lifter's pinned exercises.
    func lookup(_ id: String) -> BuilderExercise? {
        candidates.byID[id] ?? pinnedExercises[id]
    }

    func exposure(of muscle: Muscle, in week: Week) -> Double {
        week.exposures[muscle, default: 0]
    }

    func hasCandidate(for muscle: Muscle) -> Bool {
        candidates.primaries.contains(muscle)
    }

    /// Main lifts may come back the next day, as a Strength or PowerJack week trains them often.
    func canRepeatDaily(_ exercise: BuilderExercise) -> Bool {
        switch request.type {
        case .strength: exercise.isStrengthMainLift
        case .powerJack: exercise.powerJackMainPattern != nil
        case .hypertrophy: false
        }
    }

    /// What G2, G4's fatigue cap and G7 allow, leaving time and day length to G3 and G4.
    func canAdd(_ exercise: BuilderExercise, toDay index: Int, in week: Week) -> Bool {
        week.placement.allows(exercise, onDay: index)
    }

    /// True when no more exercises for `muscle` can go on any day the builder can change.
    func isSaturated(_ muscle: Muscle, in week: Week) -> Bool {
        !candidates.ranked.contains { exercise in
            exercise.primary == muscle && week.days.indices.contains { isEditable($0) && week.placement.allows(exercise, onDay: $0) }
        }
    }

    /// Whether a day could open with a lift `opens` allows. Always, without pinned days. With them,
    /// only while one may still go on the day, as the pinned days may hold all the week allows of it.
    func canOpen(day index: Int, with opens: (BuilderExercise) -> Bool, in week: Week) -> Bool {
        guard isFilling else { return true }
        return candidates.ranked.contains { opens($0) && (week.days[index].contains($0) || week.placement.allows($0, onDay: index)) }
    }

    /// With pinned days, the best ranked lift that can still open the day, so a repair tries it even
    /// when the pinned days rule out the usual ones. Nil without pinned days.
    func opener(forDay index: Int, with opens: (BuilderExercise) -> Bool, in week: Week) -> String? {
        guard isFilling else { return nil }
        return candidates.ranked.first { opens($0) && week.placement.allows($0, onDay: index) }?.id
    }

    /// Whether a weekly shortfall is still the builder's to fix. Always, without pinned days. With
    /// them, only while a candidate that would help still fits on a built day: allowed there, with
    /// room in the day's exercises and time.
    func canStillAdd(_ helps: (BuilderExercise) -> Bool, onDays days: [Int]? = nil, in week: Week) -> Bool {
        !isFilling || fits(helps, onDays: days, in: week)
    }

    /// Whether a candidate that would help fits on a day the builder can change: allowed there,
    /// with room in the day's count and time.
    func fits(_ helps: (BuilderExercise) -> Bool, onDays days: [Int]? = nil, in week: Week) -> Bool {
        let plan = week.plan
        let open = (days ?? Array(plan.days.indices)).filter { isEditable($0) && plan.days[$0].exerciseIDs.count < maximumPerDay }
        return candidates.ranked.contains { exercise in
            helps(exercise) && open.contains { index in
                var day = plan.days[index]
                day.exerciseIDs.append(exercise.id)
                return week.placement.allows(exercise, onDay: index) && seconds(day) <= request.sessionSeconds
            }
        }
    }

    /// What G2, G4's fatigue cap and G7 allow on each day, for checking many placements at once.
    struct Placement {
        let rules: TemplateRules
        let ids: [Set<String>]
        let high: [Int]
        let weekly: [Muscle: Int]

        init(_ days: [[BuilderExercise]], direct: [Muscle: Int], rules: TemplateRules) {
            self.rules = rules
            ids = days.map { Set($0.map(\.id)) }
            high = days.map { $0.count { $0.fatigue == .high } }
            weekly = direct
        }

        /// Whether `exercise` can go on the day, after `removed` comes off it when it's a swap.
        func allows(_ exercise: BuilderExercise, onDay index: Int, removing removed: BuilderExercise? = nil) -> Bool {
            guard exercise.id != removed?.id, !ids[index].contains(exercise.id) else { return false }
            if !rules.canRepeatDaily(exercise),
               (index > 0 && ids[index - 1].contains(exercise.id)) || (index + 1 < ids.count && ids[index + 1].contains(exercise.id)) {
                return false
            }
            let high = high[index] - (removed?.fatigue == .high ? 1 : 0)
            if exercise.fatigue == .high && high >= TemplateRules.maximumHighFatigue { return false }
            let weekly = weekly[exercise.primary, default: 0] - (removed?.primary == exercise.primary ? 1 : 0)
            return weekly < TemplateRules.maximumWeeklyDirect
        }
    }

    /// The PowerJack engine's main lift for a pattern: the first lift of it that can be one, in week order.
    func mainLift(for pattern: PowerJackPattern, in week: Week) -> BuilderExercise? {
        week.days.joined().first { $0.powerJackMainPattern == pattern }
    }

    /// The time estimate: 3 sets of 40 s plus rest, and a minute to set up, per exercise. A superset's
    /// two share one rest. A day with a big lift adds its warmups.
    func seconds(_ day: TemplatePlan.Day) -> Int {
        let exercises = resolve(day)
        var paired = Set<String>()
        var total = 0
        for superset in day.supersets {
            guard let first = lookup(superset.first), let second = lookup(superset.second),
                  !paired.contains(first.id), !paired.contains(second.id) else { continue }
            paired.formUnion([first.id, second.id])
            total += Self.estimateSets * (2 * Self.workSeconds + max(first.restSeconds, second.restSeconds)) + 2 * Self.setupSeconds
        }
        for exercise in exercises where !paired.contains(exercise.id) {
            total += Self.estimateSets * (Self.workSeconds + exercise.restSeconds) + Self.setupSeconds
        }
        if exercises.contains(where: \.isBigLift) { total += Self.warmupSeconds }
        return total
    }

    func canSuperset(_ first: String, _ second: String) -> Bool {
        guard let first = candidates.byID[first], let second = candidates.byID[second] else { return false }
        return first.isAccessory && second.isAccessory && first.primary != second.primary
    }

    private func isNextTo(_ superset: TemplatePlan.Superset, in day: TemplatePlan.Day) -> Bool {
        guard let index = day.exerciseIDs.firstIndex(of: superset.first) else { return false }
        return day.exerciseIDs.indices.contains(index + 1) && day.exerciseIDs[index + 1] == superset.second
    }

    // MARK: - Order

    /// The day as G9 orders it: one block per exercise or superset, leaving out a Strength or
    /// PowerJack day's opening lift.
    func orderedBlocks(_ day: TemplatePlan.Day) -> [[BuilderExercise]] {
        let exercises = resolve(day)
        var blocks: [[BuilderExercise]] = []
        var index = 0
        while index < exercises.count {
            let exercise = exercises[index]
            if index + 1 < exercises.count, day.supersets.contains(.init(first: exercise.id, second: exercises[index + 1].id)) {
                blocks.append([exercise, exercises[index + 1]])
                index += 2
            } else {
                blocks.append([exercise])
                index += 1
            }
        }
        return request.type == .hypertrophy ? blocks : Array(blocks.dropFirst())
    }

    /// 0 for High fatigue, 1 for compounds, 2 for isolation.
    func tier(of block: [BuilderExercise]) -> Int {
        block.map { $0.fatigue == .high ? 0 : $0.isCompound ? 1 : 2 }.min() ?? 2
    }

    func isFocus(_ block: [BuilderExercise]) -> Bool {
        block.contains { request.focus.contains($0.primary) }
    }

    /// Sorts the way G9 reads a day: tier first, focus muscles first within it.
    func orderKey(_ block: [BuilderExercise]) -> Int {
        tier(of: block) * 2 + (isFocus(block) ? 0 : 1)
    }
}
