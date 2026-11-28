//
//  CardioStepTests.swift
//  PowerJackTests
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

/// Cardio steps: a run in Wind Run between lifts. No sets, no progression, handed to Wind Run through the
/// App Group as a PowerJack Run, and done when Wind Run sends back the run.
@MainActor
struct CardioStepTests {
    private let container = PowerJackSeed.makeInMemoryContainer()
    private let store = PowerJackRunStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent("CardioStepTests-\(UUID().uuidString)"))
    private let day = Date(timeIntervalSince1970: 1_800_000_000)

    private var context: ModelContext { container.mainContext }

    /// A program whose days are Bench, a 20 minute run, then Row.
    private func makeProgram(type: TemplateType = .hypertrophy, weeks: Int = 2, plan: CardioPlan = .time(minutes: 20)) throws -> Program {
        let bench = Exercise(exerciseName: "Bench", exerciseEquipment: .barbell, primaryMuscleFocus: .chest, minReps: 6, maxReps: 12)
        let row = Exercise(exerciseName: "Row", exerciseEquipment: .barbell, primaryMuscleFocus: .back, minReps: 6, maxReps: 12)
        context.insert(bench)
        context.insert(row)
        let cardio = ExerciseCatalog.cardio(in: context)
        let template = TemplateProgram(templateName: "Test", workoutsPerWeek: 1, templateMuscleFocus: [.back], templateType: type)
        let day = template.addTemplateWorkout()
        day.addTemplateExercise(exercise: bench)
        day.addTemplateExercise(exercise: cardio).cardioPlan = plan
        day.addTemplateExercise(exercise: row)
        context.insert(template)
        let program = Program(programLengthWeeks: weeks, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        return program
    }

    private func start(_ program: Program) throws -> Workout {
        let workout = try #require(program.nextWorkout)
        program.prepareToStart(workout)
        workout.startAndCascade()
        try context.save()
        return workout
    }

    private func logLifts(_ workout: Workout) {
        for exercise in workout.liftExercises {
            for set in exercise.workoutSets {
                set.reps = 10
                set.weightTenthsPounds = 1_000
                set.complete()
            }
            exercise.addFeedback(feedback: ExerciseFeedback(levelOfEffort: .challenge, levelOfPain: .none))
        }
    }

    // MARK: The plan

    @Test func aCardioStepHasNoSetsAndKeepsItsRun() throws {
        let program = try makeProgram()
        let workout = try #require(program.nextWorkout)
        let steps = workout.workoutExercises
        #expect(steps.map(\.isCardio) == [false, true, false])
        #expect(steps[1].workoutSets.isEmpty)
        #expect(steps[1].cardioPlan == .time(minutes: 20))
        #expect(!steps[0].workoutSets.isEmpty && !steps[2].workoutSets.isEmpty)
        #expect(workout.liftExercises.count == 2)
    }

    @Test(arguments: [TemplateType.hypertrophy, .strength, .powerJack])
    func nextWeekRunsTheSameStepAndStillPlansEveryLift(type: TemplateType) throws {
        let program = try makeProgram(type: type)
        let workout = try start(program)
        logLifts(workout)
        workout.workoutExercises[1].completeCardio(seconds: 1_200, meters: 4_000)
        let next = try #require(program.finishWorkout(workout))
        let steps = next.workoutExercises
        #expect(steps.map(\.isCardio) == [false, true, false])
        #expect(steps[1].workoutSets.isEmpty)
        #expect(steps[1].cardioPlan == .time(minutes: 20))
        #expect(steps[1].cardioResult == nil)
        // The planner gave each lift its own plan, not the one beside it.
        #expect(steps[0].exercise?.exerciseName == "Bench" && !steps[0].workingSets.isEmpty)
        #expect(steps[2].exercise?.exerciseName == "Row" && !steps[2].workingSets.isEmpty)
    }

    @Test func aCardioStepIsNeverOfferedInThePicker() throws {
        _ = try makeProgram()
        let exercises = try context.fetch(FetchDescriptor<Exercise>())
        #expect(exercises.contains { $0.isCardio })
        let results = ExercisePickerResults(exercises: exercises, index: nil, query: "", muscles: [], mode: .add)
        #expect(!results.matches.contains { $0.isCardio })
    }

    @Test func theCardioExerciseIsMadeOnce() {
        let first = ExerciseCatalog.cardio(in: context)
        let second = ExerciseCatalog.cardio(in: context)
        #expect(first === second)
        #expect(first.catalogID == ExerciseCatalog.cardioID)
    }

    // MARK: Handing it to Wind Run

    @Test func startingTheWorkoutHandsEachCardioStepToWindRun() throws {
        let program = try makeProgram()
        #expect(PowerJackRunBridge.sync(in: context, store: store, unit: .kilograms, now: day) == false)
        #expect(store.entries().isEmpty)

        let workout = try start(program)
        #expect(PowerJackRunBridge.sync(in: context, store: store, unit: .kilograms, now: day))
        let entry = try #require(store.entries().first)
        #expect(store.entries().count == 1)
        #expect(entry.status == .waiting)
        #expect(entry.minutes == 20)
        #expect(entry.title == "20 min run")
        #expect(workout.workoutExercises[1].cardioRunIDValue == entry.id)
        // Nothing new the second time.
        #expect(PowerJackRunBridge.sync(in: context, store: store, unit: .kilograms, now: day) == false)
        #expect(store.entries() == [entry])
    }

    @Test func aWindRunWorkoutStepCarriesItsWorkout() throws {
        let workoutID = UUID()
        let program = try makeProgram(plan: .workout(WindRunWorkout(id: workoutID, name: "Hills", icon: nil)))
        _ = try start(program)
        PowerJackRunBridge.sync(in: context, store: store, unit: .kilograms, now: day)
        let entry = try #require(store.entries().first)
        #expect(entry.windRunWorkoutID == workoutID)
        #expect(entry.title == "Hills")
    }

    @Test func aRunSavedInWindRunMarksTheStepDoneAndMovesOn() throws {
        let program = try makeProgram()
        let workout = try start(program)
        PowerJackRunBridge.sync(in: context, store: store, now: day)
        let step = workout.workoutExercises[1]
        // Bench done, so the workout is on the cardio step.
        logLifts(workout)
        #expect(workout.currentExerciseIndex == 1)
        #expect(workout.isOnCardioStep)
        #expect(workout.activityState() == nil)

        let entry = try #require(store.entries().first)
        store.save(entry.finished(seconds: 1_351, meters: 4_020, at: day.addingTimeInterval(1_400)))
        #expect(PowerJackRunBridge.sync(in: context, store: store, now: day))
        #expect(step.status == .complete)
        #expect(step.cardioResult?.seconds == 1_351)
        #expect(step.cardioResult?.meters == 4_020)
        #expect(step.isDone)
        #expect(!workout.isOnCardioStep)
        // The result is copied, so the entry goes.
        #expect(store.entries().isEmpty)
    }

    @Test func skippingTheStepTakesItOutOfWindRun() throws {
        let program = try makeProgram()
        let workout = try start(program)
        PowerJackRunBridge.sync(in: context, store: store, now: day)
        let step = workout.workoutExercises[1]
        step.skipRemainingSets()
        #expect(step.status == .skipped)
        PowerJackRunBridge.sync(in: context, store: store, now: day)
        #expect(store.entries().first?.status == .skipped)

        // A run Wind Run saves later doesn't undo the skip: the first to finish wins.
        let skipped = try #require(store.entries().first)
        store.save(PowerJackRun.merged(skipped, skipped).finished(seconds: 600, meters: 1_000, at: day))
        #expect(store.entries().first?.status == .skipped)
        PowerJackRunBridge.sync(in: context, store: store, now: day)
        #expect(step.status == .skipped)
        #expect(step.cardioResult == nil)
        #expect(store.entries().isEmpty)
    }

    @Test func finishingTheWorkoutWithTheStepUndoneSkipsIt() throws {
        let program = try makeProgram()
        let workout = try start(program)
        PowerJackRunBridge.sync(in: context, store: store, now: day)
        logLifts(workout)
        workout.skipRemainingSets()
        program.finishWorkout(workout)
        PowerJackRunBridge.sync(in: context, store: store, now: day)
        #expect(store.entries().first?.status == .skipped)
        PowerJackRunBridge.sync(in: context, store: store, now: day)
        #expect(store.entries().isEmpty)
    }

    @Test func aCardioStepAddedMidWorkoutIsHandedOverThen() throws {
        let program = try makeProgram()
        let workout = try start(program)
        PowerJackRunBridge.sync(in: context, store: store, now: day)
        let layout = workout.workoutExercises.map { (workoutExercise: Optional($0), exercise: $0.exercise!, supersetID: $0.supersetID) }
            + [(workoutExercise: nil, exercise: ExerciseCatalog.cardio(in: context), supersetID: nil)]
        let applied = workout.applyLayout(layout)
        ProgramLayoutDraft.applyCardio(from: [TemplateExerciseDraft(order: 0, exercise: ExerciseCatalog.cardio(in: context), cardio: .time(minutes: 20)),
                                              TemplateExerciseDraft(order: 1, exercise: ExerciseCatalog.cardio(in: context), cardio: .distance(meters: 5_000))],
                                       to: applied)
        let added = try #require(applied.last)
        #expect(added.isCardio && added.status == .active && added.workoutSets.isEmpty)
        #expect(added.cardioPlan == .distance(meters: 5_000))
        PowerJackRunBridge.sync(in: context, store: store, unit: .kilograms, now: day)
        #expect(store.entries().count == 2)
        #expect(store.entries().contains { $0.meters == 5_000 && $0.title == "5 km run" })
    }

    @Test func aStoreInMemoryNeverDropsAnotherStoresRuns() throws {
        // The App Group is shared, so a run whose step isn't in this store may belong to the real one.
        let entry = PowerJackRun(title: "Run", minutes: 20, createdAt: day)
        store.save(entry)
        PowerJackRunBridge.sync(in: context, store: store, now: day)
        PowerJackRunBridge.sync(in: context, store: store, now: day)
        #expect(store.entries() == [entry])
    }

    @Test func noAppGroupMeansNothingHappens() throws {
        _ = try start(try makeProgram())
        #expect(PowerJackRunBridge.sync(in: context, store: nil) == false)
    }

    // MARK: The store

    @Test func theStoreStaysOutOfTheSharedAppGroup() {
        // Both apps share an App Group; a store there would be opened by the other app too.
        let url = PowerJackSchema.configuration().url
        #expect(!url.path.contains("/AppGroup/"))
        #expect(url.lastPathComponent == "default.store")
    }

    // MARK: The texts

    @Test func theStepReadsAsARun() throws {
        #expect(CardioPlan.time(minutes: 25).title(unit: .pounds) == "25 min run")
        #expect(CardioPlan.distance(meters: 1_609.344 * 3).title(unit: .pounds) == "3 mi run")
        #expect(CardioPlan.distance(meters: 5_000).title(unit: .kilograms) == "5 km run")
        #expect(CardioPlan().title(unit: .kilograms) == "Run")
        #expect(CardioPlan.resultText(seconds: 1_351, meters: 4_020, unit: .kilograms) == "22:31 · 4.02 km")
        let program = try makeProgram()
        #expect(program.nextWorkout?.workoutExercises[1].workingSetsDoneText == "Run in Wind Run")
    }
}

/// The entry PowerJack and Wind Run share, and its merge rule. The same file is in both apps.
struct PowerJackRunEntryTests {
    private let day = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func anEntryReadsBackAndAnUnknownStatusIsFinal() throws {
        let entry = PowerJackRun(title: "Run", minutes: 20, createdAt: day).finished(seconds: 60, meters: 200, at: day)
        #expect(try JSONDecoder().decode(PowerJackRun.self, from: try JSONEncoder().encode(entry)) == entry)
        let json = #"{"id":"\#(UUID().uuidString)","title":"Run","createdAt":0,"updatedAt":0,"status":"later","version":9,"extra":1}"#
        #expect(try JSONDecoder().decode(PowerJackRun.self, from: Data(json.utf8)).status == .skipped)
    }

    @Test func theFirstResultWins() {
        let waiting = PowerJackRun(title: "Run", createdAt: day)
        let first = waiting.finished(seconds: 1, meters: 1, at: day.addingTimeInterval(10))
        let later = waiting.skipped(at: day.addingTimeInterval(20))
        #expect(PowerJackRun.merged(first, later) == first)
        #expect(PowerJackRun.merged(later, first) == first)
        #expect(PowerJackRun.merged(first, waiting) == first)
        #expect(PowerJackRun.merged(waiting, first) == first)
    }

    @Test func linksCarryTheEntry() {
        let id = UUID()
        #expect(PowerJackRun.id(in: PowerJackRun.powerJackURL(id: id)) == id)
        #expect(PowerJackRunBridge.isReturnLink(PowerJackRun.powerJackURL(id: id)))
        #expect(!PowerJackRunBridge.isReturnLink(RestActivityAttributes.currentExerciseURL))
    }
}
