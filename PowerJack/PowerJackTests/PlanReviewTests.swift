import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct PlanReviewTests {
    private let store = PowerJackSeed.makeInMemoryContainer()
    private var context: ModelContext { store.mainContext }
    private let day: TimeInterval = 86_400
    private let now = Date(timeIntervalSince1970: 1_750_000_000)
    private let bench = Exercise(exerciseName: "Bench", exerciseEquipment: .barbell, primaryMuscleFocus: .chest, userCreated: true)

    private func program(_ days: [[Exercise]], weeks: Int = 1, type: TemplateType = .hypertrophy, focus: [Muscle] = []) throws -> Program {
        let template = TemplateProgram(templateName: "Return", workoutsPerWeek: days.count, templateMuscleFocus: focus, templateType: type)
        for lifts in days {
            let workout = template.addTemplateWorkout()
            for lift in lifts { workout.addTemplateExercise(exercise: lift) }
        }
        context.insert(template)
        let result = Program(programLengthWeeks: weeks, templateProgram: template)
        context.insert(result)
        result.assignSyncIDs()
        result.start()
        try context.save()
        return result
    }

    @discardableResult
    private func log(_ program: Program, at date: Date, weight: Int = 2000, reps: Int = 5, pain: LevelOfPain = .none) throws -> WorkoutExercise {
        let workout = try #require(program.nextWorkout)
        let row = try #require(workout.liftExercises.first)
        workout.startAndCascade(at: date.addingTimeInterval(-600))
        for set in row.workingSets {
            row.log(weightTenthsPounds: weight, reps: reps, on: set, at: date)
        }
        row.addFeedback(feedback: ExerciseFeedback(repsInReserve: .two, levelOfPain: pain))
        workout.skipRemainingSets()
        program.finishWorkout(workout)
        try context.save()
        return row
    }

    @Test("A full break asks once at Start, including a week that was already planned", arguments: [-1.0, 0.0, 1.0])
    func exactBoundary(seconds: Double) throws {
        let training = try program([[bench], [bench]])
        try log(training, at: now.addingTimeInterval(-21 * day - seconds))
        let workout = try #require(training.nextWorkout)
        let row = try #require(workout.liftExercises.first)
        row.replacePlannedWorkingSets([(8, 1800), (10, 1750)])
        #expect((training.returnPrompt(for: workout, at: now) != nil) == (seconds >= 0))
        training.prepareToStart(workout, at: now)
        #expect((row.backFromBreakValue != nil) == (seconds >= 0))
        #expect(row.workingSets.map(\.repsPlanned) == [8, 10])
        #expect(row.workingSets.map(\.weightTenthsPlannedPounds) == [1800, 1750])
        training.prepareToStart(workout, at: now)
        #expect(row.workingSets.map(\.weightTenthsPlannedPounds) == [1800, 1750])
        workout.startAndCascade(at: now)
        #expect(training.returnPrompt(for: workout, at: now) == nil)
    }

    /// A lift back after 10 weeks, underway, with 3 × 8 at 185.
    private func returning(away days: Double = 70, reps: [Int] = [8, 8, 8], weights: [Int] = [1850, 1850, 1850]) throws -> WorkoutExercise {
        let training = try program([[bench], [bench]])
        try log(training, at: now.addingTimeInterval(-days * day))
        let workout = try #require(training.nextWorkout)
        let row = try #require(workout.liftExercises.first)
        row.replacePlannedWorkingSets(zip(reps, weights).map { ($0, $1) })
        training.prepareToStart(workout, at: now)
        workout.startAndCascade(at: now)
        return row
    }

    private func loads(_ row: WorkoutExercise) -> [Int?] { row.workingSets.map(\.weightTenthsPounds) }

    private func inPounds(_ body: () throws -> Void) rethrows {
        try WeightUnit.$pinned.withValue(.pounds) {
            try StrengthLoadSteps.$pinned.withValue([.barbell: 5]) {
                try OwnedLoads.$pinned.withValue([:], operation: body)
            }
        }
    }

    @Test("Sets 2 and up get lighter only when set 1 falls 2 or more reps short",
          arguments: [(10, 1850), (8, 1850), (7, 1850), (6, 1750), (5, 1700)])
    func firstSetDecides(reps: Int, expected: Int) throws {
        try inPounds {
            let row = try returning()
            #expect(loads(row) == [1850, 1850, 1850])
            row.log(weightTenthsPounds: 1850, reps: reps, on: row.workingSets[0], at: now)
            #expect(loads(row) == [1850, expected, expected])
            #expect((row.easedText != nil) == (expected < 1850))
            #expect(row.workingSets.map(\.reps) == [reps, 8, 8])
            #expect(row.workingSets.map(\.weightTenthsPlannedPounds) == [1850, 1850, 1850])
            // Only set 1 decides.
            row.log(weightTenthsPounds: expected, reps: 3, on: row.workingSets[1], at: now)
            #expect(loads(row) == [1850, expected, expected])
        }
    }

    @Test("Without a 3-week break, a short first set changes nothing")
    func noBreak() throws {
        try inPounds {
            let row = try returning(away: 20)
            row.log(weightTenthsPounds: 1850, reps: 4, on: row.workingSets[0], at: now)
            #expect(loads(row) == [1850, 1850, 1850])
            #expect(row.easedText == nil)
        }
    }

    @Test("Reopening set 1 or fixing its reps works the later sets out again")
    func changedFirstSet() throws {
        try inPounds {
            let row = try returning()
            let first = row.workingSets[0]
            row.log(weightTenthsPounds: 1850, reps: 5, on: first, at: now)
            #expect(loads(row) == [1850, 1700, 1700])
            first.correctReps(6)
            #expect(loads(row) == [1850, 1750, 1750])
            first.correctReps(8)
            #expect(loads(row) == [1850, 1850, 1850])
            first.correctReps(5)
            first.start()
            #expect(loads(row) == [1850, 1850, 1850])
            row.log(weightTenthsPounds: 1850, reps: 5, on: first, at: now)
            #expect(loads(row) == [1850, 1700, 1700])
        }
    }

    @Test("A weight typed on set 1 carries down and eases from there, and one typed on a later set stays")
    func typedWeights() throws {
        try inPounds {
            let row = try returning()
            row.enter(weightTenthsPounds: 1600, reps: nil, on: row.workingSets[2])
            row.log(weightTenthsPounds: 2000, reps: 5, on: row.workingSets[0], at: now)
            // 200 × 35 / 38 is 184.2.
            #expect(loads(row) == [2000, 1850, 1600])
        }
    }

    @Test("Each later set eases from its own weight")
    func mixedSets() throws {
        try inPounds {
            let row = try returning(reps: [5, 5, 3], weights: [2000, 2000, 2100])
            row.log(weightTenthsPounds: 2000, reps: 3, on: row.workingSets[0], at: now)
            // 33 / 35 of 200 and 210 is 188.6 and 198.
            #expect(loads(row) == [2000, 1900, 2000])
        }
    }

    @Test("A returning strength lift keeps its written plan, and its next day follows what was lifted", arguments: [3, 5])
    func nextStrengthDay(reps: Int) throws {
        bench.catalogID = StrengthLifts.benchID
        let training = try program([[bench], [bench], [bench]], type: .strength)
        try log(training, at: now.addingTimeInterval(-42 * day))
        let returning = try #require(training.nextWorkout)
        let row = try #require(returning.liftExercises.first)
        training.prepareToStart(returning, at: now)
        #expect(row.backFromBreakValue == true)
        let returnMax = try #require(row.liftMaxPounds)
        let plan = LiftPlanner.strengthPlan(maxPounds: returnMax, at: LiftPlanner.position(of: row.programWeek, in: training), exercise: bench)
        #expect(row.workingSets.map(\.weightTenthsPlannedPounds) == plan.working.map(\.weightTenthsPounds))
        returning.startAndCascade(at: now)
        for set in row.workingSets {
            let weight = try #require(set.weightTenthsPounds)
            row.log(weightTenthsPounds: weight, reps: set.order == row.workingSets[0].order ? reps : 5, on: set, at: now.addingTimeInterval(60 + Double(set.order)))
        }
        let done = row.workingSets.compactMap(\.weightTenthsPounds)
        #expect(reps == 3 ? done[1] < done[0] : done[1] == done[0])
        row.addFeedback(feedback: ExerciseFeedback(repsInReserve: .one, levelOfPain: .none))
        returning.skipRemainingSets()
        training.finishWorkout(returning)
        try context.save()
        let next = try #require(training.nextWorkout)
        let later = now.addingTimeInterval(4 * day)
        #expect(training.returnPrompt(for: next, at: later) == nil)
        training.prepareToStart(next, at: later)
        let upcoming = try #require(next.liftExercises.first)
        #expect(upcoming.backFromBreakValue == nil)
        let nextMax = try #require(upcoming.liftMaxPounds)
        #expect(nextMax <= returnMax * 1.03)
        if reps == 5 { #expect(nextMax >= returnMax) }
    }

    @Test("No persists across programs until Settings re-enables the review")
    func optOut() throws {
        let name = "PlanReviewTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try log(program([[bench]]), at: now.addingTimeInterval(-35 * day))
        let training = try program([[bench]])
        let workout = try #require(training.nextWorkout)
        #expect(training.returnPrompt(for: workout, at: now, defaults: defaults) != nil)
        training.prepareToStart(workout, at: now, adjustForBreak: false, defaults: defaults)
        #expect(!Program.reviewsBreaks(defaults: defaults))
        #expect(SettingsSync(defaults: defaults).settings[AppSettings.Key.adjustAfterBreaks] as? Bool == false)
        #expect(training.returnPrompt(for: workout, at: now, defaults: defaults) == nil)
        training.prepareToStart(workout, at: now, defaults: defaults)
        #expect(workout.liftExercises.first?.backFromBreakValue == nil)
        defaults.set(true, forKey: AppSettings.Key.adjustAfterBreaks)
        training.prepareToStart(workout, at: now, defaults: defaults)
        #expect(workout.liftExercises.first?.backFromBreakValue != nil)
    }

    @Test("A weekly miss is strictly below 90%, with every added set counted against the original target")
    func volume() throws {
        #expect(PlanReview.missed(planned: 30_000, completed: 26_999))
        #expect(!PlanReview.missed(planned: 30_000, completed: 27_000))
        #expect(!PlanReview.missed(planned: 30_000, completed: 30_500))
        #expect(!PlanReview.missed(planned: 0, completed: 0))
        let training = try program([[bench]], weeks: 4)
        for week in 0...1 {
            let date = now.addingTimeInterval(Double(week - 2) * 7 * day)
            let workout = try #require(training.nextWorkout)
            let row = try #require(workout.liftExercises.first)
            row.replacePlannedWorkingSets([(10, 1500), (10, 1500)])
            workout.startAndCascade(at: date)
            if let warmup = row.warmupSets.first { row.log(weightTenthsPounds: 1000, reps: 10, on: warmup, at: date) }
            for set in row.workingSets { row.log(weightTenthsPounds: 1300, reps: 10, on: set, at: date) }
            if week == 1 {
                let extra = try #require(row.addSet(type: .working, plannedReps: 5, plannedWeightTenthsPounds: 1300))
                row.log(weightTenthsPounds: 900, reps: 5, on: extra, at: date)
            }
            #expect(row.originalWorkingVolumeValue == 30_000)
            training.finishWorkout(workout)
        }
        let row = try #require(training.nextWorkout?.liftExercises.first)
        #expect(PlanReview.previousMiss(for: row, in: training) == nil)
    }

    @Test("Missing a higher-volume plan twice caps the next prescription even if breaks are off")
    func risingMaxMisses() throws {
        let training = try program([[bench]], weeks: 4)
        for i in 0...1 {
            let slot = try #require(training.nextWorkout?.liftExercises.first)
            slot.replacePlannedWorkingSets([(10, 1000), (10, 1000)])
            try log(training, at: now.addingTimeInterval(Double(-35 + i * 7) * day), weight: 1200 + i * 100, reps: 6)
        }
        let workout = try #require(training.nextWorkout)
        let row = try #require(workout.liftExercises.first)
        #expect(PlanReview.previousMiss(for: row, in: training) != nil)
        let name = "PlanReviewTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(false, forKey: AppSettings.Key.adjustAfterBreaks)
        row.replacePlannedWorkingSets([(8, 1300), (8, 1300)])
        training.prepareToStart(workout, at: now, defaults: defaults)
        #expect(row.backFromBreakValue == nil)
        #expect(row.workingSets.allSatisfy { ($0.weightTenthsPlannedPounds ?? Int.max) <= 1000 })
        training.programWeeks[1].setBlock(kind: .deload, blockWeek: 2)
        #expect(PlanReview.previousMiss(for: row, in: training) == nil)
    }

    @Test("A refreshed strength max leaves the ceiling on the second day only", arguments: [false, true])
    func strengthRefresh(afterBreak: Bool) throws {
        bench.catalogID = StrengthLifts.benchID
        let training = try program([[bench], [bench]], weeks: 4, type: .strength)
        for index in 0..<4 {
            let row = try #require(training.nextWorkout?.liftExercises.first)
            try #require(row.liftKind == .strength)
            row.replacePlannedWorkingSets([(5, 1500), (5, 1500), (5, 1500)])
            let date = now.addingTimeInterval(Double(-14 + (index / 2) * 7 + (index % 2) * 4) * day)
            // Each Friday the heavier actual load still falls short on total volume.
            try log(training, at: date, weight: 1800, reps: index.isMultiple(of: 2) ? 5 : 3)
        }
        let monday = try #require(training.nextWorkout)
        let first = try #require(monday.liftExercises.first)
        training.prepareToStart(monday, at: now)
        #expect(PlanReview.previousMiss(for: first, in: training) == nil)
        #expect((first.workingSets.first?.weightTenthsPlannedPounds ?? 0) > 1500)
        try log(training, at: now, weight: 2000)
        let friday = try #require(training.nextWorkout)
        let second = try #require(friday.liftExercises.first)
        let start = now.addingTimeInterval((afterBreak ? 28 : 4) * day)
        for _ in 0...1 {
            training.prepareToStart(friday, at: start)
            #expect((second.backFromBreakValue != nil) == afterBreak)
            #expect((second.liftMaxPounds ?? 0) > 180)
            #expect(second.workingSets.count == 5)
            #expect(second.workingSets.allSatisfy { $0.repsPlanned == 5 && ($0.weightTenthsPlannedPounds ?? Int.max) <= 1500 })
        }
    }

    @Test("A pre-existing strength max survives a legacy top-set flag, a stale history cutoff and a return")
    func legacy() throws {
        let past = try program([[bench]])
        let row = try #require(past.nextWorkout?.liftExercises.first)
        row.setProgression(rirTarget: 1, code: WorkoutExercise.LiftCode.strength, note: nil)
        row.powerJackLoadTargetValue = 235
        row.powerJackTopSetsValue = 1
        row.powerJackTopRIRValue = 3
        row.replacePlannedWorkingSets([(5, 2000), (5, 1800)])
        try log(past, at: now.addingTimeInterval(-100 * day))
        let old = past.syncState
        let export = HistoryExport.rows(for: past)
        #expect(export.contains { $0.setType == "Top" })
        func chartSession() throws -> StudySession {
            let history = HistoryParts(programs: [past], archive: [], logs: [], imported: [], exercises: [bench], calendar: .current)
            return try #require(history.workouts.values.first?.sessions.first)
        }
        let chart = try chartSession()
        let best = try #require(chart.best?.tenthsPounds)
        let next = try program([[bench]])
        let workout = try #require(next.nextWorkout)
        next.prepareToStart(workout, at: now)
        #expect(workout.liftExercises.first?.backFromBreakValue != nil)
        #expect(workout.liftExercises.first?.topSets == 0)
        #expect(row.liftMaxPounds == 235)
        #expect(HistoryExport.rows(for: past) == export)
        #expect(past.syncState == old)
        let after = try chartSession()
        #expect(after == chart)
        #expect(after.best?.tenthsPounds == best)
    }

    @Test("Bodyweight, added weight, bands, timed and never-trained lifts stay as planned")
    func noWeight() throws {
        let rows = [Equipment.bodyweight, .loadableBodyweight, .bands, .dumbbell].map {
            Exercise(exerciseName: $0.rawValue, exerciseEquipment: $0, primaryMuscleFocus: .chest, userCreated: true)
        }
        rows.last?.isTimed = true
        let training = try program([rows + [bench]])
        let workout = try #require(training.nextWorkout)
        let before = workout.syncState
        #expect(training.returnPrompt(for: workout, at: now) == nil)
        training.prepareToStart(workout, at: now)
        #expect(workout.syncState == before)
    }

    @Test("Only completed working sets of the exercise actually performed reset the clock")
    func substitutionAndWarmup() throws {
        let db = Exercise(exerciseName: "Dumbbell press", exerciseEquipment: .dumbbell, primaryMuscleFocus: .chest)
        let training = try program([[bench], [bench], [bench, db]])
        try log(training, at: now.addingTimeInterval(-35 * day))
        let dayTwo = try #require(training.nextWorkout)
        let slot = try #require(dayTwo.liftExercises.first)
        let yesterday = now.addingTimeInterval(-day)
        dayTwo.startAndCascade(at: yesterday)
        if let warmup = slot.warmupSets.first { slot.log(weightTenthsPounds: 2000, reps: 5, on: warmup, at: yesterday) }
        slot.substitute(with: db)
        for set in slot.workingSets { slot.log(weightTenthsPounds: 600, reps: 8, on: set, at: yesterday) }
        training.finishWorkout(dayTwo)
        let dayThree = try #require(training.nextWorkout)
        let lifts = dayThree.liftExercises
        #expect(PlanReview.breakStart(for: lifts[0], in: training, at: now) != nil)
        #expect(PlanReview.breakStart(for: lifts[1], in: training, at: now) == nil)
        #expect(training.returnPrompt(for: dayThree, at: now) == nil)
        training.prepareToStart(dayThree, at: now)
        #expect(lifts[0].backFromBreakValue == true)
        #expect(dayThree.liftExercises.last?.backFromBreakValue == nil)
    }

    @Test("A completed run breaks a full workout gap without changing the lift's clock")
    func cardioGap() throws {
        let date = Date.now.addingTimeInterval(60)
        let training = try program([[bench], [ExerciseCatalog.cardio(in: context)], [bench]])
        try log(training, at: date.addingTimeInterval(-28 * day))
        let cardio = try #require(training.nextWorkout)
        cardio.startAndCascade()
        let step = try #require(cardio.workoutExercises.first)
        step.completeCardio(seconds: 1200, meters: 3000)
        training.finishWorkout(cardio)
        let workout = try #require(training.nextWorkout)
        #expect(training.returnPrompt(for: workout, at: date) == nil)
        training.prepareToStart(workout, at: date)
        #expect(workout.liftExercises.first?.backFromBreakValue != nil)
    }

    @Test("An imported direct lift can trigger review and a later unweighted import keeps it silent")
    func importedHistory() throws {
        let training = try program([[bench]])
        let workout = try #require(training.nextWorkout)
        let past = ImportedSet()
        past.exerciseKey = try #require(bench.syncKey)
        past.trainingDay = "2025-04-01"
        past.weightTenthsPounds = 1500
        past.reps = 6
        context.insert(past)
        try context.save()
        #expect(training.returnPrompt(for: workout, at: now) != nil)
        let recent = ImportedSet()
        recent.trainingDay = "2025-06-12"
        recent.durationSeconds = 1800
        context.insert(recent)
        try context.save()
        #expect(training.returnPrompt(for: workout, at: now) == nil)
        training.prepareToStart(workout, at: now)
        #expect(workout.liftExercises.first?.backFromBreakValue != nil)
    }

    @Test("A lift away past the 84-day cutoff starts from its old max, and an entered max still wins")
    func oldMax() throws {
        try log(program([[bench]]), at: now.addingTimeInterval(-120 * day))
        let training = try program([[bench], [bench]])
        let workout = try #require(training.nextWorkout)
        #expect(LiftMax.current(for: bench, now: now) == nil)
        training.prepareToStart(workout, at: now)
        let row = try #require(workout.liftExercises.first)
        #expect(row.backFromBreakValue != nil)
        #expect(row.workingSets.allSatisfy { $0.weightTenthsPlannedPounds != nil })
        bench.enterMax(pounds: 180, at: now.addingTimeInterval(-day))
        let later = training.programWeeks[0].workouts[1]
        training.prepareToStart(later, at: now)
        // The first set back decides here too.
        #expect(later.liftExercises.first?.backFromBreakValue == true)
        #expect(LiftMax.current(for: bench, now: now) == 180)
    }

    @Test("An original target survives removing sets and repeated slots are paired by occurrence")
    func repeatedRows() throws {
        let curl = Exercise(exerciseName: "Curl", exerciseEquipment: .dumbbell, primaryMuscleFocus: .biceps)
        let training = try program([[bench, curl, bench]], weeks: 4)
        for i in 0...1 {
            let workout = try #require(training.nextWorkout)
            let rows = workout.liftExercises.filter { $0.exercise === bench }
            for (row, load) in zip(rows, [1500, 1200]) {
                row.replacePlannedWorkingSets([(10, load), (10, load), (10, load)])
            }
            let date = now.addingTimeInterval(Double(i - 2) * 7 * day)
            workout.startAndCascade(at: date)
            for row in rows {
                row.removeLastSet()
                for set in row.workingSets { row.log(weightTenthsPounds: 1400, reps: 10, on: set, at: date) }
            }
            workout.skipRemainingSets()
            training.finishWorkout(workout)
        }
        let workout = try #require(training.nextWorkout)
        let rows = workout.liftExercises.filter { $0.exercise === bench }
        let second = try #require(rows.last)
        workout.moveForThisWeek(to: 3)
        #expect(PlanReview.previousMiss(for: second, in: training)?.originalWorkingVolumeValue == 36_000)
        #expect(PlanReview.previousMiss(for: rows[0], in: training)?.originalWorkingVolumeValue == 45_000)
    }

    @Test("A lowered weight fits the equipment without passing the plan or last week's weight")
    func rounding() {
        let bar = LoadGrid(unit: .pounds, step: 5, isBarbell: true)
        #expect(PlanReview.lowered(2050, to: 1947, atMost: 2050, grid: bar) == 1950)
        #expect(PlanReview.lowered(2050, to: 2050, atMost: 2050, grid: bar) == 2050)
        #expect(PlanReview.lowered(1950, to: 2000, atMost: 2000, grid: bar) == 1950)
        let owned = LoadGrid(unit: .pounds, owned: [50, 80, 100])
        #expect(PlanReview.lowered(1000, to: 985, atMost: 985, grid: owned) == 800)
        // Changing gyms can put every available weight above last week's.
        #expect(PlanReview.lowered(800, to: 450, atMost: 450, grid: owned) == 800)
    }
}
