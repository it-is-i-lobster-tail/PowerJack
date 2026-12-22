//
//  AdaptiveProgressionSoakTests.swift
//  PowerJackTests
//
//  Reproduce a trial by its seed. The hundreds identify the simulated
//  lifter, the last two digits their trial. See docs/adaptive-soak.md.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct AdaptiveProgressionSoakTests {
    private static let day = 86_400.0
    private static let start = Date(timeIntervalSinceReferenceDate: 600_000_000)
    private nonisolated static let seeds = (1...10).flatMap { agent in (1...25).map { agent * 100 + $0 } }

    @Test("Two years of repeated lifts and delayed returns", arguments: seeds)
    func twoYears(seed: Int) throws {
        var random = SplitMix64(seed: UInt64(seed))
        let agent = seed / 100
        let grid = LoadGrid(unit: .pounds, step: agent.isMultiple(of: 2) ? 2.5 : 5, isBarbell: true)
        let initialMax = Double(100 + 20 * agent + random.int(0...19))
        var shared = initialMax
        var history: [AdaptiveForecast.Session] = []
        var plans = [Day(), Day()]
        var returns = 0
        var overlaps = 0
        var skips = 0
        for week in 0..<104 {
            // The first return of year two is exactly 365 days after year one's.
            let date = Self.start.addingTimeInterval(Double(week * 7 + week / 52) * Self.day)
            let position = week % 52
            let away = (2...4).contains(position) || (24...27).contains(position)
            if !away {
                for home in 0...1 {
                    let at = date.addingTimeInterval(Double(home * 4) * Self.day)
                    let trigger = history.last(where: { $0.key == "bench" }).map { at.timeIntervalSince($0.date) >= 14 * Self.day } ?? false
                    let forecast = AdaptiveForecast.predict(target: "bench", maxPounds: shared, history: history, at: at)
                    let step = "seed \(seed), week \(week + 1), day \(home + 1), shared max \(shared)"
                    guard trigger == (forecast != nil) else {
                        Issue.record("Direct-work clock disagrees at \(step)")
                        return
                    }
                    if let forecast {
                        try checkReturn(forecast, history: history, count: returns, boundary: week == 57, step: step)
                        returns += 1
                    }

                    // Always make a direct observation on the first day. A skipped
                    // second day must leave next week's prescription alone.
                    if home == 1 && (position == 8 || (position > 8 && random.chance(0.12))) {
                        plans[home].misses = 0
                        skips += 1
                        continue
                    }
                    let strength = home == (agent % 2)
                    let reps = strength ? (random.chance(0.3) ? 3 : 5) : random.int(6...12)
                    let share = strength ? (reps == 3 ? 0.90 : 0.85) : 1 / (1 + Double(reps + 2) / 30)
                    let kilograms = shared * share * WeightUnit.kilogramsPerPound
                    let normal = WeightUnit.tenthsPounds(fromKilograms: grid.nearest(kilograms))
                    let cap = plans[home].misses >= 2 ? plans[home].lastLoad : nil
                    if forecast != nil && cap != nil { overlaps += 1 }
                    func review(_ cap: Int?) -> Int {
                        AdaptiveReview.load(planned: normal, reps: reps, strength: strength, deload: false,
                                            grid: grid, maxPounds: shared, forecast: forecast, missCap: cap)
                    }
                    let load = review(cap)
                    let uncapped = review(nil)
                    // Counterfactual with the same direct evidence and no miss streak.
                    let ceiling = min(normal, cap ?? normal)
                    guard load > 0, cap == nil || load <= ceiling, load == review(cap),
                          forecast != nil || uncapped == normal,
                          forecast == nil || cap == nil || load == min(uncapped, ceiling) else {
                        Issue.record("Review at \(step), cap \(String(describing: cap)), normal \(normal), reviewed \(load), uncapped \(uncapped), forecast \(String(describing: forecast?.pounds))")
                        return
                    }
                    let short = position <= 1 ? home == 0 : random.chance(0.32)
                    let added = short && position > 1 && random.chance(0.30)
                    let count = short && !added ? 2 : 3
                    let actual = load + (random.chance(0.2) ? 25 : 0)
                    let completed = actual * reps * count
                    let planned = load * reps * 3
                    let missed = AdaptiveReview.missed(planned: planned, completed: completed)
                    guard missed == (completed * 10 < planned * 9) else {
                        Issue.record("Volume at \(step), completed \(completed) of \(planned)")
                        return
                    }
                    plans[home].misses = missed ? plans[home].misses + 1 : 0
                    plans[home].lastLoad = load
                    let left = random.int(0...3)
                    let sets = Array(repeating: (pounds: Double(actual) / 10, reps: reps), count: count)
                    let observed = try #require(LiftRules.oneRepMax(sets: sets, repsLeft: left))
                    history.append(.init(key: "bench", date: at, pounds: observed, similarity: 1, forecast: forecast))
                    if strength {
                        shared = try #require(LiftRules.nextMax(planned: forecast?.pounds ?? shared, sets: sets,
                                                                repsLeft: left, metPlan: count == 3, level: .intermediate))
                    }
                }
            }
            // A missing baseline, no work at all, and two independently changing
            // related lifts. Dates stay in the history even across whole weeks away.
            for (name, similarity) in [("dumbbell", 0.94), ("incline", 0.62)] where random.chance(away ? 0.75 : 0.35) {
                let source = name == "dumbbell" ? 0.38 : 0.8
                history.append(.init(key: name, date: date.addingTimeInterval(5 * Self.day),
                                     pounds: shared * source * (0.90 + 0.2 * random.unit()), similarity: similarity))
            }
        }
        #expect(returns == 4)
        #expect(overlaps >= 2)
        #expect(skips >= 2)
        try WeightUnit.$pinned.withValue(.pounds) {
            try StrengthLoadSteps.$pinned.withValue([:]) {
                try OwnedLoads.$pinned.withValue([:]) {
                    try checkScheduledDays(seed: seed, weight: Int(initialMax / 10) * 50)
                }
            }
        }
    }

    private struct Day {
        var lastLoad: Int?
        var misses = 0
    }

    private func checkReturn(_ value: AdaptiveForecast, history: [AdaptiveForecast.Session],
                             count: Int, boundary: Bool, step: String) throws {
        let pounds = value.maxPounds
        #expect(value.observations == count, "\(step)")
        #expect(value.pounds >= pounds * 0.80 && value.pounds <= pounds * 1.02, "\(step)")
        #expect(value.pounds + 1e-8 >= value.baselinePounds, "\(step)")
        #expect(value.pounds <= value.projectedPounds + 1e-8, "\(step)")
        #expect(value.uncertainty.isFinite && value.uncertainty > 0, "\(step)")
        // A sync replay brings the exact same observations twice, out of order.
        let encoded = try JSONEncoder().encode(history)
        let copy = try JSONDecoder().decode([AdaptiveForecast.Session].self, from: encoded)
        let replay = AdaptiveForecast.predict(target: "bench", maxPounds: pounds, history: history + copy.reversed(), at: value.at)
        #expect(replay == value, "\(step)")
        if boundary {
            let before = try #require(AdaptiveForecast.predict(target: "bench", maxPounds: pounds,
                                                              history: history, at: value.at.addingTimeInterval(-1)))
            #expect(abs(before.pounds - value.pounds) < pounds * 0.01, "365-day jump at \(step)")
        }
    }

    /// Isolate the cap from the shared max. Both days log exactly the same work.
    /// Only the second day's original target varies between the paired histories.
    private func checkScheduledDays(seed: Int, weight: Int) throws {
        let phone = PowerJackSeed.makeInMemoryContainer()
        let context = phone.mainContext
        let suite = "AdaptiveProgressionSoakTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let focus: [Muscle] = seed.isMultiple(of: 2) ? [.chest] : []
        let template = TemplateProgram(templateName: "Bench", workoutsPerWeek: 2, templateMuscleFocus: focus, templateType: .hypertrophy)
        let bench = Exercise(exerciseName: "Bench", exerciseEquipment: .barbell, primaryMuscleFocus: .chest, userCreated: true)
        let pullUp = Exercise(exerciseName: "Pull-up", exerciseEquipment: .bodyweight, primaryMuscleFocus: .back, userCreated: true)
        for _ in 0...1 {
            let day = template.addTemplateWorkout()
            day.addTemplateExercise(exercise: bench)
            day.addTemplateExercise(exercise: pullUp)
        }
        context.insert(template)
        let program = Program(programLengthWeeks: 4, templateProgram: template)
        context.insert(program)
        program.assignSyncIDs()
        program.start()
        let trial = seed % 100
        let skip = trial.isMultiple(of: 5)
        let highTarget = !trial.isMultiple(of: 3)
        let extra = trial.isMultiple(of: 4) && highTarget && !skip
        let streak = highTarget && !skip && !extra
        for index in 0..<5 {
            let workout = try #require(program.nextWorkout)
            for exercise in workout.liftExercises { exercise.replacePlannedWarmups([]) }
            if index == 3 && skip {
                program.skipWorkout(workout)
                continue
            }
            let at = Self.start.addingTimeInterval(Double(index / 2 * 7 + index % 2 * 4) * Self.day)
            let row = try #require(workout.workoutExercises.first)
            if index < 4 {
                let reps = index.isMultiple(of: 2) || !highTarget ? 6 : 10
                row.replacePlannedWorkingSets([(reps, weight), (reps, weight)])
            }
            if index == 1 { row.replacePlannedWarmups([(10, weight)]) }
            let before = row.workingSets.map(\.weightTenthsPlannedPounds)
            program.prepareToStart(workout, at: at, adjustForBreak: true, defaults: defaults)
            if index == 4 {
                #expect(AdaptiveReview.previousMiss(for: row, in: program) == nil)
                #expect(row.workingSets.map(\.weightTenthsPlannedPounds) == before, "Day 2 cap leaked onto day 1")
            }
            workout.startAndCascade(at: at)
            if index == 1 { row.completeSet(try #require(row.warmupSets.first), at: at.addingTimeInterval(30)) }
            if index == 3 && extra {
                // Eighteen completed reps now pass the original twenty-rep target.
                _ = try #require(row.addSet())
                #expect(row.originalWorkingVolumeValue == 20 * weight)
            }
            for exercise in workout.workoutExercises {
                for set in exercise.workingSets {
                    if exercise === row { set.weightTenthsPounds = trial == 2 ? weight : weight + 100 }
                    set.reps = 6
                    exercise.completeSet(set, at: at.addingTimeInterval(60))
                }
                exercise.addFeedback(feedback: ExerciseFeedback(repsInReserve: .two, levelOfPain: .none))
            }
            program.finishWorkout(workout)
        }

        let friday = try #require(program.nextWorkout)
        for exercise in friday.liftExercises { exercise.replacePlannedWarmups([]) }
        let row = try #require(friday.workoutExercises.first)
        let prior = AdaptiveReview.previousMiss(for: row, in: program)
        #expect((prior != nil) == streak, "Week 3, day 2. Skipped \(skip), high target \(highTarget), extra set \(extra)")
        let saved = program.programWeeks.prefix(2).map(\.syncState)
        let planned = row.workingSets.map(\.weightTenthsPlannedPounds)
        let reps = row.workingSets.map(\.repsPlanned)
        // Trial two's modest session estimate makes the preview step down once.
        // The later three-week gap cannot spend that same five-pound step again.
        if trial == 2 { #expect(row.workingSets.first?.weightTenthsPlannedPounds == weight - 50) }
        let at = Self.start.addingTimeInterval((skip ? 18 : 35) * Self.day)
        if trial == 1 {
            try reconnect(in: context, at: at, workout: friday, defaults: defaults)
        } else {
            program.prepareToStart(friday, at: at, adjustForBreak: true, defaults: defaults)
            let once = row.workingSets.map(\.weightTenthsPlannedPounds)
            program.prepareToStart(friday, at: at, adjustForBreak: true, defaults: defaults)
            #expect(row.workingSets.map(\.weightTenthsPlannedPounds) == once)
        }
        #expect(row.workingSets.map(\.repsPlanned) == reps)
        #expect((row.returnForecast != nil) == !skip)
        if trial == 2 { #expect(row.workingSets.first?.weightTenthsPlannedPounds == weight - 50) }
        if skip { #expect(row.workingSets.map(\.weightTenthsPlannedPounds) == planned) }
        if streak { #expect(row.workingSets.allSatisfy { ($0.weightTenthsPlannedPounds ?? Int.max) <= weight }) }
        let bodyweight = try #require(friday.workoutExercises.last)
        #expect(bodyweight.workingSets.allSatisfy { $0.weightTenthsPlannedPounds == nil })
        #expect(program.programWeeks.prefix(2).map(\.syncState) == saved, "Review changed saved history")
    }

    /// One real offline watch exchange per simulated lifter. Inspect both devices
    /// before the answer reaches the watch. Re-sending must leave the result intact.
    private func reconnect(in phone: ModelContext, at date: Date, workout: Workout, defaults: UserDefaults) throws {
        let watch = PowerJackSeed.makeInMemoryContainer()
        let referee = PhoneReferee(defaults: defaults)
        let replica = WatchReplica(defaults: defaults)
        let snapshot = try referee.snapshot(in: phone)
        _ = try replica.receive(snapshot, in: watch.mainContext)
        let program = try #require(try watch.mainContext.fetch(FetchDescriptor<Program>()).active)
        let copy = try #require(program.nextWorkout)
        let actions = WatchActions(replica: replica, together: false)
        actions.start(copy, in: program, at: date, adjustForBreak: true)
        let row = try #require(copy.workoutExercises.first)
        let set = try #require(row.workingSets.first)
        var entry = SetEntry(for: set, unit: .pounds)
        entry.reps = 8
        actions.log(entry, on: set, of: row, at: date.addingTimeInterval(90))
        actions.skipRemainingSets(of: copy)
        actions.rate(row, feedback: ExerciseFeedback(repsInReserve: .two, levelOfPain: .none), topSet: nil)
        actions.finish(copy, in: program)
        let pending = replica.pending
        let answer = try referee.receive(pending, in: phone)
        let logged = try #require(workout.workoutExercises.first)
        #expect(logged.workingSets.map(\.weightTenthsPlannedPounds) == row.workingSets.map(\.weightTenthsPlannedPounds))
        #expect(logged.originalWorkingVolumeValue == row.originalWorkingVolumeValue)
        #expect(logged.returnForecast == row.returnForecast)
        #expect(logged.workingSets.first?.reps == 8)
        #expect(logged.feedback?.repsInReserve == .two)
        let replay = try referee.receive(pending, in: phone)
        #expect(replay.matches(answer))
        _ = try replica.receive(replay, in: watch.mainContext)
        #expect(replica.pending.isEmpty)
        #expect(workout.syncState == copy.syncState)
    }
}
