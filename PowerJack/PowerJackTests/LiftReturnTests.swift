//
//  LiftReturnTests.swift
//  PowerJackTests
//
//  A lift back after 14 days or more without a working set of that exact exercise. Yes on Start plans it from
//  its max less a time-only decline (3% at 14 days up to 15% at 90), on the usual strength percentages and load
//  steps; hypertrophy lifts keep their sets and reps on lighter weights. No starts it as planned.
//  Weights are in pounds on 5 lb barbell steps.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct LiftReturnTests {
    private let container = PowerJackSeed.makeInMemoryContainer()
    private var context: ModelContext { container.mainContext }
    private let oneDay: TimeInterval = 86_400

    init() throws {
        UserDefaults.standard.set(WeightUnit.pounds.rawValue, forKey: AppSettings.Key.weightUnit)
        UserDefaults.standard.removeObject(forKey: AppSettings.Key.healthStrengthSince)
        LiftingLevel.choose(.intermediate)
        try ExerciseCatalog.seed(in: container.mainContext)
    }

    // MARK: The decline

    @Test("The time-only decline is 3% at 14 days, grows to 15% at 90 days and stops there; none under 14 days")
    func declineCurve() {
        #expect(LiftReturn.declineShare(days: 13.99) == 0)
        #expect(abs(LiftReturn.declineShare(days: 14) - 0.03) < 1e-9)
        #expect(abs(LiftReturn.declineShare(days: 52) - 0.09) < 1e-9)
        #expect(abs(LiftReturn.declineShare(days: 90) - 0.15) < 1e-9)
        #expect(LiftReturn.declineShare(days: 400) == LiftReturn.fullDecline)
        let shares = stride(from: 14.0, through: 120, by: 1).map(LiftReturn.declineShare)
        #expect(shares == shares.sorted())
    }

    @Test("Evidence that held keeps the max, rising evidence allows part of the gain up to the level's cap, falling or no evidence takes the decline")
    func evidence() {
        let gap = LiftReturn.Gap(lastWork: .now, days: 42)
        let decline = 1 - LiftReturn.declineShare(days: 42)
        #expect(LiftReturn.factor(after: gap, level: .intermediate) == decline)
        #expect(LiftReturn.factor(after: gap, evidence: .init(change: 0, confidence: 1), level: .intermediate) == 1)
        // Half of a projected 2% reaches the first session.
        #expect(abs(LiftReturn.factor(after: gap, evidence: .init(change: 0.02, confidence: 1), level: .intermediate) - 1.01) < 1e-9)
        // A projected 10% is capped at an intermediate's 2%.
        #expect(abs(LiftReturn.factor(after: gap, evidence: .init(change: 0.10, confidence: 1), level: .intermediate) - 1.02) < 1e-9)
        #expect(LiftReturn.factor(after: gap, evidence: .init(change: -0.05, confidence: 1), level: .intermediate) == decline)
        #expect(LiftReturn.factor(after: gap, evidence: .init(change: 0.04, confidence: 0), level: .intermediate) == decline)
        // Half confidence in a lift that held lands halfway between the decline and maintenance.
        #expect(abs(LiftReturn.factor(after: gap, evidence: .init(change: 0, confidence: 0.5), level: .intermediate) - (decline + 1) / 2) < 1e-9)
    }

    @Test("The question names the gap in weeks")
    func question() {
        #expect(LiftReturn.title == "It’s been a while")
        #expect(LiftReturn.question(weeks: 3) == "Should weights be adjusted for your 3 week gap since your last workout?")
    }

    // MARK: The gap

    @Test("A return needs 14 days since the last working set: just under doesn't count, exactly 14 and more do")
    func boundaries() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makeProgram(.strength)
        try finishNextWorkout(of: program)
        let last = try #require(LiftReturn.lastDirectWork(of: try exercise("barbell-deadlift")))
        let next = try slot("barbell-deadlift", in: program, week: 1)
        let workout = try #require(next.workoutValue)

        #expect(LiftReturn.gap(for: next, at: last.addingTimeInterval(14 * oneDay - 60)) == nil)
        #expect(LiftReturn.gap(for: next, at: last.addingTimeInterval(14 * oneDay))?.days == 14)
        #expect(LiftReturn.gap(for: next, at: last.addingTimeInterval(14 * oneDay + 60)) != nil)
        #expect(LiftReturn.promptWeeks(for: workout, at: last.addingTimeInterval(14 * oneDay - 60)) == nil)
        #expect(LiftReturn.promptWeeks(for: workout, at: last.addingTimeInterval(14 * oneDay)) == 2)
        #expect(LiftReturn.promptWeeks(for: workout, at: last.addingTimeInterval(36 * oneDay)) == 5)
    }

    @Test("Only working sets of the exact exercise count: a later warmup or another lift doesn't end the gap")
    func warmupsAndOtherLiftsDontCount() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makeProgram(.strength)
        let workout = try #require(program.nextWorkout)
        let start = Date.now.addingTimeInterval(60)
        let later = start.addingTimeInterval(20 * oneDay)
        program.prepareToStart(workout, at: start)
        workout.startAndCascade(at: start)
        for workoutExercise in workout.workoutExercises {
            if workoutExercise.needsLiftMaxConfirmation {
                workoutExercise.confirmLiftMax(pounds: workoutExercise.liftMaxPounds)
            }
            let isDeadlift = workoutExercise.exercise?.catalogID == "barbell-deadlift"
            if isDeadlift, let warmup = workoutExercise.warmupSets.first {
                warmup.weightTenthsPounds = warmup.weightTenthsPlannedPounds
                warmup.reps = warmup.repsPlanned
                workoutExercise.completeSet(warmup, at: later)
            }
            for set in workoutExercise.workingSets {
                set.weightTenthsPounds = set.weightTenthsPounds ?? set.weightTenthsPlannedPounds ?? 1000
                set.reps = set.repsPlanned ?? 10
                workoutExercise.completeSet(set, at: isDeadlift ? start : later)
            }
        }
        program.finishWorkout(workout)

        #expect(LiftReturn.lastDirectWork(of: try exercise("barbell-deadlift")) == start)
        #expect(LiftReturn.lastDirectWork(of: try exercise("barbell-row")) == later)
    }

    @Test("The latest working set counts across scheduled days, programs and hypertrophy work")
    func acrossDaysAndPrograms() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let start = Date.now.addingTimeInterval(60)
        let program = try makePowerJack([["barbell-deadlift"], ["barbell-deadlift"]])
        #expect(try slot("barbell-deadlift", day: 1, in: program).liftKind == .focus)
        try finishNextWorkout(of: program, at: start)
        // Day 2's hypertrophy deadlift, 20 days later.
        let hypertrophyDay = start.addingTimeInterval(20 * oneDay)
        try finishNextWorkout(of: program, at: hypertrophyDay)
        let deadlift = try exercise("barbell-deadlift")
        #expect(LiftReturn.lastDirectWork(of: deadlift) == hypertrophyDay)

        let strengthDay = try slot("barbell-deadlift", in: program, week: 1)
        #expect(strengthDay.liftKind == .strength)
        #expect(LiftReturn.gap(for: strengthDay, at: hypertrophyDay.addingTimeInterval(13 * oneDay)) == nil)
        #expect(LiftReturn.gap(for: strengthDay, at: hypertrophyDay.addingTimeInterval(14 * oneDay)) != nil)

        // A deadlift in another program later still ends the gap.
        let other = try makeProgram(.strength, ids: ["barbell-deadlift"])
        let otherDay = hypertrophyDay.addingTimeInterval(10 * oneDay)
        try finishNextWorkout(of: other, at: otherDay)
        #expect(LiftReturn.lastDirectWork(of: deadlift) == otherDay)
        #expect(LiftReturn.gap(for: strengthDay, at: hypertrophyDay.addingTimeInterval(14 * oneDay)) == nil)
    }

    // MARK: Starting

    @Test("Yes on Start plans a strength lift from its max less the decline, on its usual percentages and steps; No keeps it")
    func strengthReturn() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makeProgram(.strength)
        try finishNextWorkout(of: program)
        let deadlift = try exercise("barbell-deadlift")
        let back = try #require(LiftReturn.lastDirectWork(of: deadlift)).addingTimeInterval(42 * oneDay)
        let next = try slot("barbell-deadlift", in: program, week: 1)
        let workout = try #require(next.workoutValue)
        let max = try #require(LiftMax.current(for: deadlift, excluding: next, now: back))

        program.prepareToStart(workout, at: back)
        #expect(next.liftMaxPounds == max)

        LiftReturn.$adjusting.withValue(true) { program.prepareToStart(workout, at: back) }
        let adjusted = max * (1 - LiftReturn.declineShare(days: 42))
        #expect(abs((next.liftMaxPounds ?? 0) - adjusted) < 0.001)
        let plan = LiftPlanner.strengthPlan(maxPounds: adjusted, at: LiftPlanner.position(of: next.programWeek, in: program), exercise: deadlift)
        #expect(next.workingSets.map(\.weightTenthsPlannedPounds) == plan.working.map(\.weightTenthsPounds))
        #expect(next.workingSets.map(\.repsPlanned) == plan.working.map(\.reps))
        #expect(next.warmupSets.map(\.weightTenthsPlannedPounds) == plan.warmups.map(\.weightTenthsPounds))

        // Starting the same plan again doesn't take the decline twice.
        LiftReturn.$adjusting.withValue(true) { program.prepareToStart(workout, at: back) }
        #expect(abs((next.liftMaxPounds ?? 0) - adjusted) < 0.001)
        #expect(next.workingSets.map(\.weightTenthsPlannedPounds) == plan.working.map(\.weightTenthsPounds))
    }

    @Test("Yes on Start moves a hypertrophy lift's weights by the decline, keeping its sets and reps, and never twice")
    func hypertrophyReturn() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makeProgram(.strength)
        try finishNextWorkout(of: program)
        let barbellRow = try exercise("barbell-row")
        let back = try #require(LiftReturn.lastDirectWork(of: barbellRow)).addingTimeInterval(42 * oneDay)
        let row = try slot("barbell-row", in: program, week: 1)
        let workout = try #require(row.workoutValue)
        let reps = row.workoutSets.map(\.repsPlanned)
        let weights = row.workoutSets.map(\.weightTenthsPlannedPounds)
        try #require(weights.contains { ($0 ?? 0) > 0 })

        program.prepareToStart(workout, at: back)
        #expect(row.workoutSets.map(\.weightTenthsPlannedPounds) == weights)

        let factor = 1 - LiftReturn.declineShare(days: 42)
        let expected = weights.map { $0.map { scaled($0, by: factor, for: barbellRow) } }
        for _ in 0..<2 {
            LiftReturn.$adjusting.withValue(true) { program.prepareToStart(workout, at: back) }
            #expect(row.workoutSets.map(\.repsPlanned) == reps)
            #expect(row.workoutSets.map(\.weightTenthsPlannedPounds) == expected)
        }
        #expect(row.workingSets.compactMap(\.weightTenthsPlannedPounds).reduce(0, +) < weights.compactMap(\.self).reduce(0, +))
    }

    @Test("Day 2, weeks after Day 1 of the same week, is adjusted on Start")
    func laterDayOfTheWeek() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makePowerJack([["barbell-deadlift"], ["barbell-deadlift"]])
        try finishNextWorkout(of: program)
        let deadlift = try exercise("barbell-deadlift")
        let back = try #require(LiftReturn.lastDirectWork(of: deadlift)).addingTimeInterval(30 * oneDay)
        let dayTwo = try slot("barbell-deadlift", day: 1, in: program)
        let workout = try #require(dayTwo.workoutValue)
        #expect(program.nextWorkout === workout)
        #expect(LiftReturn.promptWeeks(for: workout, at: back) == 4)

        LiftReturn.$adjusting.withValue(true) { program.prepareToStart(workout, at: back) }
        let suggested = try #require(StartingWeights.plan(for: deadlift, excluding: dayTwo))
        let factor = 1 - LiftReturn.declineShare(days: 30)
        #expect(dayTwo.workingSets.allSatisfy { $0.weightTenthsPlannedPounds == scaled(suggested.working, by: factor, for: deadlift) })
        #expect(dayTwo.workingSets.allSatisfy { ($0.weightTenthsPlannedPounds ?? .max) < suggested.working })
    }

    @Test("A hypertrophy lift changed by hand keeps its weights")
    func handChangesStay() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makeProgram(.strength)
        try finishNextWorkout(of: program)
        let back = try #require(LiftReturn.lastDirectWork(of: try exercise("barbell-row"))).addingTimeInterval(42 * oneDay)
        let row = try slot("barbell-row", in: program, week: 1)
        _ = row.addSet()
        row.noteHandChange()
        let weights = row.workoutSets.map(\.weightTenthsPlannedPounds)
        let workout = try #require(row.workoutValue)

        LiftReturn.$adjusting.withValue(true) { program.prepareToStart(workout, at: back) }
        #expect(row.workoutSets.map(\.weightTenthsPlannedPounds) == weights)
    }

    @Test("A max entered after the last session wins: no question and no decline")
    func enteredMaxWins() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makeProgram(.strength, ids: ["barbell-deadlift"])
        try finishNextWorkout(of: program)
        let deadlift = try exercise("barbell-deadlift")
        let last = try #require(LiftReturn.lastDirectWork(of: deadlift))
        deadlift.enterMax(pounds: 350, at: last.addingTimeInterval(oneDay))
        let back = last.addingTimeInterval(42 * oneDay)
        let next = try slot("barbell-deadlift", in: program, week: 1)
        let workout = try #require(next.workoutValue)

        #expect(LiftReturn.promptWeeks(for: workout, at: back) == nil)
        LiftReturn.$adjusting.withValue(true) { program.prepareToStart(workout, at: back) }
        #expect(next.liftMaxPounds == 350)
    }

    @Test("A lift never done before starts as it always has: no question, planned from its record and asking to confirm")
    func firstUse() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makeProgram(.strength)
        let workout = try #require(program.nextWorkout)
        let deadlift = try slot("barbell-deadlift", in: program)
        #expect(LiftReturn.lastDirectWork(of: try exercise("barbell-deadlift")) == nil)
        #expect(LiftReturn.promptWeeks(for: workout, at: .now.addingTimeInterval(60 * oneDay)) == nil)

        LiftReturn.$adjusting.withValue(true) { program.prepareToStart(workout) }
        #expect(abs((deadlift.liftMaxPounds ?? 0) - 300) < 0.001)
        #expect(deadlift.needsLiftMaxConfirmation)
    }

    @Test("Adjusting leaves the lift's max and rep maxes as they were")
    func personalBestsStay() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makeProgram(.strength)
        try finishNextWorkout(of: program)
        let deadlift = try exercise("barbell-deadlift")
        let back = try #require(LiftReturn.lastDirectWork(of: deadlift)).addingTimeInterval(42 * oneDay)
        let workout = try #require(try slot("barbell-deadlift", in: program, week: 1).workoutValue)
        let max = LiftMax.current(for: deadlift, now: back)
        let repMaxes = RepMaxes(for: deadlift, now: back)

        LiftReturn.$adjusting.withValue(true) { program.prepareToStart(workout, at: back) }
        #expect(LiftMax.current(for: deadlift, now: back) == max)
        let after = RepMaxes(for: deadlift, now: back)
        #expect(after.oneRepMax == repMaxes.oneRepMax)
        #expect(after.rows == repMaxes.rows)
    }

    // MARK: Helpers

    /// `tenths` moved by `factor` onto `exercise`'s load steps, as the return moves a hypertrophy set.
    private func scaled(_ tenths: Int, by factor: Double, for exercise: Exercise) -> Int {
        var kilograms = Double(tenths) / 10 * factor * WeightUnit.kilogramsPerPound
        if let grid = LoadGrid(exercise: exercise) { kilograms = Swift.max(grid.share(kilograms), grid.minimumKilograms) }
        return WeightUnit.tenthsPounds(fromKilograms: kilograms)
    }

    private func makeProgram(_ type: TemplateType, ids: [String] = ["barbell-deadlift", "barbell-row", "dumbbell-curl"]) throws -> Program {
        let template = TemplateProgram(templateName: "Pull", workoutsPerWeek: 1, templateMuscleFocus: [], templateType: type)
        let day = template.addTemplateWorkout()
        for id in ids { day.addTemplateExercise(exercise: try exercise(id)) }
        context.insert(template)
        let program = Program(programLengthWeeks: 4, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        return program
    }

    /// A PowerJack program with one workout per entry of `days`, each holding those exercises in order.
    private func makePowerJack(_ days: [[String]]) throws -> Program {
        let template = TemplateProgram(templateName: "Jack", workoutsPerWeek: days.count, templateMuscleFocus: [], templateType: .powerJack)
        for ids in days {
            let day = template.addTemplateWorkout()
            for id in ids { day.addTemplateExercise(exercise: try exercise(id)) }
        }
        context.insert(template)
        let program = Program(programLengthWeeks: 4, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        return program
    }

    /// Logs the program's next workout at `date`: every working set at its planned weight (100 lb when none) and
    /// reps (10 when none), with 1 rep left. A max to confirm is confirmed now, before the sets.
    private func finishNextWorkout(of program: Program, at date: Date = .now.addingTimeInterval(60)) throws {
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout, at: date)
        workout.startAndCascade(at: date)
        let left = try #require(RepsInReserve(rawValue: 1))
        for workoutExercise in workout.workoutExercises {
            if workoutExercise.needsLiftMaxConfirmation {
                workoutExercise.confirmLiftMax(pounds: workoutExercise.liftMaxPounds)
            }
            for set in workoutExercise.workingSets {
                set.weightTenthsPounds = set.weightTenthsPounds ?? set.weightTenthsPlannedPounds ?? 1000
                set.reps = set.repsPlanned ?? 10
                workoutExercise.completeSet(set, at: date)
            }
            workoutExercise.addFeedback(feedback: ExerciseFeedback(repsInReserve: left, levelOfPain: .none))
        }
        program.finishWorkout(workout)
        try context.save()
    }

    private func logRecord(_ id: String, pounds: Double) {
        var record = StrengthLiftRecord(e1rmKg: pounds * WeightUnit.kilogramsPerPound, calibrationWeeksLeft: 0)
        record.lastTrained = .now.addingTimeInterval(-3 * 86_400)
        var state = StrengthState()
        state[id] = record
        context.insert(StrengthLog(date: .now.addingTimeInterval(-86_400), state: state))
    }

    private func exercise(_ id: String) throws -> Exercise {
        try #require(try context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.catalogID == id })).first)
    }

    private func slot(_ id: String, day: Int = 0, in program: Program, week: Int = 0) throws -> WorkoutExercise {
        let workout = try #require(program.programWeeks[week].workouts.first { $0.order == day })
        return try #require(workout.workoutExercises.first { $0.exercise?.catalogID == id })
    }
}
