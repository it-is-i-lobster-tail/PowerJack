//
//  BandsTests.swift
//  PowerJackTests
//
//  Bands: how band exercises are stored so older versions read them, the band lists and their seed,
//  band sets, plans moving up a band, the export, the Data tab and the import.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct BandsTests {
    private let container = PowerJackSeed.makeInMemoryContainer()
    private var context: ModelContext { container.mainContext }

    // MARK: Storage

    @Test("A band exercise is stored as bodyweight plus a flag, so older versions see reps only")
    func storedAsBodyweight() throws {
        let exercise = Exercise(exerciseName: "Band Pull-Apart", exerciseEquipment: .bands, primaryMuscleFocus: .shoulders)
        context.insert(exercise)
        #expect(exercise.equipment == .bands)
        #expect(exercise.usesBands && exercise.repsOnly && !exercise.addsToBodyweight)

        exercise.assignSyncID()
        let state = try #require(exercise.syncState)
        // What an older watch reads.
        #expect(state.equipment == .bodyweight)
        #expect(state.usesBands == true)
        let copy = Exercise(snapshot: state)
        #expect(copy.equipment == .bands)

        exercise.equipment = .loadableBodyweight
        #expect(!exercise.usesBands && exercise.addsToBodyweight)
        exercise.equipment = .bodyweight
        #expect(exercise.equipment == .bodyweight)
    }

    @Test("Equipment based on bands is stored as bodyweight too")
    func customEquipmentKind() {
        let loops = CustomEquipment(name: "Loop Bands", base: .bands)
        context.insert(loops)
        #expect(loops.kind == .bands)
        loops.kind = .cable
        #expect(loops.kind == .cable)
        #expect(Equipment.bands.stored == .bodyweight)
    }

    // MARK: Band lists

    @Test("The default list is Yellow, Red, Blue, Black, seeded once, with the same IDs on every device")
    func seedsDefaults() throws {
        BandList.seed(in: context, oncePerDevice: nil)
        BandList.seed(in: context, oncePerDevice: nil)
        let bands = BandList.all(in: "", context: context)
        #expect(bands.map(\.name) == ["Yellow", "Red", "Blue", "Black"])
        #expect(bands.map(\.color) == [.yellow, .red, .blue, .black])
        #expect(bands.first?.storedID == BandList.defaultID(.yellow, in: ""))

        // A saved store seeds once per device, so bands the lifter removed don't come back.
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let other = PowerJackSeed.makeInMemoryContainer()
        BandList.seed(in: other.mainContext, oncePerDevice: defaults)
        for band in BandList.all(in: "", context: other.mainContext) { other.mainContext.delete(band) }
        BandList.seed(in: other.mainContext, oncePerDevice: defaults)
        #expect(BandList.all(in: "", context: other.mainContext).isEmpty)
    }

    @Test("Each band equipment of the lifter's own gets its own list")
    func customCategory() {
        context.insert(CustomEquipment(name: "Loop Bands", base: .bands))
        context.insert(CustomEquipment(name: "Rack", base: .barbell))
        BandList.seed(in: context, oncePerDevice: nil)
        #expect(BandList.all(in: "Loop Bands", context: context).count == 4)
        #expect(BandList.all(in: "Rack", context: context).isEmpty)
        #expect(BandList.defaultID(.red, in: "Loop Bands") != BandList.defaultID(.red, in: ""))

        let exercise = Exercise(exerciseName: "Monster Walk", exerciseEquipment: .bands, primaryMuscleFocus: .glutes)
        exercise.customEquipmentName = "Loop Bands"
        #expect(exercise.bandCategory == "Loop Bands")
    }

    @Test("Two devices' seeds merge into one list after iCloud, keeping the band the lifter changed")
    func duplicateSeedsMerge() {
        BandList.seed(in: context, oncePerDevice: nil)
        let renamed = BandList.all(in: "", context: context)[1]
        renamed.name = "Light Red"
        // The other device's untouched copy of each default band.
        for (order, color) in BandList.defaults.enumerated() {
            context.insert(Band(id: BandList.defaultID(color, in: ""), name: color.name, color: color, order: order, category: ""))
        }
        #expect(BandList.all(in: "", context: context).count == 8)

        BandList.removeDuplicates(in: context)
        let bands = BandList.all(in: "", context: context)
        #expect(bands.map(\.name) == ["Yellow", "Light Red", "Blue", "Black"])
    }

    @Test("Hidden bands keep their rung for sets that used them, but plans skip them")
    func hiddenBandsKeepTheirRung() throws {
        BandList.seed(in: context, oncePerDevice: nil)
        let bands = BandList.all(in: "", context: context)
        bands[2].hidden = true
        #expect(BandList.rung(of: bands[2].storedID, in: "", context: context) == 150)
        #expect(BandList.rungPounds(in: "", context: context) == [5, 10, 20])
        #expect(BandList.band(atRung: 150, in: "", context: context)?.name == "Red")
        #expect(BandList.band(atRung: 10, in: "", context: context)?.name == "Yellow")
        #expect(BandList.visible(in: "", context: context).map(\.name) == ["Yellow", "Red", "Black"])
    }

    // MARK: Sets

    @Test("A band set logs its band, the planned one when none was picked, and no weight")
    func bandSets() throws {
        let workoutExercise = try makeStartedBandExercise(sets: 3)
        let bands = BandList.all(in: "", context: context)
        let sets = workoutExercise.workingSets

        // Picking a band carries it to the later sets still on the old one, like a weight.
        workoutExercise.enterBand(try #require(bands[1].storedID), on: sets[0])
        #expect(sets.map(\.bandID) == Array(repeating: bands[1].storedID, count: 3))
        #expect(WorkoutSet.anyUses(bands[1], in: context))
        #expect(!WorkoutSet.anyUses(bands[3], in: context))

        workoutExercise.log(weightTenthsPounds: nil, reps: 12, on: sets[0])
        #expect(sets[0].status == .complete)
        #expect(sets[0].weightTenthsPounds == nil)
        #expect(sets[0].log?.bandID == bands[1].storedID)
        #expect(sets[0].band?.name == "Red")
    }

    @Test("The watch's Digital Crown steps one band per click")
    func crownStepsThroughBands() throws {
        let workoutExercise = try makeStartedBandExercise(sets: 1)
        let workoutSet = try #require(workoutExercise.workingSets.first)
        let bands = BandList.all(in: "", context: context)
        bands[2].hidden = true
        var entry = SetEntry(for: workoutSet, unit: .pounds)
        #expect(entry.usesBands)
        #expect(entry.maxWeightSteps == 3)
        #expect(entry.weightText == "—")

        entry.weightSteps = 1
        #expect(entry.weightText == "Yellow")
        entry.weightSteps += 1
        #expect(entry.weightText == "Red")
        entry.weightSteps += 1
        #expect(entry.weightText == "Black")
        #expect(entry.changes(from: workoutSet, repsOnly: true).band == bands[3].storedID)
    }

    @Test("The voice and the Live Activity say the band")
    func calloutSaysTheBand() {
        let phrase = RestPhrase.set(weightTenthsPounds: nil, reps: 12, unit: .pounds, band: "Red")
        #expect(phrase.text == "Start set. Red band, 12 reps.")
        let rest = RestPeriod(startedAt: .now, endsAt: .now, exerciseName: "Pull-Apart", setNumber: 2, setCount: 3,
                              reps: 12, bandName: "Red")
        #expect(rest.prescriptionText == "Red band, 12 reps")
        let chip = ActivitySet(label: "1", progress: .current, reps: 12, band: "Red")
        #expect(chip.weightText(repsOnly: true) == "Red")
        #expect(chip.weightWithUnit(repsOnly: true) == "Red band")
    }

    // MARK: Plans

    @Test("Reps rise on a band until every set reaches the top of the range, then the next band at the bottom of it")
    func plansMoveUpABand() throws {
        let program = try makeBandProgram()
        let bands = BandList.all(in: "", context: context)
        try finishWeek(of: program, band: bands[1], reps: 10)
        var planned = try plannedSets(week: 1, of: program)
        #expect(planned.map(\.band) == ["Red", "Red"])
        #expect(planned.map(\.reps) == [11, 11])
        #expect(planned.allSatisfy { $0.weight == nil })

        try finishWeek(of: program, band: bands[1], reps: 12)
        planned = try plannedSets(week: 2, of: program)
        #expect(planned.map(\.band) == ["Blue", "Blue"])
        #expect(planned.map(\.reps) == [8, 8])
    }

    @Test("Plans skip a hidden band")
    func plansSkipHiddenBands() throws {
        let program = try makeBandProgram()
        let bands = BandList.all(in: "", context: context)
        bands[2].hidden = true
        try finishWeek(of: program, band: bands[1], reps: 12)
        #expect(try plannedSets(week: 1, of: program).map(\.band) == ["Black", "Black"])
    }

    // MARK: One-time substitutes

    @Test("A band exercise standing in for a weighted lift shows bands, not the lift's weight, which stays for progression")
    func bandSubstituteForWeightedLift() throws {
        let program = try makeProgram(with: Exercise(exerciseName: "Row", exerciseEquipment: .barbell, primaryMuscleFocus: .back))
        let bands = BandList.all(in: "", context: context)
        let pullApart = makeBandExercise()
        try logEarlierWorkout(of: pullApart, on: bands[2])

        let workout = try #require(program.nextWorkout)
        let row = try #require(workout.workoutExercises.first)
        for set in row.workingSets { set.weightTenthsPlannedPounds = 1350 }
        workout.startAndCascade()
        row.substitute(with: pullApart)

        let sets = row.workingSets
        #expect(sets.allSatisfy { $0.weightTenthsPlannedPounds == nil && $0.weightTenthsPounds == nil })
        #expect(sets.allSatisfy { $0.plannedBand?.name == "Blue" })
        row.log(weightTenthsPounds: nil, reps: 12, on: sets[0])
        #expect(sets[0].band?.name == "Blue")
        // Progression still reads the planned row at its planned weight.
        #expect(sets.allSatisfy { $0.progressionPlannedWeightTenthsPounds == 1350 })

        let exported = HistoryExport.rows(for: program).filter { $0.setType == "Working" }
        #expect(exported.allSatisfy { $0.targetWeightTenthsPounds == nil && $0.weightTenthsPounds == nil })
        #expect(exported.map(\.targetBand) == ["Blue", "Blue"])
        #expect(exported.map(\.band) == ["Blue", ""])
    }

    @Test("A weighted lift standing in for a band exercise shows no band, and undoing it brings the planned band back")
    func weightedSubstituteForBandExercise() throws {
        let program = try makeBandProgram()
        let bands = BandList.all(in: "", context: context)
        let workout = try #require(program.nextWorkout)
        let pullApart = try #require(workout.workoutExercises.first)
        for set in pullApart.workingSets { set.bandPlannedID = bands[1].storedID }
        workout.startAndCascade()
        let curl = Exercise(exerciseName: "Curl", exerciseEquipment: .dumbbell, primaryMuscleFocus: .biceps)
        context.insert(curl)

        pullApart.substitute(with: curl)
        #expect(pullApart.workingSets.allSatisfy { $0.upcomingBandID == nil })
        #expect(pullApart.workingSets.allSatisfy { $0.progressionPlannedWeightTenthsPounds == 100 })
        #expect(HistoryExport.rows(for: program).allSatisfy { $0.targetBand.isEmpty && $0.band.isEmpty })

        pullApart.undoSubstitute()
        #expect(pullApart.workingSets.allSatisfy { $0.plannedBand?.name == "Red" })
    }

    // MARK: History

    @Test("The export leaves the weight blank on band sets and adds Target Band and Band near the end")
    func exportColumns() throws {
        let columns = HistoryExport.columns(unit: .pounds)
        #expect(columns.suffix(4) == ["Target Band", "Band", "Target Seconds", "Seconds"])
        let band = try #require(columns.firstIndex(of: "Band"))

        let program = try makeBandProgram()
        let bands = BandList.all(in: "", context: context)
        try finishWeek(of: program, band: bands[0], reps: 12)
        let csv = HistoryExport.csv(for: [program], unit: .pounds)
        let rows = csv.split(separator: "\r\n").map { $0.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }
        let logged = try #require(rows.first { $0.count == columns.count && $0[band] == "Yellow" })
        #expect(logged[columns.firstIndex(of: "Weight (lb)")!].isEmpty)
        #expect(logged[columns.firstIndex(of: "Target Weight (lb)")!].isEmpty)
        // Week 2 was planned on Red, a band up.
        #expect(rows.contains { $0.count == columns.count && $0[band - 1] == "Red" && $0[band] == "" })
    }

    @Test("A hidden band still shows on the sets that used it, in the Data tab and the band chart")
    func hiddenBandsStillShow() throws {
        let program = try makeBandProgram()
        let bands = BandList.all(in: "", context: context)
        try finishWeek(of: program, band: bands[1], reps: 10)
        bands[1].hidden = true
        try context.save()

        let history = StudyHistory(context: context, unit: .pounds)
        let session = try #require(history.sessions.first { $0.usesBands })
        #expect(!session.loaded)
        #expect(session.done.compactMap { history.band(of: $0)?.name } == ["Red", "Red"])

        let result = history.result(for: .bands)
        guard case .bandSets(let chart) = result.figure else {
            Issue.record("No band chart: \(String(describing: result.figure))")
            return
        }
        #expect(chart.bands.map(\.name) == ["Yellow", "Red", "Blue", "Black"])
        #expect(chart.points.map(\.rank) == [1, 1])
        #expect(result.summary.contains("● Red × 10"))
    }

    @Test("FitNotes rows on a band exercise import reps only, with the band a comment names")
    func importMatchesBandComments() throws {
        BandList.seed(in: context, oncePerDevice: nil)
        let exercise = Exercise(exerciseName: "Band Row", exerciseEquipment: .bands, primaryMuscleFocus: .back, userCreated: true)
        exercise.assignSyncID()
        context.insert(exercise)
        for (order, comment) in ["red", " Blue ", "felt easy"].enumerated() {
            let set = ImportedSet()
            set.trainingDay = "2026-01-05"
            set.exerciseKey = exercise.syncKey!
            set.exerciseName = "Band Row"
            set.reps = 15
            set.weightTenthsPounds = 0
            set.comment = comment
            set.sourceOrder = order
            context.insert(set)
        }
        try context.save()

        let history = StudyHistory(context: context, unit: .pounds, today: Date(timeIntervalSince1970: 1_800_000_000))
        let session = try #require(history.sessions.first { $0.key == exercise.syncKey })
        #expect(session.usesBands && session.repsOnly && !session.loaded)
        #expect(session.sets.map(\.load) == [nil, nil, nil])
        #expect(session.sets.map { history.band(of: $0)?.name } == ["Red", "Blue", nil])
    }

    @Test("An older store upgrades with the default bands, and its sets and exercises stay as they were")
    func upgradeSeedsBands() throws {
        let fixture = try #require(UpgradeFixture.bundled.last)
        let container = try UpgradeStore.openAndVerify(fixture)
        let context = container.mainContext
        #expect(BandList.all(in: "", context: context).map(\.name) == ["Yellow", "Red", "Blue", "Black"])
        let exercises = try context.fetch(FetchDescriptor<Exercise>())
        let bandIDs = Set(ExerciseCatalog.entries.filter { $0.equipment == .bands }.map(\.id))
        #expect(Set(exercises.filter(\.usesBands).compactMap(\.catalogID)) == bandIDs)
        #expect(exercises.contains { !$0.usesBands })
        #expect(exercises.allSatisfy { $0.usesBands == ($0.catalogID.map(bandIDs.contains) ?? false) })
        let sets = try context.fetch(FetchDescriptor<WorkoutSet>())
        #expect(sets.allSatisfy { $0.bandID == nil && $0.bandPlannedID == nil })
    }

    // MARK: Helpers

    private func makeBandExercise() -> Exercise {
        let exercise = Exercise(exerciseName: "Band Pull-Apart", exerciseEquipment: .bands, primaryMuscleFocus: .shoulders,
                                userCreated: true, minReps: 8, maxReps: 12)
        context.insert(exercise)
        return exercise
    }

    private func makeStartedBandExercise(sets: Int) throws -> WorkoutExercise {
        BandList.seed(in: context, oncePerDevice: nil)
        let workout = Workout(order: 0)
        context.insert(workout)
        let workoutExercise = try #require(workout.addWorkoutExercise(exercise: makeBandExercise()))
        for _ in 0..<sets { _ = workoutExercise.addSet() }
        workout.startAndCascade()
        return workoutExercise
    }

    private func makeBandProgram() throws -> Program {
        try makeProgram(with: makeBandExercise())
    }

    private func makeProgram(with exercise: Exercise) throws -> Program {
        BandList.seed(in: context, oncePerDevice: nil)
        context.insert(exercise)
        let template = TemplateProgram(templateName: "Bands", workoutsPerWeek: 1, templateMuscleFocus: [.shoulders], templateType: .hypertrophy)
        template.addTemplateWorkout().addTemplateExercise(exercise: exercise)
        context.insert(template)
        let program = Program(programLengthWeeks: 4, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        return program
    }

    /// Logs two sets of `exercise` on `band` in a workout of its own.
    private func logEarlierWorkout(of exercise: Exercise, on band: Band) throws {
        let workout = Workout(order: 0)
        context.insert(workout)
        let row = try #require(workout.addWorkoutExercise(exercise: exercise))
        _ = row.addSet()
        _ = row.addSet()
        workout.startAndCascade()
        for set in row.workingSets {
            set.bandID = band.storedID
            row.log(weightTenthsPounds: nil, reps: 12, on: set)
        }
    }

    /// Logs every working set on `band` at `reps`, hard enough that no set is added, then plans the next week.
    private func finishWeek(of program: Program, band: Band, reps: Int) throws {
        let workout = try #require(program.nextWorkout)
        if workout.status == .planned { workout.startAndCascade() }
        for exercise in workout.workoutExercises {
            for set in exercise.workoutSets where !set.isWarmup {
                set.bandID = band.storedID
                exercise.log(weightTenthsPounds: nil, reps: reps, on: set)
            }
            for set in exercise.warmupSets where set.status == .active { set.skip() }
            exercise.addFeedback(feedback: ExerciseFeedback(levelOfEffort: .veryHard, levelOfPain: .none))
            exercise.completeAndCascade()
        }
        if let week = program.programWeek(containing: workout),
           let nextWeek = program.programWeeks.first(where: { $0.order == week.order + 1 }),
           nextWeek.workouts.isEmpty {
            ProgressionPlanner.build(nextWeek, in: program)
        }
        program.finishWorkout(workout)
        try context.save()
    }

    private func plannedSets(week: Int, of program: Program) throws -> [(band: String?, reps: Int?, weight: Int?)] {
        let workout = try #require(program.programWeeks[week].workouts.first)
        let workoutExercise = try #require(workout.workoutExercises.first)
        return workoutExercise.workingSets.map { ($0.plannedBand?.name, $0.repsPlanned, $0.weightTenthsPlannedPounds) }
    }
}

@MainActor
struct BandSnapshotTests {
    @Test("The iPhone sends its bands straight to the watch, which keeps one copy of each")
    func snapshotCarriesBands() throws {
        let phone = PowerJackSeed.makeInMemoryContainer()
        BandList.seed(in: phone.mainContext, oncePerDevice: nil)
        BandList.all(in: "", context: phone.mainContext)[1].name = "Light Red"
        try phone.mainContext.save()
        let snapshot = try ProgramSnapshot.make(in: phone.mainContext, applied: [:])
        #expect(snapshot.bands?.count == 4)

        let watch = PowerJackSeed.makeInMemoryContainer()
        try snapshot.apply(to: watch.mainContext)
        try snapshot.apply(to: watch.mainContext)
        #expect(BandList.all(in: "", context: watch.mainContext).map(\.name) == ["Yellow", "Light Red", "Blue", "Black"])
    }
}
