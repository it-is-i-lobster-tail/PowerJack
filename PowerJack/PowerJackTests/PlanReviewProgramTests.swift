//
//  PlanReviewProgramTests.swift
//  PowerJackTests
//
//  Three weeks of a two-day program, with day 2 missing its target or not, then a break.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct PlanReviewProgramTests {
    private static let day = 86_400.0
    private static let start = Date(timeIntervalSinceReferenceDate: 600_000_000)

    /// Both days log the same work. Only day 2's target varies: every third trial can meet it, every fifth skips
    /// a day 2 and every fourth adds a set that makes up the volume.
    @Test("Two misses on day 2 limit day 2 alone, once, through a preview, a break and a sync", arguments: 1...15)
    func scheduledDays(trial: Int) throws {
        try WeightUnit.$pinned.withValue(.pounds) {
            try StrengthLoadSteps.$pinned.withValue([:]) {
                try OwnedLoads.$pinned.withValue([:]) { try run(trial, weight: 1000) }
            }
        }
    }

    private func run(_ trial: Int, weight: Int) throws {
        let phone = PowerJackSeed.makeInMemoryContainer()
        let context = phone.mainContext
        let suite = "PlanReviewProgramTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let focus: [Muscle] = trial.isMultiple(of: 2) ? [.chest] : []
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
                #expect(PlanReview.previousMiss(for: row, in: program) == nil)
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
        let prior = PlanReview.previousMiss(for: row, in: program)
        #expect((prior != nil) == streak, "Week 3, day 2. Skipped \(skip), high target \(highTarget), extra set \(extra)")
        let saved = program.programWeeks.prefix(2).map(\.syncState)
        let planned = row.workingSets.map(\.weightTenthsPlannedPounds)
        let reps = row.workingSets.map(\.repsPlanned)
        // Trial two's modest session estimate makes the preview step down once.
        // The later three-week gap cannot spend that same five-pound step again.
        if trial == 2 { #expect(row.workingSets.first?.weightTenthsPlannedPounds == weight - 50) }
        let at = Self.start.addingTimeInterval((skip ? 18 : 36) * Self.day)
        if trial == 1 {
            try reconnect(in: context, at: at, workout: friday, defaults: defaults)
        } else {
            program.prepareToStart(friday, at: at, adjustForBreak: true, defaults: defaults)
            let once = row.workingSets.map(\.weightTenthsPlannedPounds)
            program.prepareToStart(friday, at: at, adjustForBreak: true, defaults: defaults)
            #expect(row.workingSets.map(\.weightTenthsPlannedPounds) == once)
        }
        #expect(row.workingSets.map(\.repsPlanned) == reps)
        #expect((row.backFromBreakValue != nil) == !skip)
        if trial == 2 { #expect(row.workingSets.first?.weightTenthsPlannedPounds == weight - 50) }
        if skip { #expect(row.workingSets.map(\.weightTenthsPlannedPounds) == planned) }
        if streak { #expect(row.workingSets.allSatisfy { ($0.weightTenthsPlannedPounds ?? Int.max) <= weight }) }
        let bodyweight = try #require(friday.workoutExercises.last)
        #expect(bodyweight.workingSets.allSatisfy { $0.weightTenthsPlannedPounds == nil })
        #expect(program.programWeeks.prefix(2).map(\.syncState) == saved, "Review changed saved history")
    }

    /// A real offline watch exchange. Inspect both devices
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
        #expect(logged.backFromBreakValue == row.backFromBreakValue)
        #expect(logged.workingSets.first?.reps == 8)
        #expect(logged.feedback?.repsInReserve == .two)
        let replay = try referee.receive(pending, in: phone)
        #expect(replay.matches(answer))
        _ = try replica.receive(replay, in: watch.mainContext)
        #expect(replica.pending.isEmpty)
        #expect(workout.syncState == copy.syncState)
    }
}
