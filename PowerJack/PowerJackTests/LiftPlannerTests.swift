//
//  LiftPlannerTests.swift
//  PowerJackTests
//
//  Strength and PowerJack programs: strength lifts run 3 warmups and 3 × 5 at 85% of their max, the max
//  updates from the average of the working sets (reps left counted on each, rising at most 1% a session), deloads drop to 70% (strength) or 2 sets (hypertrophy).
//  Weights are in pounds on 5 lb barbell steps.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct LiftPlannerTests {
    private let container = PowerJackSeed.makeInMemoryContainer()
    private var context: ModelContext { container.mainContext }

    init() throws {
        UserDefaults.standard.set(WeightUnit.pounds.rawValue, forKey: AppSettings.Key.weightUnit)
        UserDefaults.standard.removeObject(forKey: AppSettings.Key.healthStrengthSince)
        LiftingLevel.choose(.intermediate)
        try ExerciseCatalog.seed(in: container.mainContext)
    }

    // MARK: Max and week 1

    @Test("Epley's max averages every set, with the reps left (3 at most) counted on each")
    func averageOfSets() {
        let sets = [(pounds: 255.0, reps: 5), (pounds: 255.0, reps: 5), (pounds: 270.0, reps: 3)]
        #expect(LiftRules.oneRepMax(sets: sets, repsLeft: 0).map { $0.rounded() } == 297)
        #expect(LiftRules.oneRepMax(sets: sets, repsLeft: 1).map { $0.rounded() } == 306)
        // 5+ left counts as 3.
        #expect(LiftRules.oneRepMax(sets: sets, repsLeft: 5) == LiftRules.oneRepMax(sets: sets, repsLeft: 3))
    }

    @Test("A session raises the max by the level's cap, never drops it when the plan was met, and drops it when reps were missed")
    func nextMaxLimits() {
        let fives = Array(repeating: (pounds: 255.0, reps: 5), count: 3)
        #expect(LiftRules.nextMax(planned: 300, sets: fives, repsLeft: 5, metPlan: true, level: .beginner) == 309)
        #expect(LiftRules.nextMax(planned: 300, sets: fives, repsLeft: 5, metPlan: true, level: .intermediate) == 306)
        #expect(LiftRules.nextMax(planned: 300, sets: fives, repsLeft: 5, metPlan: true, level: .advanced) == 303)
        // 255 × 5 with nothing left reads as about 297.5; doing the plan holds 300.
        #expect(LiftRules.nextMax(planned: 300, sets: fives, repsLeft: 0, metPlan: true, level: .advanced) == 300)
        let short = Array(repeating: (pounds: 255.0, reps: 3), count: 3)
        #expect(LiftRules.nextMax(planned: 300, sets: short, repsLeft: 0, metPlan: false, level: .advanced).map { $0.rounded() } == 281)
        // With no planned max, the session's estimate stands.
        #expect(LiftRules.nextMax(planned: nil, sets: fives, repsLeft: 1, metPlan: true, level: .advanced).map { $0.rounded() } == 306)
    }

    @Test("From 100 to 400 lb, four sessions with any answers stay under each level's ceiling")
    func fourSessionCeiling() {
        for level in LiftingLevel.allCases {
            let ceiling = pow(1 + level.maxRiseShare, 4) + 0.0001
            for start in stride(from: 100.0, through: 400, by: 5) {
                var max = start
                for _ in 0..<4 {
                    let sets = Array(repeating: (pounds: (max * 0.85 / 5).rounded() * 5, reps: 5), count: 5)
                    max = LiftRules.nextMax(planned: max, sets: sets, repsLeft: 5, metPlan: true, level: level) ?? max
                }
                #expect(max <= start * ceiling, "\(level) from \(start)")
            }
        }
    }

    // MARK: Lifting level

    @Test("A chosen level grows with time: a beginner is intermediate a year later, advanced after 3")
    func levelGrows() throws {
        let defaults = try #require(UserDefaults(suiteName: "LiftingLevelTests"))
        defer { defaults.removePersistentDomain(forName: "LiftingLevelTests") }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        LiftingLevel.choose(.beginner, now: start, defaults: defaults)
        #expect(LiftingLevel.current(in: nil, now: start, defaults: defaults) == .beginner)
        #expect(LiftingLevel.current(in: nil, now: start.addingTimeInterval(366 * 86_400), defaults: defaults) == .intermediate)
        #expect(LiftingLevel.current(in: nil, now: start.addingTimeInterval(3 * 366 * 86_400), defaults: defaults) == .advanced)
    }

    @Test("History a year or more back sets the level without asking; less than a year asks, and unknown plans as intermediate")
    func levelFromHistory() throws {
        let defaults = try #require(UserDefaults(suiteName: "LiftingLevelHistoryTests"))
        defer { defaults.removePersistentDomain(forName: "LiftingLevelHistoryTests") }
        let now = Date.now
        #expect(!LiftingLevel.isKnown(in: context, now: now, defaults: defaults))
        #expect(LiftingLevel.current(in: context, now: now, defaults: defaults) == .intermediate)

        defaults.set(now.addingTimeInterval(-200 * 86_400).timeIntervalSince1970, forKey: AppSettings.Key.healthStrengthSince)
        #expect(!LiftingLevel.isKnown(in: context, now: now, defaults: defaults))

        // A FitNotes set from 4 years ago makes them advanced.
        let old = now.addingTimeInterval(-4 * 366 * 86_400)
        let day = old.formatted(.iso8601.year().month().day())
        let imported = ImportedSet()
        imported.trainingDay = day
        imported.exerciseKey = "barbell-deadlift"
        context.insert(imported)
        try context.save()
        #expect(LiftingLevel.isKnown(in: context, now: now, defaults: defaults))
        #expect(LiftingLevel.current(in: context, now: now, defaults: defaults) == .advanced)

        // A choice wins over history.
        LiftingLevel.choose(.beginner, now: now, defaults: defaults)
        #expect(LiftingLevel.current(in: context, now: now, defaults: defaults) == .beginner)
    }

    @Test("Week 1 of a strength program plans the deadlift from its record: 3 warmups, 3 × 5 at 85%, asks to confirm")
    func firstWeekFromRecord() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makeProgram(.strength)
        let deadlift = try slot("barbell-deadlift", in: program)
        #expect(deadlift.liftKind == .strength)
        #expect(deadlift.workingSets.map { $0.weightTenthsPlannedPounds.map { $0 / 10 } } == [255, 255, 255])
        #expect(deadlift.workingSets.allSatisfy { $0.repsPlanned == 5 })
        #expect(deadlift.warmupSets.map(\.repsPlanned) == [5, 3, 2])
        #expect(deadlift.warmupSets.map { $0.weightTenthsPlannedPounds.map { $0 / 10 } } == [125, 180, 215])
        #expect(deadlift.topSets == 0)
        #expect(deadlift.needsLiftMaxConfirmation)
        #expect(deadlift.progressionNote == "3 × 5 at 85% of your 300 lb max.")
        #expect(deadlift.liftNextSetText == "Next, 5 reps at 85% of 1 rep max")
        #expect(try slot("barbell-row", in: program).liftNextSetText == nil)
    }

    @Test("The next-set line follows the first unlogged set's typed reps and weight, and goes once all are done")
    func nextSetText() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makeProgram(.strength)
        let deadlift = try slot("barbell-deadlift", in: program)
        try #require(deadlift.workoutValue).startAndCascade()
        deadlift.confirmLiftMax(pounds: 300)
        let sets = deadlift.workingSets
        sets[0].reps = 3
        sets[0].weightTenthsPounds = 2700
        #expect(deadlift.liftNextSetText == "Next, 3 reps at 90% of 1 rep max")
        sets[0].complete()
        #expect(deadlift.liftNextSetText == "Next, 5 reps at 85% of 1 rep max")
        sets.dropFirst().forEach { $0.complete() }
        #expect(deadlift.liftNextSetText == nil)
    }

    @Test("With no max, the next-set line says how many reps to leave")
    func nextSetTextByFeel() throws {
        let program = try makeProgram(.strength)
        let deadlift = try slot("barbell-deadlift", in: program)
        deadlift.confirmLiftMax(pounds: nil)
        #expect(deadlift.liftNextSetText == "Next, 5 reps, work up to 1 rep left")
    }

    @Test("Everything that isn't a strength lift is hypertrophy: big lifts focus, the rest non focus")
    func hypertrophyKinds() throws {
        let program = try makeProgram(.strength)
        #expect(try slot("barbell-row", in: program).liftKind == .other)
        #expect(try slot("dumbbell-curl", in: program).liftKind == .other)
        #expect(try slot("dumbbell-curl", in: program).workingSets.count == 2)
    }

    @Test("Imported sets from the last 12 weeks set the starting max; older ones don't")
    func importedHistory() throws {
        let deadlift = try exercise("barbell-deadlift")
        let recent = ImportedSet()
        recent.exerciseKey = try #require(deadlift.syncKey)
        recent.trainingDay = Self.day(daysAgo: 21)
        recent.reps = 5
        recent.weightTenthsPounds = 2700
        let old = ImportedSet()
        old.exerciseKey = recent.exerciseKey
        old.trainingDay = Self.day(daysAgo: 120)
        old.reps = 5
        old.weightTenthsPounds = 4000
        context.insert(recent)
        context.insert(old)
        let program = try makeProgram(.strength)
        // 270 × 5 is a 315 lb max (Epley); 85% is 267.75, so 270.
        let slot = try slot("barbell-deadlift", in: program)
        #expect(slot.liftMaxPounds == 315)
        #expect(slot.workingSets.first?.weightTenthsPlannedPounds == 2700)
    }

    @Test("With no history the lift plans by feel and still asks; I don't know keeps it by feel")
    func noHistory() throws {
        let program = try makeProgram(.strength)
        let deadlift = try slot("barbell-deadlift", in: program)
        #expect(deadlift.liftMaxPounds == nil)
        #expect(deadlift.workingSets.allSatisfy { $0.weightTenthsPlannedPounds == nil })
        #expect(deadlift.needsLiftMaxConfirmation)
        deadlift.confirmLiftMax(pounds: nil)
        #expect(!deadlift.needsLiftMaxConfirmation)
        #expect(deadlift.progressionCode == WorkoutExercise.LiftCode.feel)
    }

    @Test("Confirming a max during the workout sets every unlogged set's weight from it")
    func confirmDuringWorkout() throws {
        let program = try makeProgram(.strength)
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        workout.startAndCascade()
        let deadlift = try slot("barbell-deadlift", in: program)
        deadlift.confirmLiftMax(pounds: 400)
        #expect(deadlift.liftMaxPounds == 400)
        #expect(deadlift.workingSets.map(\.weightTenthsPounds) == [3400, 3400, 3400])
        #expect(!deadlift.needsLiftMaxConfirmation)
    }

    @Test("Data's strength card reads the max the running program plans from, and nothing when it's by feel")
    func plannedMaxForData() throws {
        let program = try makeProgram(.strength)
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        workout.startAndCascade()
        let deadlift = try slot("barbell-deadlift", in: program)
        let key = try #require(deadlift.exercise?.syncKey)
        #expect(PlannedMax.tenthsPounds(forKey: key, in: context) == nil)
        deadlift.confirmLiftMax(pounds: 400)
        #expect(PlannedMax.tenthsPounds(forKey: key, in: context) == 4000)
    }

    // MARK: Week to week

    @Test("Two reps left lifts next week's 255 to 260; none holds it")
    func weeklyUpdate() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makeProgram(.strength)
        try finishWeek(of: program, repsLeft: 2)
        let next = try slot("barbell-deadlift", in: program, week: 1)
        // Block 1 adds a set of 5 each week.
        #expect(next.workingSets.map { $0.weightTenthsPlannedPounds.map { $0 / 10 } } == [260, 260, 260, 260])
        // Logged once, the max is settled: no question again this program.
        #expect(!next.needsLiftMaxConfirmation)

        try finishWeek(of: program, repsLeft: 0)
        let third = try slot("barbell-deadlift", in: program, week: 2)
        #expect(third.workingSets.map(\.weightTenthsPlannedPounds) == Array(repeating: 2600, count: 5))
    }

    @Test("Moderate pain holds the max even with reps left")
    func painHolds() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makeProgram(.strength)
        try finishWeek(of: program, repsLeft: 5, pain: .moderate)
        let next = try slot("barbell-deadlift", in: program, week: 1)
        #expect(next.workingSets.first?.weightTenthsPlannedPounds == 2550)
    }

    @Test("Deload weeks: strength at 70% of the max, hypertrophy on 2 sets; the week after uses the max from before")
    func deloads() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makeProgram(.strength, weeks: 10)
        #expect(ProgramBlocks.layout(weeks: 10, carry: 0) == [.build, .build, .build, .build, .deload, .build, .build, .build, .build, .deload])
        for _ in 0..<4 { try finishWeek(of: program, repsLeft: 1) }
        let buildMax = try #require(try slot("barbell-deadlift", in: program, week: 3).liftMaxPounds)

        let deload = try slot("barbell-deadlift", in: program, week: 4)
        let deloadLoad = try #require(deload.workingSets.first?.weightTenthsPlannedPounds)
        #expect(abs(Double(deloadLoad) / 10 - buildMax * 0.7) <= 5)
        #expect(deload.rirTarget == LiftRules.deloadRIRTarget)
        let lastCurls = try slot("dumbbell-curl", in: program, week: 3).workingSets.count
        #expect(try slot("dumbbell-curl", in: program, week: 4).workingSets.count == LiftRules.deloadHypertrophySets(after: lastCurls))
        #expect(deload.workingSets.count == 3)

        // Easy deload sets with lots left don't move the max.
        try finishWeek(of: program, repsLeft: 5)
        let after = try slot("barbell-deadlift", in: program, week: 5)
        let lastBuild = try slot("barbell-deadlift", in: program, week: 3)
        let expected = LiftMax.current(for: try #require(lastBuild.exercise), excluding: after)
        #expect(after.liftMaxPounds == expected)
        #expect(after.workingSets.first?.weightTenthsPlannedPounds ?? 0 > deloadLoad)
        // Block 2 keeps 3 × 5 and adds a heavier set of 3 each week, up to 2.
        #expect(after.workingSets.map(\.repsPlanned) == [5, 5, 5])
        for _ in 0..<3 { try finishWeek(of: program, repsLeft: 1) }
        let lateBlockTwo = try slot("barbell-deadlift", in: program, week: 8)
        #expect(lateBlockTwo.workingSets.map(\.repsPlanned) == [5, 5, 5, 3, 3])
        let five = try #require(lateBlockTwo.workingSets.first?.weightTenthsPlannedPounds)
        let three = try #require(lateBlockTwo.workingSets.last?.weightTenthsPlannedPounds)
        #expect(three > five)
    }

    @Test("Odd blocks add a set of 5 a week up to 5; even blocks add a set of 3 a week up to 2; deloads are 3 × 5")
    func schemes() {
        func sets(_ block: Int, _ week: Int, deload: Bool = false) -> String {
            let scheme = LiftRules.scheme(at: LiftDay(block: block, week: week, deload: deload))
            return "\(scheme.fives)x5+\(scheme.threes)x3"
        }
        #expect((1...5).map { sets(1, $0) } == ["3x5+0x3", "4x5+0x3", "5x5+0x3", "5x5+0x3", "5x5+0x3"])
        #expect((1...5).map { sets(2, $0) } == ["3x5+0x3", "3x5+1x3", "3x5+2x3", "3x5+2x3", "3x5+2x3"])
        #expect(sets(3, 2) == "4x5+0x3")
        #expect(sets(2, 4, deload: true) == "3x5+0x3")
    }

    @Test("A hypertrophy deload drops 2 sets, keeps at least 2, and keeps a lifter's lone set")
    func hypertrophyDeloadSets() {
        #expect([1, 2, 3, 4, 5].map(LiftRules.deloadHypertrophySets) == [1, 2, 2, 2, 3])
    }

    // MARK: PowerJack

    @Test("PowerJack: a main lift alternates strength and hypertrophy focus days, big pulls are focus")
    func powerJackKinds() throws {
        let template = TemplateProgram(templateName: "Jack", workoutsPerWeek: 2, templateMuscleFocus: [], templateType: .powerJack)
        let dayOne = template.addTemplateWorkout()
        for id in ["barbell-back-squat", "barbell-row", "dumbbell-curl"] { dayOne.addTemplateExercise(exercise: try exercise(id)) }
        let dayTwo = template.addTemplateWorkout()
        dayTwo.addTemplateExercise(exercise: try exercise("barbell-back-squat"))
        context.insert(template)
        let program = Program(programLengthWeeks: 4, templateProgram: template)
        try context.insertAndSave(program)
        program.start()

        #expect(try slot("barbell-back-squat", in: program).liftKind == .strength)
        #expect(try slot("barbell-row", in: program).liftKind == .focus)
        #expect(try slot("dumbbell-curl", in: program).liftKind == .other)
        #expect(try slot("barbell-back-squat", day: 1, in: program).liftKind == .focus)
    }

    @Test(
        "PowerJack alternates a main lift's days through the week: strength, hypertrophy, strength…",
        arguments: [(1, 1, 0), (2, 1, 1), (3, 2, 1), (4, 2, 2), (5, 3, 2), (6, 3, 3), (7, 4, 3)]
    )
    func powerJackAlternatingDays(days: Int, strength: Int, hypertrophy: Int) throws {
        let program = try makePowerJack(Array(repeating: ["barbell-deadlift"], count: days))
        let kinds = try (0..<days).map { try slot("barbell-deadlift", day: $0, in: program).liftKind }
        #expect(kinds.filter { $0 == .strength }.count == strength)
        #expect(kinds.filter { $0 == .focus }.count == hypertrophy)
        #expect(kinds == (0..<days).map { $0.isMultiple(of: 2) ? LiftKind.strength : .focus })
    }

    @Test("PowerJack: a main lift entered twice in one workout is strength first, then hypertrophy focus")
    func powerJackTwiceInOneDay() throws {
        let program = try makePowerJack([["barbell-deadlift", "barbell-deadlift"]])
        let workout = try #require(program.programWeeks[0].workouts.first)
        let kinds = workout.workoutExercises.filter { $0.exercise?.catalogID == "barbell-deadlift" }.map(\.liftKind)
        #expect(kinds == [.strength, .focus])
    }

    @Test("A heavy hypertrophy day after a strength day can't lift the max past the level's cap")
    func hypertrophyDayKeepsCap() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makePowerJack([["barbell-deadlift"], ["barbell-deadlift"]])
        #expect(try slot("barbell-deadlift", day: 1, in: program).liftKind == .focus)
        // Strength day: as planned, nothing left.
        try finishNextWorkout(of: program, repsLeft: 0)
        let planned = try #require(try slot("barbell-deadlift", in: program).liftMaxPounds)
        // Hypertrophy day: far heavier than the max allows (330 × 8 reads as about 418).
        try finishNextWorkout(of: program, repsLeft: 3, sets: (pounds: 330, reps: 8))

        let max = try #require(LiftMax.current(for: try exercise("barbell-deadlift")))
        #expect(max >= planned)
        #expect(max <= planned * (1 + LiftingLevel.intermediate.maxRiseShare) + 0.001)
        // Next week's strength day plans from the capped max.
        let next = try slot("barbell-deadlift", in: program, week: 1)
        #expect(next.liftKind == .strength)
        #expect(try #require(next.liftMaxPounds) <= planned * (1 + LiftingLevel.intermediate.maxRiseShare) + 0.001)
    }

    @Test("With no strength session yet, the max is still the best recent set")
    func noStrengthSessionFallback() throws {
        let program = try makePowerJack([["barbell-row"]])
        #expect(try slot("barbell-row", in: program).liftKind == .focus)
        try finishNextWorkout(of: program, repsLeft: 1, sets: (pounds: 200, reps: 8))
        // 200 × 8 with 1 left on the last set reads as 200 × 9.
        #expect(LiftMax.current(for: try exercise("barbell-row")) == LiftRules.oneRepMax(pounds: 200, reps: 9))
    }

    @Test("Strength programs run a lift trained twice a week as strength both times")
    func strengthTwiceAWeek() throws {
        let template = TemplateProgram(templateName: "Strong", workoutsPerWeek: 2, templateMuscleFocus: [], templateType: .strength)
        template.addTemplateWorkout().addTemplateExercise(exercise: try exercise("barbell-back-squat"))
        template.addTemplateWorkout().addTemplateExercise(exercise: try exercise("barbell-back-squat"))
        context.insert(template)
        let program = Program(programLengthWeeks: 4, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        #expect(try slot("barbell-back-squat", day: 0, in: program).liftKind == .strength)
        #expect(try slot("barbell-back-squat", day: 1, in: program).liftKind == .strength)
    }

    // MARK: Rules update in week 1

    @Test("A rules update replans a Strength program's week 1 days not started with lift rules; the finished day stays")
    func strengthFirstWeekRulesUpdate() throws {
        try checkFirstWeekRulesUpdate(.strength)
    }

    @Test("A rules update replans a PowerJack program's week 1 days not started with lift rules; the finished day stays")
    func powerJackFirstWeekRulesUpdate() throws {
        try checkFirstWeekRulesUpdate(.powerJack)
    }

    @Test("A rules update in week 1 keeps an exercise changed by hand and replans the rest of its day")
    func firstWeekRulesUpdateKeepsHandChanges() throws {
        logRecord("barbell-deadlift", pounds: 300)
        let program = try makeProgram(.strength)
        writeOldFirstWeek(of: program)
        let deadlift = try slot("barbell-deadlift", in: program)
        _ = deadlift.addSet()
        deadlift.noteHandChange()
        let workout = try #require(deadlift.workoutValue)
        let handPlan = try #require(workout.planSummary.first)
        program.rulesVersionValue = 3

        Program.updateAllToCurrentRules(in: context)

        #expect(workout.planSummary.first == handPlan)
        #expect(try slot("barbell-row", in: program).progressionCode == WorkoutExercise.LiftCode.other)
        #expect(try slot("dumbbell-curl", in: program).progressionCode == WorkoutExercise.LiftCode.other)
        #expect(program.rulesVersion == ProgressionRulesVersion.current)
    }

    /// A 2-day program of `type` whose week 1 was written by the planner it had before lift rules, with day 1
    /// finished. After the update, day 2 plans its deadlift from its record and asks to confirm it.
    private func checkFirstWeekRulesUpdate(_ type: TemplateType) throws {
        logRecord("barbell-deadlift", pounds: 300)
        let template = TemplateProgram(templateName: "Old", workoutsPerWeek: 2, templateMuscleFocus: [], templateType: type)
        let dayOne = template.addTemplateWorkout()
        for id in ["barbell-bench-press", "dumbbell-curl"] { dayOne.addTemplateExercise(exercise: try exercise(id)) }
        let dayTwo = template.addTemplateWorkout()
        for id in ["barbell-deadlift", "barbell-row"] { dayTwo.addTemplateExercise(exercise: try exercise(id)) }
        context.insert(template)
        let program = Program(programLengthWeeks: 4, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        writeOldFirstWeek(of: program)
        let deadlift = try slot("barbell-deadlift", day: 1, in: program)
        #expect(deadlift.progressionCode?.hasPrefix(WorkoutExercise.LiftCode.prefix) != true)

        let finishedDay = try #require(program.nextWorkout)
        finishedDay.startAndCascade()
        for workoutExercise in finishedDay.workoutExercises {
            for set in workoutExercise.workingSets {
                set.weightTenthsPounds = set.weightTenthsPlannedPounds ?? 1000
                set.reps = set.repsPlanned ?? 8
                workoutExercise.completeSet(set)
            }
            workoutExercise.addFeedback(feedback: ExerciseFeedback(repsInReserve: .two, levelOfPain: .none))
        }
        program.finishWorkout(finishedDay)
        let finished = finishedDay.planSummary
        let finishedReps = finishedDay.workoutExercises.flatMap(\.workingSets).map(\.reps)
        program.rulesVersionValue = 3

        Program.updateAllToCurrentRules(in: context)

        #expect(finishedDay.planSummary == finished)
        #expect(finishedDay.workoutExercises.flatMap(\.workingSets).map(\.reps) == finishedReps)
        #expect(deadlift.liftKind == .strength)
        #expect(deadlift.progressionCode == WorkoutExercise.LiftCode.ask)
        #expect(deadlift.needsLiftMaxConfirmation)
        #expect(deadlift.workingSets.map { $0.weightTenthsPlannedPounds.map { $0 / 10 } } == [255, 255, 255])
        let row = try slot("barbell-row", day: 1, in: program)
        #expect(row.progressionCode?.hasPrefix(WorkoutExercise.LiftCode.prefix) == true)
        #expect(row.liftKind != .strength)
        #expect(program.rulesVersion == ProgressionRulesVersion.current)
    }

    /// Writes week 1 again as the planners Strength and PowerJack programs used before lift rules left it.
    /// The old PowerJack engine is gone, so its week is written by hand: its reason code ("blockStart") and
    /// 2 × 8 at 100 lb on every row.
    private func writeOldFirstWeek(of program: Program) {
        let week = program.programWeeks[0]
        for workoutExercise in week.workouts.flatMap(\.liftExercises) { workoutExercise.clearPlannedProgression() }
        switch program.templateType {
        case .powerJack:
            for workoutExercise in week.workouts.flatMap(\.liftExercises) {
                workoutExercise.replacePlannedWorkingSets([(8, 1000), (8, 1000)])
                workoutExercise.setProgression(rirTarget: 2, code: "blockStart", note: nil)
            }
        case .strength, .hypertrophy: StrengthPlanner.setUpFirstWeek(week, in: program)
        }
    }

    // MARK: Helpers

    private func makeProgram(_ type: TemplateType, weeks: Int = 4) throws -> Program {
        let template = TemplateProgram(templateName: "Pull", workoutsPerWeek: 1, templateMuscleFocus: [], templateType: type)
        let day = template.addTemplateWorkout()
        for id in ["barbell-deadlift", "barbell-row", "dumbbell-curl"] {
            day.addTemplateExercise(exercise: try exercise(id))
        }
        context.insert(template)
        let program = Program(programLengthWeeks: weeks, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        return program
    }

    /// A PowerJack program with one workout per entry of `days`, each holding those exercises in order.
    private func makePowerJack(_ days: [[String]], weeks: Int = 4) throws -> Program {
        let template = TemplateProgram(templateName: "Jack", workoutsPerWeek: days.count, templateMuscleFocus: [], templateType: .powerJack)
        for ids in days {
            let day = template.addTemplateWorkout()
            for id in ids { day.addTemplateExercise(exercise: try exercise(id)) }
        }
        context.insert(template)
        let program = Program(programLengthWeeks: weeks, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        return program
    }

    /// Logs the program's next workout: every working set at `sets` when given, else at its planned weight
    /// (30 lb when none) and reps, with `repsLeft` on each exercise's feedback.
    private func finishNextWorkout(of program: Program, repsLeft: Int, sets: (pounds: Double, reps: Int)? = nil) throws {
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        workout.startAndCascade()
        for workoutExercise in workout.workoutExercises {
            if workoutExercise.needsLiftMaxConfirmation {
                workoutExercise.confirmLiftMax(pounds: workoutExercise.liftMaxPounds)
            }
            for set in workoutExercise.workingSets {
                if let sets {
                    set.weightTenthsPounds = Int(sets.pounds * 10)
                    set.reps = sets.reps
                } else {
                    set.weightTenthsPounds = set.weightTenthsPounds ?? set.weightTenthsPlannedPounds ?? 300
                    set.reps = set.repsPlanned ?? 8
                }
                workoutExercise.completeSet(set)
            }
            let left = try #require(RepsInReserve(rawValue: repsLeft))
            workoutExercise.addFeedback(feedback: ExerciseFeedback(repsInReserve: left, levelOfPain: .none))
        }
        program.finishWorkout(workout)
        try context.save()
    }

    private static func day(daysAgo: Int) -> String {
        let date = Date.now.addingTimeInterval(-Double(daysAgo) * 86_400)
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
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

    /// Logs every workout of the current week at its planned weights (30 lb when none), every planned rep, and
    /// `repsLeft` on each exercise's feedback.
    private func finishWeek(of program: Program, repsLeft: Int, pain: LevelOfPain = .none) throws {
        let week = try #require(program.nextWorkout.flatMap { program.programWeek(containing: $0) })
        while let workout = program.nextWorkout, program.programWeek(containing: workout) === week {
            program.prepareToStart(workout)
            workout.startAndCascade()
            for workoutExercise in workout.workoutExercises {
                if workoutExercise.needsLiftMaxConfirmation {
                    workoutExercise.confirmLiftMax(pounds: workoutExercise.liftMaxPounds)
                }
                for set in workoutExercise.workingSets {
                    set.weightTenthsPounds = set.weightTenthsPounds ?? set.weightTenthsPlannedPounds ?? 300
                    set.reps = set.repsPlanned ?? 8
                    workoutExercise.completeSet(set)
                }
                let left = try #require(RepsInReserve(rawValue: repsLeft))
                workoutExercise.addFeedback(feedback: ExerciseFeedback(repsInReserve: left, levelOfPain: pain))
            }
            program.finishWorkout(workout)
            try context.save()
        }
    }
}
