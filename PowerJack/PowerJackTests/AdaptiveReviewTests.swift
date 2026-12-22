import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct AdaptiveReviewTests {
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
        try log(training, at: now.addingTimeInterval(-14 * day - seconds))
        let workout = try #require(training.nextWorkout)
        let row = try #require(workout.liftExercises.first)
        row.replacePlannedWorkingSets([(8, 1800), (10, 1750)])
        #expect((training.returnPrompt(for: workout, at: now) != nil) == (seconds >= 0))
        training.prepareToStart(workout, at: now)
        #expect((row.returnForecast != nil) == (seconds >= 0))
        #expect(row.workingSets.map(\.repsPlanned) == [8, 10])
        let weights = row.workingSets.map(\.weightTenthsPlannedPounds)
        if seconds < 0 { #expect(weights == [1800, 1750]) }
        training.prepareToStart(workout, at: now)
        #expect(row.workingSets.map(\.weightTenthsPlannedPounds) == weights)
        workout.startAndCascade(at: now)
        #expect(training.returnPrompt(for: workout, at: now) == nil)
    }

    @Test("Related work prevents a full-break prompt but never resets the direct clock", arguments: [true, false])
    func individualReturn(focus: Bool) throws {
        let db = Exercise(exerciseName: "Dumbbells", exerciseEquipment: .dumbbell, primaryMuscleFocus: .chest, userCreated: true)
        let history = try program([[db], [bench]] + Array(repeating: [db], count: 5))
        try log(history, at: now.addingTimeInterval(-43 * day), weight: 500)
        try log(history, at: now.addingTimeInterval(-42 * day))
        for index in 1...5 {
            try log(history, at: now.addingTimeInterval(Double(-42 + 7 * index) * day), weight: 500 + 20 * index)
        }
        let saved = HistoryExport.rows(for: history)
        let training = try program([[bench]], focus: focus ? [.chest] : [])
        let workout = try #require(training.nextWorkout)
        let row = try #require(workout.liftExercises.first)
        row.replacePlannedWorkingSets([(6, 1600), (10, 1500)])
        #expect(training.returnPrompt(for: workout, at: now) == nil)
        training.prepareToStart(workout, at: now)
        let forecast = try #require(row.returnForecast)
        #expect(forecast.signals.count == 1)
        #expect(forecast.signals.first?.source == db.syncKey)
        #expect(forecast.pounds > forecast.baselinePounds)
        #expect(row.workingSets.map(\.repsPlanned) == [6, 10])
        #expect(HistoryExport.rows(for: history) == saved)
    }

    @Test("The next ordinary strength day uses the completed return, without changing the started plan",
          arguments: [3, 5])
    func learnFromCompletedReturn(reps: Int) throws {
        bench.catalogID = StrengthLifts.benchID
        let training = try program([[bench], [bench], [bench]], type: .strength)
        try log(training, at: now.addingTimeInterval(-42 * day))
        let returning = try #require(training.nextWorkout)
        training.prepareToStart(returning, at: now)
        let row = try #require(returning.liftExercises.first)
        let frozen = try #require(row.returnForecast)
        let loads = row.workingSets.map(\.weightTenthsPlannedPounds)
        let weight = try #require(row.workingSets.first?.weightTenthsPlannedPounds)
        returning.startAndCascade(at: now)
        for set in row.workingSets {
            row.log(weightTenthsPounds: weight, reps: reps, on: set, at: now.addingTimeInterval(60 + Double(set.order)))
            #expect(row.returnForecast == frozen)
            #expect(row.workingSets.map(\.weightTenthsPlannedPounds) == loads)
        }
        row.addFeedback(feedback: ExerciseFeedback(repsInReserve: .one, levelOfPain: .none))
        returning.skipRemainingSets()
        training.finishWorkout(returning)
        try context.save()
        let next = try #require(training.nextWorkout)
        let later = now.addingTimeInterval(4 * day)
        #expect(training.returnPrompt(for: next, at: later) == nil)
        training.prepareToStart(next, at: later)
        let upcoming = try #require(next.liftExercises.first)
        #expect(upcoming.returnForecast == nil)
        let nextMax = try #require(upcoming.liftMaxPounds)
        if reps == 3 {
            #expect(nextMax < frozen.pounds)
        } else {
            #expect(nextMax >= frozen.pounds && nextMax <= frozen.pounds * 1.03)
        }
        let history = AdaptiveHistory(program: training, at: later)
        let outcome = try #require(history.latest(bench.adaptiveKey))
        #expect(outcome.forecast == frozen)
    }

    @Test("No persists across programs until Settings re-enables the review")
    func optOut() throws {
        let name = "AdaptiveReviewTests.\(UUID())"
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
        #expect(workout.liftExercises.first?.returnForecast == nil)
        defaults.set(true, forKey: AppSettings.Key.adjustAfterBreaks)
        training.prepareToStart(workout, at: now, defaults: defaults)
        #expect(workout.liftExercises.first?.returnForecast != nil)
    }

    @Test("A weekly miss is strictly below 90%, with every added set counted against the original target")
    func volume() throws {
        #expect(AdaptiveReview.missed(planned: 30_000, completed: 26_999))
        #expect(!AdaptiveReview.missed(planned: 30_000, completed: 27_000))
        #expect(!AdaptiveReview.missed(planned: 30_000, completed: 30_500))
        #expect(!AdaptiveReview.missed(planned: 0, completed: 0))
        #expect(!AdaptiveReview.missed(planned: nil, completed: 0))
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
        #expect(AdaptiveReview.previousMiss(for: row, in: training) == nil)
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
        #expect(AdaptiveReview.previousMiss(for: row, in: training) != nil)
        let name = "AdaptiveReviewTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(false, forKey: AppSettings.Key.adjustAfterBreaks)
        row.replacePlannedWorkingSets([(8, 1300), (8, 1300)])
        training.prepareToStart(workout, at: now, defaults: defaults)
        #expect(row.returnForecast == nil)
        #expect(row.workingSets.allSatisfy { ($0.weightTenthsPlannedPounds ?? Int.max) <= 1000 })
        training.programWeeks[1].setBlock(kind: .deload, blockWeek: 2)
        #expect(AdaptiveReview.previousMiss(for: row, in: training) == nil)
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
        #expect(AdaptiveReview.previousMiss(for: first, in: training) == nil)
        #expect((first.workingSets.first?.weightTenthsPlannedPounds ?? 0) > 1500)
        try log(training, at: now, weight: 2000)
        let friday = try #require(training.nextWorkout)
        let second = try #require(friday.liftExercises.first)
        let start = now.addingTimeInterval((afterBreak ? 28 : 4) * day)
        for _ in 0...1 {
            training.prepareToStart(friday, at: start)
            #expect((second.returnForecast != nil) == afterBreak)
            #expect((second.liftMaxPounds ?? 0) > 180)
            #expect(second.workingSets.count == 5)
            #expect(second.workingSets.allSatisfy { $0.repsPlanned == 5 && ($0.weightTenthsPlannedPounds ?? Int.max) <= 1500 })
        }
    }

    @Test("A pre-existing strength max survives a legacy top-set flag, a stale history cutoff and a forecast")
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
        #expect(workout.liftExercises.first?.returnForecast != nil)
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
        #expect(AdaptiveHistory.hasGap(for: bench, in: training, at: now))
        #expect(!AdaptiveHistory.hasGap(for: db, in: training, at: now))
        #expect(training.returnPrompt(for: dayThree, at: now) == nil)
        training.prepareToStart(dayThree, at: now)
        let forecast = try #require(dayThree.liftExercises.first?.returnForecast)
        #expect(forecast.signals.isEmpty)
        #expect(dayThree.liftExercises.last?.returnForecast == nil)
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
        #expect(workout.liftExercises.first?.returnForecast != nil)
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
        #expect(workout.liftExercises.first?.returnForecast != nil)
    }

    @Test("An entered max and the 84-day history cutoff are separate from a return")
    func oldMax() throws {
        try log(program([[bench]]), at: now.addingTimeInterval(-120 * day))
        let training = try program([[bench], [bench]])
        let workout = try #require(training.nextWorkout)
        #expect(LiftMax.current(for: bench, now: now) == nil)
        training.prepareToStart(workout, at: now)
        let row = try #require(workout.liftExercises.first)
        #expect(row.returnForecast != nil)
        #expect(row.workingSets.allSatisfy { $0.weightTenthsPlannedPounds != nil })
        bench.enterMax(pounds: 180, at: now.addingTimeInterval(-day))
        let later = training.programWeeks[0].workouts[1]
        #expect(training.returnPrompt(for: later, at: now) == nil)
        training.prepareToStart(later, at: now)
        #expect(later.liftExercises.first?.returnForecast == nil)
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
        #expect(AdaptiveReview.previousMiss(for: second, in: training)?.originalWorkingVolumeValue == 36_000)
        #expect(AdaptiveReview.previousMiss(for: rows[0], in: training)?.originalWorkingVolumeValue == 45_000)
    }

    @Test("Strength percentages and owned equipment respect the cap after rounding")
    func rounding() throws {
        let grid = LoadGrid(unit: .pounds, step: 5, isBarbell: true)
        for (reps, deload, expected) in [(5, false, 1700), (3, false, 1800), (5, true, 1400)] {
            #expect(AdaptiveReview.load(planned: 2050, reps: reps, strength: true, deload: deload, grid: grid,
                                        maxPounds: 200, forecast: nil, missCap: 2050) == expected)
        }
        let owned = LoadGrid(unit: .pounds, owned: [50, 80, 100])
        #expect(AdaptiveReview.load(planned: 1000, reps: 8, strength: false, deload: false, grid: owned,
                                    maxPounds: 200, forecast: nil, missCap: 985) == 800)
        // Changing gyms can put every available weight above the old prescription.
        #expect(AdaptiveReview.load(planned: 800, reps: 8, strength: false, deload: false, grid: owned,
                                    maxPounds: 200, forecast: nil, missCap: 450) == 800)
    }
}
