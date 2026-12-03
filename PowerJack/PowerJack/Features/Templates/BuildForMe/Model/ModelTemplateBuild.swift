//
//  ModelTemplateBuild.swift
//  PowerJack
//
//  Builds a template with the on-device model choosing and code checking. One call plans the
//  week's muscles, then one call per day picks from a numbered list (or one call for the whole
//  week when the context is big enough). Every answer goes through `PlanBuilder.repair`, so the
//  rules always hold. A call that fails, runs past 15 seconds or overflows the context is tried
//  once more with half the list, then that day is the code-only one. A finished day is kept.
//

import Foundation

@MainActor
struct ModelTemplateBuild {
    /// One model call, for the golden prompts report.
    struct Call: Hashable, Codable {
        var kind: String
        var seconds: Double
        /// "ok", "retried", "fallback", or why it failed.
        var outcome: String
    }

    struct Built {
        /// Repaired, so it passes every rule.
        var plan: TemplatePlan
        /// The model's picks before repair.
        var beforeRepair: TemplatePlan
        var builder: PlanBuilder
        var calls: [Call]
        /// What the note ruled out and the build kept out. Nil when it ruled out nothing.
        var avoid: TemplateAvoid? = nil
        /// True when the note ruled out so much that the build left its limits out.
        var avoidDropped = false
    }

    /// A context this big plans the whole week's picks in one call, with longer lists.
    static let wholeWeekContext = 8_192
    static let callTimeout: Duration = .seconds(15)

    let request: TemplateRequest
    let exercises: [BuilderExercise]
    let pinned: [Int: TemplatePlan.Day]
    let note: String
    let model: any TemplateModel
    var timeout = Self.callTimeout

    /// Nil when the equipment is too thin, as for the code-only builder. `progress` gets the day
    /// being picked and the number of days to pick.
    func run(progress: (Int, Int) -> Void = { _, _ in }) async throws -> Built? {
        let standard = PlanBuilder(request: request, exercises: exercises, pinned: pinned)
        guard case .plan(let codePlan) = standard.build() else { return nil }
        guard model.isAvailable, !standard.editableDays.isEmpty else {
            return Built(plan: codePlan, beforeRepair: codePlan, builder: standard, calls: [])
        }
        var calls: [Call] = []

        // The week's muscles.
        let prompts = TemplatePrompts(request: request, note: note, pinned: pinned, ownLifts: Set(standard.style?.lifts.map(\.id) ?? []))
        let pinnedMuscles = pinned.mapValues { day in day.exerciseIDs.compactMap { standard.rules.lookup($0)?.primary }.uniqued() }
        let week = await call("week plan", into: &calls) { try await model.planWeek(prompts.week(pinnedMuscles: pinnedMuscles)) }

        // The note's limits become a hard filter on the candidates, so no pick, fill or repair
        // adds an avoided lift back. Limits that leave too little to build a week that passes every
        // rule are dropped.
        var request = request
        var avoid: TemplateAvoid?
        var avoidDropped = false
        if TemplateAvoid.mightRuleOut(note) {
            let listed = standard.candidates.ranked
            let prompt = prompts.avoid(lifts: listed)
            let items = await call("note limits", into: &calls, prompt: prompt, answerTokens: 300) { try await model.readAvoid(prompt) }
            avoid = items.map { TemplateAvoid($0, note: note, listed: listed) }.flatMap { $0.isEmpty ? nil : $0 }
        }
        if let reading = avoid {
            let narrowed = request.excluding(Set(exercises.filter(reading.excludes).map(\.id)))
            let check = PlanBuilder(request: narrowed, exercises: exercises, pinned: pinned)
            if case .plan(let plan) = check.build(), check.rules.violations(plan).isEmpty {
                request = narrowed
            } else {
                avoid = nil
                avoidDropped = true
            }
        }
        let base = PlanBuilder(request: request, exercises: exercises, pinned: pinned)

        // The week's muscles, checked against the weekly rules, else the standard split.
        let split = week.flatMap { checkedSplit($0, pinnedMuscles: pinnedMuscles, rules: base.rules) }
        let builder = split.map { PlanBuilder(request: request, exercises: exercises, pinned: pinned, split: $0) } ?? base
        guard case .plan(let fallback) = builder.build() else {
            return Built(plan: codePlan, beforeRepair: codePlan, builder: standard, calls: calls, avoidDropped: avoid != nil)
        }
        let muscles = split ?? request.splitDays.map { $0.slots.map(\.muscle).uniqued() }

        var plan = TemplatePlan(name: Self.name(week?.name, workoutsPerWeek: request.workoutsPerWeek, focus: request.focus), days: fallback.days)
        let days = builder.editableDays
        var picked = Set<Int>()

        if model.contextSize >= Self.wholeWeekContext {
            progress(1, days.count)
            let list = list(for: days.flatMap { muscles[$0] }, perMuscle: 6, limit: 90, builder: builder)
            let prompt = prompts.week(days: days.map { ($0, muscles[$0], fallback.days[$0].exerciseIDs.count) }, list: list)
            if let answer = await call("week picks", into: &calls, prompt: prompt, answerTokens: 600, { try await model.pickWeek(prompt) }),
               answer.count == days.count {
                for (day, numbers) in zip(days, answer) {
                    if let ids = Self.ids(numbers, in: list) {
                        plan.days[day] = TemplatePlan.Day(exerciseIDs: ids)
                        picked.insert(day)
                    }
                }
            }
        }

        for (position, day) in days.enumerated() where !picked.contains(day) {
            try Task.checkCancellation()
            progress(position + 1, days.count)
            var used: [String: Int] = [:]
            for earlier in plan.days.indices where earlier < day {
                for id in plan.days[earlier].exerciseIDs where used[id] == nil { used[id] = earlier }
            }
            // A full list, then half of it once, then the code-only day.
            for perMuscle in [6, 3] {
                let list = list(for: muscles[day], perMuscle: perMuscle, limit: perMuscle == 6 ? 40 : 20, builder: builder)
                let prompt = prompts.day(day, muscles: muscles[day], about: fallback.days[day].exerciseIDs.count, list: list, usedEarlier: used)
                if let numbers = await call("day \(day + 1)", into: &calls, prompt: prompt, answerTokens: 200, { try await model.pickDay(prompt) }),
                   let ids = Self.ids(numbers, in: list) {
                    plan.days[day] = TemplatePlan.Day(exerciseIDs: ids)
                    break
                }
            }
        }
        try Task.checkCancellation()

        var repaired = builder.repair(plan)
        repaired.name = plan.name
        return Built(plan: repaired, beforeRepair: plan, builder: builder, calls: calls, avoid: avoid, avoidDropped: avoidDropped)
    }

    // MARK: - Calls

    /// Runs one call within the timeout, noting how it went. Nil when it fails, times out or
    /// doesn't fit; a prompt the OS can count is checked against the context before it's sent.
    private func call<Answer: Sendable>(_ kind: String, into calls: inout [Call], prompt: String? = nil, answerTokens: Int = 0,
                                        _ ask: @escaping @MainActor () async throws -> Answer) async -> Answer? {
        let start = ContinuousClock.now
        func note(_ outcome: String) {
            calls.append(Call(kind: kind, seconds: (ContinuousClock.now - start) / .seconds(1), outcome: outcome))
        }
        if let prompt, let tokens = await model.tokenCount(prompt), tokens + answerTokens > model.contextSize {
            note("too long: \(tokens) tokens")
            return nil
        }
        do {
            let answer = try await withTimeout(timeout, ask)
            note("ok")
            return answer
        } catch TemplateModelError.contextOverflow {
            note("context overflow")
        } catch TemplateModelError.timedOut {
            note("timed out")
        } catch {
            note("failed: \(error.localizedDescription)")
        }
        return nil
    }

    private func withTimeout<Answer: Sendable>(_ limit: Duration, _ ask: @escaping @MainActor () async throws -> Answer) async throws -> Answer {
        try await withThrowingTaskGroup(of: Answer.self) { group in
            group.addTask { try await ask() }
            group.addTask {
                try await Task.sleep(for: limit)
                throw TemplateModelError.timedOut
            }
            defer { group.cancelAll() }
            guard let answer = try await group.next() else { throw TemplateModelError.timedOut }
            return answer
        }
    }

    // MARK: - Checking answers

    /// The listed lifts the numbers name, once each in order. Nil when fewer than 3 are left.
    static func ids(_ numbers: [Int], in list: [BuilderExercise]) -> [String]? {
        let ids = numbers.filter { list.indices.contains($0 - 1) }.map { list[$0 - 1].id }.uniqued()
        let kept = Array(ids.prefix(TemplateRules.maximumExercises))
        return kept.count >= TemplateRules.minimumExercises ? kept : nil
    }

    /// The model's week as muscles, when it has a day for every workout and trains each big
    /// muscle as often as G5 asks and every focus muscle somewhere. Pinned days count as what
    /// they train.
    func checkedSplit(_ week: ModelWeekPlan, pinnedMuscles: [Int: [Muscle]], rules: TemplateRules) -> [[Muscle]]? {
        guard week.days.count == request.workoutsPerWeek else { return nil }
        let days = week.days.enumerated().map { index, names in
            pinnedMuscles[index] ?? names.compactMap(Muscle.init(rawValue:)).uniqued()
        }
        guard days.allSatisfy({ !$0.isEmpty }) else { return nil }
        // Two days a week are both full body, as the standard split has them.
        let fullBody = TemplateRules.fullBodyDays(in: days)
        if request.workoutsPerWeek <= 2, days.indices.contains(where: { pinnedMuscles[$0] == nil && !fullBody.contains($0) }) {
            return nil
        }
        let needed = Int(rules.weeklyExposureNeeded)
        let covered = TemplateRules.majorMuscles.allSatisfy { muscle in
            !rules.hasCandidate(for: muscle) || days.count { $0.contains(muscle) } >= needed
        }
        let focused = request.focus.allSatisfy { muscle in !rules.hasCandidate(for: muscle) || days.contains { $0.contains(muscle) } }
        return covered && focused ? days : nil
    }

    /// The candidates for some muscles, best ranked first, at most `perMuscle` each, then the
    /// best of the rest up to half the limit so a thin day still has a choice.
    func list(for muscles: [Muscle], perMuscle: Int, limit: Int, builder: PlanBuilder) -> [BuilderExercise] {
        let ranked = builder.candidates.ranked
        var list = muscles.uniqued().flatMap { muscle in ranked.filter { $0.primary == muscle }.prefix(perMuscle) }
        let floor = limit / 2
        for exercise in ranked where list.count < floor && !list.contains(exercise) {
            list.append(exercise)
        }
        return Array(list.prefix(limit))
    }

    /// The model's name, cleaned and at most 24 characters, else the split's plain name.
    static func name(_ suggested: String?, workoutsPerWeek: Int, focus: [Muscle] = []) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -&'/+"))
        let cleaned = (suggested ?? "").unicodeScalars.filter(allowed.contains).map(String.init).joined()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !cleaned.isEmpty, cleaned.count <= TemplatePlan.maximumNameLength else { return TemplateSplit.name(for: workoutsPerWeek, focus: focus) }
        return cleaned
    }
}
