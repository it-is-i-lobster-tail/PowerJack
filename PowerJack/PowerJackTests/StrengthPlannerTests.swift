//
//  StrengthPlannerTests.swift
//  PowerJackTests
//
//  Strengthen programs end to end: week 1, logging, the week's close and the next week's plan,
//  lift records carrying over, breaks, pain and the miss rule. Weights are in pounds: 5 lb steps on a 45 lb bar.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
@Suite(.disabled("Strength and PowerJack programs use LiftPlanner since Dec 2026; this engine is no longer wired to programs."))
struct StrengthPlannerTests {
    private let container = PowerJackSeed.makeInMemoryContainer()
    private var context: ModelContext { container.mainContext }

    init() throws {
        // Every suite that sets the unit sets pounds, so tests running side by side agree.
        UserDefaults.standard.set(WeightUnit.pounds.rawValue, forKey: AppSettings.Key.weightUnit)
        try ExerciseCatalog.seed(in: container.mainContext)
    }

    @Test("Week 1 plans priority lifts by feel: a top set and 3 back-offs at the slot's reps, with the reps-left aim")
    func firstWeekByFeel() throws {
        let program = try makeProgram()
        let squat = try slot("barbell-back-squat", day: 0, in: program)
        #expect(squat.topSets == 1)
        #expect(squat.workingSets.count == 4)
        #expect(squat.workingSets.allSatisfy { $0.repsPlanned == 3 && $0.weightTenthsPlannedPounds == nil })
        #expect(squat.rirTarget == 2)
        #expect(squat.progressionNote == "Top set: work up to a weight you could lift 5 times. Do 3. Back-off sets follow from it.")

        // The squat's second slot of the week is the moderate one; curls stay a double progression.
        let moderate = try slot("barbell-back-squat", day: 1, in: program)
        #expect(moderate.workingSets.map(\.repsPlanned) == [5, 5, 5, 5])
        #expect(moderate.rirTarget == 3)
        let curl = try slot("dumbbell-curl", day: 1, in: program)
        #expect(curl.workingSets.count == 2)
        #expect(curl.rirTarget == nil)
        #expect(curl.topSets == 0)
    }

    @Test("Rating a by-feel top set fills in its back-offs from the weight lifted (5.10)")
    func topSetRatingSetsBackOffs() throws {
        let program = try makeProgram()
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        workout.startAndCascade()
        let squat = try slot("barbell-back-squat", day: 0, in: program)
        let top = try #require(squat.workingSets.first)
        top.weightTenthsPounds = 3000
        top.reps = 3
        squat.completeSet(top)
        #expect(squat.needsTopSetRating)

        // On target (2 left): 92% of 300 lb is 276, so 275.
        squat.rateTopSets(.two)
        #expect(squat.workingSets.dropFirst().map { $0.weightTenthsPounds?.pounds } == [275, 275, 275])
        #expect(!squat.needsTopSetRating)
    }

    @Test("An easy top set raises the planned back-offs and a hard one lowers them, but not ones already changed (5.10)")
    func topSetRatingMovesPlannedBackOffs() throws {
        var record = StrengthLiftRecord(e1rmKg: 400 * WeightUnit.kilogramsPerPound, calibrationWeeksLeft: 0)
        record.ratedDates = [.now, .now, .now]
        record.lastTrained = .now.addingTimeInterval(-2 * 86_400)
        var state = StrengthState()
        state["barbell-back-squat"] = record
        context.insert(StrengthLog(date: .now, state: state))

        let program = try makeProgram()
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        workout.startAndCascade()
        let squat = try slot("barbell-back-squat", day: 0, in: program)
        // A 360 lb triple with back-offs at 330.
        #expect(squat.workingSets.map { $0.weightTenthsPlannedPounds?.pounds } == [360, 330, 330, 330])
        let top = try #require(squat.workingSets.first)
        top.weightTenthsPounds = 3600
        top.reps = 3
        squat.completeSet(top)
        squat.workingSets.last?.weightTenthsPounds = 3200

        // 4 left against an aim of 2: 330 × 1.05 = 346.5, so 345; the back-off set to 320 keeps it.
        squat.rateTopSets(.four)
        #expect(squat.workingSets.dropFirst().map { $0.weightTenthsPounds?.pounds } == [345, 345, 320])
    }

    @Test("Finishing a week logs the lift records and plans the next on the lb grid")
    func weekTwoFromWeekOne() throws {
        let program = try makeProgram()
        try finishWeek(of: program) { id in id == "dumbbell-curl" ? (25, 10) : (300, nil) }

        let logs = try context.fetch(FetchDescriptor<StrengthLog>())
        #expect(logs.count == 1)
        let squatRecord = try #require(logs.first?.state?.lifts["barbell-back-squat"])
        #expect(squatRecord.e1rmKg != nil)
        // One week calibrates, and it counts as block week 1.
        #expect(squatRecord.calibrationWeeksLeft == 0)
        #expect(logs.first?.state?.clock.blockWeek == 2)

        let squat = try slot("barbell-back-squat", day: 0, in: program, week: 1)
        // The week's best set, 300 lb × 5 with 3 left, gives e1RM 300 ÷ pct(8) = 360.6. Block week 2 of 3 is a
        // double @ 2: 360.6 × pct(4) = 333.9, so 335, with back-offs at 90%: 301.5, so 300.
        #expect(squat.workingSets.map(\.repsPlanned) == [2, 3, 3, 3])
        #expect(squat.workingSets.map { $0.weightTenthsPlannedPounds?.pounds } == [335, 300, 300, 300])
        #expect(squat.progressionCode?.hasPrefix("normal") == true)
        // With an e1RM, warm-ups are shares of the top set (5.7).
        #expect(squat.warmupSets.map(\.repsPlanned) == [5, 3, 1])

        // Curls hit 10 reps: a rep more next week.
        let curl = try slot("dumbbell-curl", day: 1, in: program, week: 1)
        #expect(curl.workingSets.map(\.repsPlanned) == [11, 11])
    }

    @Test("A new program loads week 1 from the lift records when its workouts start, with % warmups (2.6, 5.7)")
    func recordsCarryOver() throws {
        var record = StrengthLiftRecord(e1rmKg: 400 * WeightUnit.kilogramsPerPound, calibrationWeeksLeft: 0)
        record.ratedDates = [.now, .now, .now]
        record.lastTrained = .now.addingTimeInterval(-2 * 86_400)
        var state = StrengthState()
        state["barbell-back-squat"] = record
        context.insert(StrengthLog(date: .now, state: state))

        let program = try makeProgram()
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)

        // A triple @ 2: 400 × pct(3 + 2) = 359.2, so 360, and back-offs at 92%: 331.2, so 330.
        let squat = try slot("barbell-back-squat", day: 0, in: program)
        #expect(squat.workingSets.map { $0.weightTenthsPlannedPounds?.pounds } == [360, 330, 330, 330])
        #expect(squat.progressionCode?.hasPrefix("normal") == true)
        #expect(squat.progressionNote == nil)
        #expect(squat.warmupSets.map(\.repsPlanned) == [5, 3, 1])
        #expect(squat.warmupSets.map { $0.weightTenthsPlannedPounds?.pounds } == [180, 250, 305])
    }

    @Test("Five weeks off restarts a lift 10% lighter with a back-off fewer when its workout starts (12.1, 12.2)")
    func breakReturn() throws {
        var record = StrengthLiftRecord(e1rmKg: 400 * WeightUnit.kilogramsPerPound, calibrationWeeksLeft: 0)
        record.ratedDates = [.now, .now, .now]
        record.lastTrained = .now.addingTimeInterval(-35 * 86_400)
        var state = StrengthState()
        state["barbell-back-squat"] = record
        context.insert(StrengthLog(date: .now, state: state))

        let program = try makeProgram()
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)

        // The triple's 359.2 × 0.9 = 323.3, so 325 lb, its back-offs at 330 ÷ 360 of it (300 lb), one fewer, and a rep
        // more in reserve.
        let squat = try slot("barbell-back-squat", day: 0, in: program)
        #expect(squat.progressionCode?.hasPrefix("returnWeek1.2") == true)
        #expect(squat.workingSets.map { $0.weightTenthsPlannedPounds?.pounds } == [325, 300, 300])
        #expect(squat.rirTarget == 3)
    }

    @Test("Severe pain puts the lift's next session behind a check-in with the Lighter plan (15.4)")
    func severePainCheckIn() throws {
        let program = try makeProgram()
        let dayOne = try #require(program.nextWorkout)
        try log(dayOne, in: program, pain: { $0 == "barbell-back-squat" ? .severe : LevelOfPain.none }) { id in
            id == "dumbbell-curl" ? (25, 10) : (300, nil)
        }

        let dayTwo = try #require(program.nextWorkout)
        program.prepareToStart(dayTwo)
        dayTwo.startAndCascade()
        let squat = try slot("barbell-back-squat", day: 1, in: program)
        #expect(squat.checkInPending)
        #expect(squat.workingSets.count == 2)
        #expect((squat.rirTarget ?? 0) >= 3)
        #expect(squat.progressionCode?.hasPrefix("painLighter") == true)
    }

    @Test("A short back-off set lowers the prefilled weight of the sets still to do (6.2)")
    func missRule() throws {
        let program = try makeProgram()
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        workout.startAndCascade()
        let squat = try slot("barbell-back-squat", day: 0, in: program)
        for set in squat.workingSets {
            set.weightTenthsPounds = 3000
        }
        // The first back-off set, two reps short of its 3: 300 × 0.92 = 276, so 275 lb for the rest.
        let back = squat.workingSets[1]
        back.reps = 1
        squat.completeSet(back)
        #expect(squat.workingSets.dropFirst(2).map { $0.weightTenthsPounds?.pounds } == [275, 275])
    }

    @Test("A short set checked off on the Live Activity is logged like one in the app: a receipt and the miss rule (6.2)")
    func missRuleFromLiveActivity() throws {
        let program = try makeProgram()
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        workout.startAndCascade()
        let squat = try slot("barbell-back-squat", day: 0, in: program)
        for set in squat.workingSets {
            set.weightTenthsPounds = 3000
        }
        // Everything before the first back-off set is logged, so the Live Activity shows it.
        let back = squat.workingSets[1]
        for _ in 0..<50 {
            guard let current = workout.currentSet, current.workoutSet !== back else { break }
            current.workoutExercise.completeSet(current.workoutSet)
        }
        try #require(workout.currentSet?.workoutSet === back)

        // Two reps short of its 3: 300 × 0.92 = 276, so 275 lb for the rest.
        back.reps = 1
        #expect(workout.completeCurrentSet(exerciseOrder: squat.order, setOrder: back.order, workoutID: workout.syncID?.uuidString))
        #expect(back.status == .complete)
        #expect(squat.workingSets.dropFirst(2).map { $0.weightTenthsPounds?.pounds } == [275, 275])
        let receipts = try context.fetch(FetchDescriptor<SetReceipt>())
        #expect(receipts.contains { $0.setID == back.syncID && $0.device == SyncDevice.iPhone })
    }

    @Test("A program's last week still moves the lift records, so the next program starts from it (the weekly loop)")
    func lastWeekCloses() throws {
        let program = try makeProgram(weeks: 1)
        try finishWeek(of: program) { id in id == "dumbbell-curl" ? (25, 10) : (300, nil) }
        #expect(program.status == .complete)

        let logs = try context.fetch(FetchDescriptor<StrengthLog>())
        #expect(logs.count == 1)
        let state = try #require(logs.first?.state)
        #expect(state["barbell-back-squat"].e1rmKg != nil)
        #expect(state.clock.trainedWeeks == 1)
    }

    @Test("Stopping a program partway through a week keeps what was trained, so pain still opens a check-in next program (15.4)")
    func stoppedWeekCloses() throws {
        let program = try makeProgram()
        let dayOne = try #require(program.nextWorkout)
        try log(dayOne, in: program, pain: { $0 == "barbell-back-squat" ? .severe : LevelOfPain.none }) { id in
            id == "dumbbell-curl" ? (25, 10) : (300, nil)
        }
        program.stop()
        program.stopAndCascade()
        let logs = try context.fetch(FetchDescriptor<StrengthLog>())
        #expect(logs.count == 1)
        #expect(logs.first?.state?["barbell-back-squat"].pain.pending == .lighter)

        let next = try makeProgram()
        let workout = try #require(next.nextWorkout)
        next.prepareToStart(workout)
        #expect(try slot("barbell-back-squat", day: 0, in: next).checkInPending)

        // A week stopped before anything in it was trained logs nothing.
        next.stop()
        next.stopAndCascade()
        #expect(try context.fetchCount(FetchDescriptor<StrengthLog>()) == 1)
    }

    @Test("Resuming a stopped program takes back its stopped week's log, so the week folds in once when it ends")
    func resumedWeekClosesOnce() throws {
        let program = try makeProgram()
        let load: (String) -> (pounds: Double?, reps: Int?) = { id in id == "dumbbell-curl" ? (25, 10) : (300, nil) }
        try log(try #require(program.nextWorkout), in: program, load: load)
        program.stop()
        program.stopAndCascade()
        #expect(try context.fetchCount(FetchDescriptor<StrengthLog>()) == 1)

        program.resume()
        #expect(try context.fetchCount(FetchDescriptor<StrengthLog>()) == 0)

        try log(try #require(program.nextWorkout), in: program, load: load)
        let logs = try context.fetch(FetchDescriptor<StrengthLog>())
        #expect(logs.count == 1)
        #expect(logs.first?.state?.clock.trainedWeeks == 1)
        #expect(program.programWeeks[1].status == .active)
    }

    @Test("Rotating the strength log keeps only the newest logs, and the latest records stay the same")
    func strengthLogRotation() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let dates = (0..<12).map { start.addingTimeInterval(Double($0) * 7 * 86_400) }
        // Inserted out of order, so the rotation has to sort by date.
        for (week, date) in dates.enumerated().shuffled() {
            var state = StrengthState()
            state.clock.trainedWeeks = week + 1
            context.insert(StrengthLog(date: date, state: state))
        }
        let latest = StrengthLog.latestState(in: context)

        try StrengthLog.rotate(in: context)
        try context.save()

        let kept = try context.fetch(FetchDescriptor<StrengthLog>()).map(\.date).sorted()
        #expect(kept == Array(dates.suffix(StrengthLog.keptLogs)))
        #expect(StrengthLog.latestState(in: context) == latest)
        #expect(latest.clock.trainedWeeks == 12)
    }

    @Test("A lift whose first week was skipped before it started still loads from its e1RM (2.6)")
    func skippedFirstWeekLoadsFromRecords() throws {
        var record = StrengthLiftRecord(e1rmKg: 400 * WeightUnit.kilogramsPerPound, calibrationWeeksLeft: 0)
        record.ratedDates = [.now, .now, .now]
        record.lastTrained = .now.addingTimeInterval(-2 * 86_400)
        var state = StrengthState()
        state["barbell-back-squat"] = record
        context.insert(StrengthLog(date: .now.addingTimeInterval(-86_400), state: state))

        let program = try makeProgram()
        for _ in 0..<2 {
            program.skipWorkout(try #require(program.nextWorkout))
        }
        let squat = try slot("barbell-back-squat", day: 0, in: program, week: 1)
        #expect(squat.progressionCode?.hasPrefix("normal") == true)
        #expect(squat.workingSets.allSatisfy { $0.weightTenthsPlannedPounds != nil })
    }

    @Test("Warm-ups follow the working weight down when pain lightens it at the start of a workout (5.7, 15.4)")
    func warmupsFollowPain() throws {
        var record = StrengthLiftRecord(e1rmKg: 400 * WeightUnit.kilogramsPerPound, calibrationWeeksLeft: 0)
        record.ratedDates = [.now, .now, .now]
        record.lastTrained = .now.addingTimeInterval(-2 * 86_400)
        var state = StrengthState()
        state["barbell-back-squat"] = record
        context.insert(StrengthLog(date: .now.addingTimeInterval(-86_400), state: state))

        let program = try makeProgram()
        let dayOne = try #require(program.nextWorkout)
        try log(dayOne, in: program, pain: { $0 == "barbell-back-squat" ? .severe : LevelOfPain.none }) { id in
            id == "dumbbell-curl" ? (25, 10) : (340, nil)
        }
        let dayTwo = try #require(program.nextWorkout)
        program.prepareToStart(dayTwo)

        // The volume day's 5 @ 3 is 400 × pct(8) = 332.8, and Lighter takes 80%: 2 × 5 at 265 lb, warmed up to
        // 185 lb, not to the 285 lb the unlightened 335 lb top set would have had.
        let squat = try slot("barbell-back-squat", day: 1, in: program)
        #expect(squat.progressionCode?.hasPrefix("painLighter") == true)
        #expect(squat.topSets == 0)
        #expect(squat.workingSets.map { $0.weightTenthsPlannedPounds?.pounds } == [265, 265])
        #expect(squat.warmupSets.map(\.repsPlanned) == [5, 3])
        #expect(squat.warmupSets.last?.weightTenthsPlannedPounds?.pounds == 185)
    }

    @Test("A new program takes the deload that is due even when its first workout is skipped before it starts (10.5)")
    func firstWeekTakesTheClock() throws {
        var record = StrengthLiftRecord(e1rmKg: 400 * WeightUnit.kilogramsPerPound, calibrationWeeksLeft: 0)
        record.ratedDates = [.now, .now, .now]
        record.lastTrained = .now.addingTimeInterval(-2 * 86_400)
        var state = StrengthState()
        state["barbell-back-squat"] = record
        state.clock.upcoming = .deload
        state.clock.weeksSinceDeload = 8
        context.insert(StrengthLog(date: .now.addingTimeInterval(-86_400), state: state))

        let program = try makeProgram()
        program.skipWorkout(try #require(program.nextWorkout))
        let dayTwo = try #require(program.nextWorkout)
        program.prepareToStart(dayTwo)
        #expect(program.programWeeks.first?.weekKind == .deload)
        #expect(try slot("barbell-back-squat", day: 1, in: program).progressionCode?.hasPrefix("deload") == true)

        // Skipped whole, the first week still counts as the deload.
        let skipped = try makeProgram()
        for _ in 0..<2 {
            skipped.skipWorkout(try #require(skipped.nextWorkout))
        }
        #expect(StrengthLog.latestState(in: context).clock.weeksSinceDeload == 0)
    }

    @Test("Blocks fit the program's length, so it ends on a deload (9.1)", arguments: [
        (4, "BBBD"), (6, "BBBBBD"), (8, "BBBDBBBD"), (12, "BBBBBDBBBBBD"),
    ])
    func blocksFitTheLength(weeks: Int, layout: String) throws {
        logCalibratedLifts()
        let program = try makeProgram(weeks: weeks)
        for _ in 0..<weeks {
            try finishWeek(of: program) { id in id == "dumbbell-curl" ? (25, 10) : (nil, nil) }
        }
        #expect(kinds(of: program) == layout)
        #expect(StrengthLog.latestState(in: context).clock.startsBlock)
    }

    @Test("A block a 2-week program ends inside finishes in the next program, on its deload (9.1)")
    func shortProgramsShareABlock() throws {
        logCalibratedLifts()
        let first = try makeProgram(weeks: 2)
        for _ in 0..<2 {
            try finishWeek(of: first) { id in id == "dumbbell-curl" ? (25, 10) : (nil, nil) }
        }
        let second = try makeProgram(weeks: 2)
        for _ in 0..<2 {
            try finishWeek(of: second) { id in id == "dumbbell-curl" ? (25, 10) : (nil, nil) }
        }
        #expect(kinds(of: first) == "BB")
        #expect(kinds(of: second) == "BD")
        #expect(second.programWeeks.map(\.blockWeek) == [3, 3])
    }

    @Test("Lighter on an accessory with no logged reps plans the bottom of its range, not 3 reps (15.4)")
    func accessoryLighterReps() throws {
        let curl = try exercise("dumbbell-curl")
        let template = TemplateProgram(templateName: "Curls", workoutsPerWeek: 2, templateMuscleFocus: [.biceps], templateType: .strength)
        for _ in 0..<2 {
            template.addTemplateWorkout().addTemplateExercise(exercise: curl)
        }
        context.insert(template)
        let program = Program(programLengthWeeks: 3, templateProgram: template)
        try context.insertAndSave(program)
        program.start()

        // Week 1: day 2 is skipped, so its curls carry their by-feel plan into week 2.
        try log(try #require(program.nextWorkout), in: program) { _ in (25, 10) }
        program.skipWorkout(try #require(program.nextWorkout))
        // Week 2: Severe pain on day 1 puts day 2's curls behind a check-in.
        try log(try #require(program.nextWorkout), in: program, pain: { _ in .severe }) { _ in (25, 10) }
        let dayTwo = try #require(program.nextWorkout)
        program.prepareToStart(dayTwo)

        let curls = try slot("dumbbell-curl", day: 1, in: program, week: 1)
        #expect(curls.checkInPending)
        #expect(curls.workingSets.map(\.repsPlanned) == [curl.minReps, curl.minReps])
    }

    @Test("An exercise of your own switched to bodyweight drops its planned weights when its workout starts (1.3)")
    func switchedToBodyweight() throws {
        let own = Exercise(exerciseName: "Own Carry", exerciseEquipment: .dumbbell, primaryMuscleFocus: .forearms, userCreated: true)
        context.insert(own)
        let template = TemplateProgram(templateName: "Carries", workoutsPerWeek: 2, templateMuscleFocus: [.forearms], templateType: .strength)
        for _ in 0..<2 {
            template.addTemplateWorkout().addTemplateExercise(exercise: own)
        }
        context.insert(template)
        let program = Program(programLengthWeeks: 2, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        try finishWeek(of: program) { _ in (50, 10) }
        #expect(try slot(own, day: 0, in: program, week: 1).workingSets.allSatisfy { $0.weightTenthsPlannedPounds != nil })

        own.equipment = .bodyweight
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        #expect(try slot(own, day: 0, in: program, week: 1).workingSets.allSatisfy { $0.weightTenthsPlannedPounds == nil })
    }

    @Test("A swap that makes an accessory a priority lift midweek replans it for its new role when its workout starts (14.6)")
    func roleChangeMidweek() throws {
        // Squat, bench and deadlift, then the row as day 4's first compound, fill the 4 priority lifts, so the
        // overhead press starts as an accessory.
        let template = TemplateProgram(templateName: "Four", workoutsPerWeek: 4, templateMuscleFocus: [.quads], templateType: .strength)
        for ids in [["barbell-bench-press", "barbell-overhead-press"], ["barbell-back-squat"], ["barbell-deadlift"], ["barbell-row", "barbell-overhead-press"]] {
            let workout = template.addTemplateWorkout()
            for id in ids {
                workout.addTemplateExercise(exercise: try exercise(id))
            }
        }
        context.insert(template)
        let program = Program(programLengthWeeks: 3, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        for _ in 0..<4 {
            program.skipWorkout(try #require(program.nextWorkout))
        }
        #expect(try slot("barbell-overhead-press", day: 3, in: program, week: 1).strengthRole == .accessory)

        // Week 2's bench becomes curls, so the press is day 1's first compound and a priority lift.
        let dayOne = try #require(program.nextWorkout)
        program.prepareToStart(dayOne)
        dayOne.startAndCascade()
        try slot("barbell-bench-press", day: 0, in: program, week: 1).changeExercise(newExercise: try exercise("dumbbell-curl"))
        program.finishWorkout(dayOne)
        for _ in 0..<2 {
            program.skipWorkout(try #require(program.nextWorkout))
        }
        let dayFour = try #require(program.nextWorkout)
        program.prepareToStart(dayFour)

        let press = try slot("barbell-overhead-press", day: 3, in: program, week: 1)
        #expect(press.strengthRole == .primary)
        #expect(press.progressionCode?.hasPrefix("accessory") == false)
        #expect(press.targetReps != nil)
    }

    @Test("Another break during week 2 back starts the return over (12.1)")
    func breakDuringReturn() throws {
        var record = StrengthLiftRecord(e1rmKg: 400 * WeightUnit.kilogramsPerPound, calibrationWeeksLeft: 0)
        record.ratedDates = [.now, .now, .now]
        record.lastTrained = .now.addingTimeInterval(-35 * 86_400)
        var state = StrengthState()
        state["barbell-back-squat"] = record
        context.insert(StrengthLog(date: .now.addingTimeInterval(-86_400), state: state))

        let program = try makeProgram()
        try finishWeek(of: program) { id in id == "dumbbell-curl" ? (25, 10) : (305, nil) }
        #expect(try slot("barbell-back-squat", day: 0, in: program, week: 1).progressionCode?.hasPrefix("returnWeek2") == true)

        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout, at: .now.addingTimeInterval(20 * 86_400))
        #expect(try slot("barbell-back-squat", day: 0, in: program, week: 1).progressionCode?.hasPrefix("returnWeek1.1") == true)
    }

    @Test("A short set in kilograms lowers the sets still to do by at least a step (6.2)")
    func missRuleInKilograms() throws {
        let program = try makeProgram()
        let workout = try #require(program.nextWorkout)
        try WeightUnit.$pinned.withValue(.kilograms) {
            try StrengthLoadSteps.$pinned.withValue([.barbell: 5]) {
                program.prepareToStart(workout)
                workout.startAndCascade()
                let squat = try slot("barbell-back-squat", day: 0, in: program)
                for set in squat.workingSets {
                    set.weightTenthsPounds = WeightUnit.tenthsPounds(fromKilograms: 60)
                }
                let back = squat.workingSets[1]
                back.reps = 2
                squat.completeSet(back)
                // 4% off 60 kg is 57.6, which rounds back to 60 on a 5 kg grid, so the cut takes a whole step to 55.
                #expect(squat.workingSets.dropFirst(2).map { $0.weightTenthsPounds } == Array(repeating: WeightUnit.tenthsPounds(fromKilograms: 55), count: 2))
            }
        }
    }

    @Test("Priority lifts, close variants and accessories all rest the exercise's own rest")
    func restDefaults() throws {
        let program = try makeProgram()
        for (catalogID, day) in [("barbell-back-squat", 0), ("barbell-front-squat", 1), ("dumbbell-curl", 1)] {
            let workoutExercise = try slot(catalogID, day: day, in: program)
            #expect(workoutExercise.restDuration == workoutExercise.exercise?.restDuration)
        }
    }

    @Test("Reset Progression plans this week's unstarted workouts again from the same lift records")
    func resetProgression() throws {
        let program = try makeProgram()
        try finishWeek(of: program) { id in id == "dumbbell-curl" ? (25, 10) : (300, nil) }
        let weekTwo = program.programWeeks[1].workouts
        let built = weekTwo.map(\.planSummary)

        let squat = try slot("barbell-back-squat", day: 1, in: program, week: 1)
        squat.replacePlannedWorkingSets([(reps: 1, weightTenthsPounds: 100)])
        squat.setProgression(rirTarget: 5, code: "edited", note: "Edited")
        #expect(weekTwo[1].planSummary != built[1])

        #expect(program.canResetProgression)
        program.resetProgression()

        #expect(weekTwo.map(\.planSummary) == built)
        #expect(squat.progressionNote == nil)
        // Resetting reads the lift records; it doesn't log the week again.
        #expect(try context.fetch(FetchDescriptor<StrengthLog>()).count == 1)
    }

    @Test("Forecasting a bench target leaves the saved workout and block untouched")
    func benchPreviewIsReadOnly() throws {
        let program = try makeProgram()
        let workout = try #require(program.nextWorkout)
        let week = try #require(program.programWeek(containing: workout))
        let before = workout.planSummary
        let blockBefore = week.weekKind

        #expect(StrengthPlanner.previewStability(workout, in: program, at: .now).normalBench.isEmpty)
        #expect(workout.planSummary == before)
        #expect(week.weekKind == blockBefore)
        #expect(workout.status == .planned)
    }

    // MARK: Helpers

    /// Day 1: squat, bench. Day 2: squat, front squat, curl.
    private func makeProgram(weeks: Int = 4) throws -> Program {
        let template = TemplateProgram(templateName: "Strong", workoutsPerWeek: 2, templateMuscleFocus: [.quads], templateType: .strength)
        let dayOne = template.addTemplateWorkout()
        for id in ["barbell-back-squat", "barbell-bench-press"] {
            dayOne.addTemplateExercise(exercise: try exercise(id))
        }
        let dayTwo = template.addTemplateWorkout()
        for id in ["barbell-back-squat", "barbell-front-squat", "dumbbell-curl"] {
            dayTwo.addTemplateExercise(exercise: try exercise(id))
        }
        context.insert(template)
        let program = Program(programLengthWeeks: weeks, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        return program
    }

    /// Logs squat and bench records past calibration, so blocks count from week 1.
    private func logCalibratedLifts() {
        var state = StrengthState()
        for (id, pounds) in [("barbell-back-squat", 400.0), ("barbell-bench-press", 300.0)] {
            var record = StrengthLiftRecord(e1rmKg: pounds * WeightUnit.kilogramsPerPound, calibrationWeeksLeft: 0)
            record.ratedDates = [.now, .now, .now]
            record.lastTrained = .now.addingTimeInterval(-2 * 86_400)
            state[id] = record
        }
        context.insert(StrengthLog(date: .now.addingTimeInterval(-86_400), state: state))
    }

    private func kinds(of program: Program) -> String {
        program.programWeeks.map { $0.weekKind == .deload ? "D" : "B" }.joined()
    }

    private func exercise(_ id: String) throws -> Exercise {
        try #require(try context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.catalogID == id })).first)
    }

    private func slot(_ id: String, day: Int, in program: Program, week: Int = 0) throws -> WorkoutExercise {
        let workout = try #require(program.programWeeks[week].workouts.first { $0.order == day })
        return try #require(workout.workoutExercises.first { $0.exercise?.catalogID == id })
    }

    private func slot(_ exercise: Exercise, day: Int, in program: Program, week: Int = 0) throws -> WorkoutExercise {
        let workout = try #require(program.programWeeks[week].workouts.first { $0.order == day })
        return try #require(workout.workoutExercises.first { $0.exercise === exercise })
    }

    /// Logs every workout of the current week with `load(catalogID)`: pounds and reps, or the plan's.
    private func finishWeek(of program: Program, load: (String) -> (pounds: Double?, reps: Int?)) throws {
        let week = try #require(program.nextWorkout.flatMap { program.programWeek(containing: $0) })
        while let workout = program.nextWorkout, program.programWeek(containing: workout) === week {
            try log(workout, in: program, load: load)
        }
    }

    private func log(
        _ workout: Workout,
        in program: Program,
        pain: (String) -> LevelOfPain = { _ in .none },
        load: (String) -> (pounds: Double?, reps: Int?)
    ) throws {
        program.prepareToStart(workout)
        workout.startAndCascade()
        for workoutExercise in workout.workoutExercises {
            let id = workoutExercise.exercise?.catalogID ?? ""
            let (pounds, reps) = load(id)
            for set in workoutExercise.workingSets {
                set.weightTenthsPounds = pounds.map { Int($0 * 10) } ?? set.weightTenthsPlannedPounds
                set.reps = reps ?? set.repsPlanned
                workoutExercise.completeSet(set)
            }
            workoutExercise.addFeedback(feedback: ExerciseFeedback(repsInReserve: .three, levelOfPain: pain(id)))
        }
        program.finishWorkout(workout)
        try context.save()
    }
}

private extension Int {
    var pounds: Double { Double(self) / 10 }
}
