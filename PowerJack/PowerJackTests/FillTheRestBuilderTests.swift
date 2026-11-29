//
//  FillTheRestBuilderTests.swift
//  PowerJackTests
//
//  The builder with pinned days, as Fill the Rest uses it: the lifter's days never change, the
//  week's rules pass with them counted, and the built days follow their style. No SwiftData.
//

import Foundation
import Testing
@testable import PowerJack

@MainActor
struct FillTheRestBuilderTests {
    private static let catalog = BuilderExercise.catalog
    private static let byID = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })

    /// Which days to pin: each run of the first 1 to n-1 days, every other day, and the last day alone.
    static func pinPatterns(days: Int) -> [Set<Int>] {
        var patterns = (1..<days).map { Set(0..<$0) }
        patterns.append(Set(stride(from: 0, to: days, by: 2)))
        patterns.append([days - 1])
        return Array(Set(patterns)).sorted { $0.sorted().lexicographicallyPrecedes($1.sorted()) }
    }

    private func build(_ request: TemplateRequest, pinned: [Int: TemplatePlan.Day]) -> (PlanBuilder, PlanBuilder.Result) {
        let builder = PlanBuilder(request: request, exercises: Self.catalog, pinned: pinned)
        return (builder, builder.build())
    }

    @Test("Pinned days stay exactly as they are and the week passes every rule, across the grid")
    func pinnedGrid() {
        var generator = SeededGenerator(seed: 7)
        let junkIDs = Self.catalog.map(\.id) + ["not-an-exercise"]
        var failures: [String] = []
        var checked = 0
        // Every eleventh request of the grid, so each type, day count and preset comes up.
        for (offset, request) in PlanBuilderGridTests.requests().enumerated() where offset % 11 == 0 {
            guard case .plan(let own) = PlanBuilder(request: request, exercises: Self.catalog).build() else { continue }
            for (patternIndex, pattern) in Self.pinPatterns(days: request.workoutsPerWeek).enumerated() {
                // A code-built plan's days, or junk ones, as the lifter's own.
                let source = patternIndex % 2 == 0
                    ? own
                    : PlanBuilderGridTests.junkPlan(kind: [0, 2, 3, 4][patternIndex % 4], ids: junkIDs, request: request, using: &generator)
                let pinned = Dictionary(uniqueKeysWithValues: pattern.compactMap { day in
                    source.days.indices.contains(day) && !source.days[day].exerciseIDs.isEmpty ? (day, source.days[day]) : nil
                })
                guard !pinned.isEmpty else { continue }
                checked += 1
                let (builder, result) = build(request, pinned: pinned)
                guard case .plan(let plan) = result else {
                    // Thin equipment can run out when the lifter's days next door use it all, and so can
                    // junk days that already hold the week's limit for nearly every muscle.
                    let preset = PlanBuilderGridTests.presets.first { $0.equipment == request.equipment && $0.setups == request.setups }
                    if preset?.canBeThin == true || leavesADayEmpty(builder) { continue }
                    failures.append("\(PlanBuilderGridTests.label(request)) pinned \(pattern.sorted()): not enough equipment")
                    continue
                }
                for (day, pinnedDay) in pinned where plan.days[day] != pinnedDay {
                    failures.append("\(PlanBuilderGridTests.label(request)): pinned day \(day + 1) changed")
                }
                let violations = builder.rules.violations(plan)
                if !violations.isEmpty {
                    failures.append("\(PlanBuilderGridTests.label(request)) pinned \(pattern.sorted()): \(violations.map(\.description).joined(separator: "; "))")
                }
            }
        }
        #expect(checked > 300)
        #expect(failures.isEmpty, "\(failures.count) failures, first: \(failures.prefix(15).joined(separator: "\n"))")
    }

    /// True when the builder's best try leaves a day to build empty with nothing that fits on it.
    private func leavesADayEmpty(_ builder: PlanBuilder) -> Bool {
        let start = TemplatePlan(name: "", days: (0..<builder.request.workoutsPerWeek).map { builder.pinned[$0] ?? .init() })
        let tried = builder.repair(start)
        let week = builder.rules.resolve(tried)
        return builder.editableDays.contains { day in
            tried.days[day].exerciseIDs.isEmpty && !builder.rules.canStillAdd({ _ in true }, onDays: [day], in: week)
        }
    }

    @Test("With every day pinned there's nothing to build")
    func everyDayPinned() throws {
        let request = TemplateRequest(workoutsPerWeek: 3)
        guard case .plan(let own) = PlanBuilder(request: request, exercises: Self.catalog).build() else {
            Issue.record("No plan")
            return
        }
        let pinned = Dictionary(uniqueKeysWithValues: own.days.enumerated().map { ($0, $1) })
        #expect(PlanBuilder(request: request, exercises: Self.catalog, pinned: pinned).build() == .plan(own))
    }

    @Test("A pinned day full of chest moves the built days toward other muscles")
    func chestDay() throws {
        let request = TemplateRequest(workoutsPerWeek: 4)
        let chest = Self.catalog.filter { $0.primary == .chest }.prefix(6).map(\.id)
        let (builder, result) = build(request, pinned: [0: .init(exerciseIDs: chest)])
        guard case .plan(let filled) = result, case .plan(let alone) = PlanBuilder(request: request, exercises: Self.catalog).build() else {
            Issue.record("No plan")
            return
        }
        func chestCount(_ plan: TemplatePlan) -> Int {
            plan.days[1...].flatMap(\.exerciseIDs).count { Self.byID[$0]?.primary == .chest }
        }
        #expect(chestCount(filled) < chestCount(alone), "\(chestCount(filled)) vs \(chestCount(alone))")
        #expect(builder.rules.violations(filled).isEmpty, "\(builder.rules.violations(filled))")
    }

    // MARK: - Style

    private func compoundShare(_ ids: some Sequence<String>) -> Double {
        let exercises = ids.compactMap { Self.byID[$0] }
        return Double(exercises.count(where: \.isCompound)) / Double(max(exercises.count, 1))
    }

    @Test("A compound-heavy day gives compound-heavy built days, and an isolation day lighter ones")
    func compoundShare() throws {
        let request = TemplateRequest(workoutsPerWeek: 4)
        let compounds = ["barbell-back-squat", "barbell-bench-press", "barbell-row", "barbell-deadlift", "barbell-overhead-press"]
            .filter { Self.byID[$0] != nil }
        let isolation = Self.catalog.filter { !$0.isCompound }
        let isolationDay = [Muscle.chest, .back, .quads, .hamstrings, .shoulders].compactMap { muscle in
            isolation.first { $0.primary == muscle }?.id
        }
        try #require(compounds.count >= 4 && isolationDay.count >= 4, "\(compounds) \(isolationDay)")

        var shares: [Double] = []
        for day in [compounds, isolationDay] {
            guard case .plan(let plan) = build(request, pinned: [0: .init(exerciseIDs: day)]).1 else {
                Issue.record("No plan")
                return
            }
            let pinnedShare = compoundShare(day)
            let builtShare = compoundShare(plan.days[1...].flatMap(\.exerciseIDs))
            #expect(abs(builtShare - pinnedShare) <= 0.35, "pinned \(pinnedShare), built \(builtShare)")
            shares.append(builtShare)
        }
        #expect(shares[0] > shares[1], "\(shares)")
    }

    @Test("A machine and cable day leans to machines, and the built days follow where they can")
    func machineDay() throws {
        let machines = Self.catalog.filter { [.machine, .cable].contains($0.equipment) }
        let day = [Muscle.chest, .back, .quads, .hamstrings, .shoulders].compactMap { muscle in machines.first { $0.primary == muscle }?.id }
        let style = try #require(BuilderStyle(days: [.init(exerciseIDs: day)], exercises: Self.byID))
        #expect(style.lean == .machines)

        let request = TemplateRequest(workoutsPerWeek: 4, lean: style.lean)
        guard case .plan(let plan) = build(request, pinned: [0: .init(exerciseIDs: day)]).1 else {
            Issue.record("No plan")
            return
        }
        let built = plan.days[1...].flatMap(\.exerciseIDs).compactMap { Self.byID[$0] }
        let share = Double(built.count { !$0.isFreeWeight }) / Double(built.count)
        #expect(share >= 0.7, "\(share): \(built.map(\.id))")
    }

    @Test("The lifter's own lifts, or close variants, come back on the built days where the rules allow")
    func ownLiftsReturn() throws {
        let request = TemplateRequest(workoutsPerWeek: 4)
        let day = ["dumbbell-bench-press", "lat-pulldown", "leg-press", "dumbbell-lateral-raise", "cable-triceps-pushdown"]
            .filter { Self.byID[$0] != nil }
        try #require(day.count >= 4, "\(day)")
        guard case .plan(let plan) = build(request, pinned: [0: .init(exerciseIDs: day)]).1 else {
            Issue.record("No plan")
            return
        }
        let own = day.compactMap { Self.byID[$0] }
        // Day 2 is next to day 1, so the same lift waits for day 3 or 4.
        let later = plan.days[2...].flatMap(\.exerciseIDs).compactMap { Self.byID[$0] }
        let returning = own.filter { lift in later.contains { $0.id == lift.id || $0.isVariant(of: lift) } }
        #expect(returning.count >= own.count / 2, "\(returning.map(\.id)) of \(day): \(later.map(\.id))")
        // Day 2 never repeats day 1's lifts.
        #expect(Set(plan.days[1].exerciseIDs).isDisjoint(with: day))
    }

    @Test("The style reads the lifter's days")
    func styleProfile() throws {
        let day = TemplatePlan.Day(
            exerciseIDs: ["barbell-back-squat", "barbell-bench-press", "dumbbell-lateral-raise"].filter { Self.byID[$0] != nil },
            supersets: [.init(first: "barbell-bench-press", second: "dumbbell-lateral-raise")]
        )
        let other = TemplatePlan.Day(exerciseIDs: Array(Self.catalog.prefix(5).map(\.id)))
        let style = try #require(BuilderStyle(days: [day, other], exercises: Self.byID))
        #expect(style.exercisesPerDay == 4)
        #expect(style.usesSupersets)
        #expect(BuilderStyle(days: [.init()], exercises: Self.byID) == nil)
    }
}
