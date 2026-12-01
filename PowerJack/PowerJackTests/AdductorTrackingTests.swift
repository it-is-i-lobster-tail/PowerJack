import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct AdductorTrackingTests {
    @Test("Template focus and mixed muscle groups survive storage and Watch sync")
    func storageAndSnapshots() throws {
        let container = try PowerJackSchema.makeModelContainer(inMemory: true)
        let exercise = Exercise(exerciseName: "Inner thigh", exerciseEquipment: .cable, primaryMuscleFocus: .adductors,
                                secondaryMuscles: [.glutes, .quads], userCreated: true)
        exercise.assignSyncID()
        let template = TemplateProgram(templateName: "Legs", workoutsPerWeek: 1, templateMuscleFocus: [.adductors, .quads])
        let program = Program(programLengthWeeks: 2, templateProgram: template)
        container.mainContext.insert(exercise)
        container.mainContext.insert(program)
        try container.mainContext.save()
        let context = ModelContext(container)
        let stored = try #require(context.fetch(FetchDescriptor<Exercise>()).first)
        let storedProgram = try #require(context.fetch(FetchDescriptor<Program>()).first)
        #expect(stored.primaryMuscle == .adductors)
        #expect(storedProgram.templateMuscleFocus == [.adductors, .quads])
        #expect(storedProgram.templateProgram?.templateMuscleFocus == [.adductors, .quads])

        let focus = try #require(storedProgram.syncState)
        #expect(focus.templateMuscleFocus == [.quads])
        #expect(try Program(snapshot: JSONDecoder().decode(ProgramState.self, from: JSONEncoder().encode(focus))).templateMuscleFocus == [.adductors, .quads])
        let primary = try #require(stored.syncState)
        #expect(primary.primaryMuscle == .quads)
        #expect(Exercise(snapshot: primary).primaryMuscle == .adductors)
        stored.primaryMuscle = .glutes
        stored.secondaryMuscles = [.adductors, .quads]
        let mixed = try #require(stored.syncState)
        #expect(mixed.secondaryMuscles == [.quads])
        #expect(try Exercise(snapshot: JSONDecoder().decode(ExerciseState.self, from: JSONEncoder().encode(mixed))).secondaryMusclesInOrder == [.adductors, .quads])

        // Older snapshots omit the detail. A known catalog ID still identifies an adduction exercise.
        var legacy = mixed
        legacy.secondaryMuscleNames = nil
        legacy.primaryIsAdductors = nil
        legacy.primaryMuscle = .quads
        #expect(Exercise(snapshot: legacy).primaryMuscle == .quads)
        #expect(Exercise(snapshot: legacy).secondaryMuscles == [.quads])
        legacy.catalogID = "machine-hip-adduction"
        #expect(Exercise(snapshot: legacy).primaryMuscle == .adductors)
    }

    @Test("Volume credits adductors separately and recovers only attributable historical sets")
    func volumeAndBackfill() throws {
        let container = try PowerJackSchema.makeModelContainer(inMemory: true)
        let context = container.mainContext
        try ExerciseCatalog.seed(in: context)
        let catalog = try context.fetch(FetchDescriptor<Exercise>())
        let machine = try #require(catalog.first { $0.catalogID == "machine-hip-adduction" })
        let cable = try #require(catalog.first { $0.catalogID == "cable-hip-adduction" })
        #expect(machine.primaryMuscle == .adductors && cable.primaryMuscle == .adductors)
        let other = Exercise(exerciseName: "Mixed leg work", exerciseEquipment: .machine, primaryMuscleFocus: .glutes,
                             secondaryMuscles: [.quads, .adductors], userCreated: true)
        let workout = Workout(order: 0)
        context.insert(workout)
        context.insert(other)
        for exercise in [machine, other] {
            let slot = try #require(workout.addWorkoutExercise(exercise: exercise))
            let working = try #require(slot.addSet())
            working.start()
            working.complete()
        }
        #expect(workout.loggedSetsByMuscle == [.glutes: 1, .quads: 0.5, .adductors: 1.5])
        let current = WorkoutLog(date: .now, setsByMuscle: workout.loggedSetsByMuscle, sessionID: workout.syncID)
        #expect(current.sets(for: .quads) == 0.5 && current.sets(for: .adductors) == 1.5)

        // A legacy session only tracked the old machine and a quad-assisting set.
        other.secondaryMuscles = [.quads]
        machine.primaryMuscle = .quads
        let legacy = WorkoutLog(date: .now, setsByMuscle: [.quads: 1.5], sessionID: workout.syncID)
        let incomplete = WorkoutLog(date: .now, setsByMuscle: [.quads: 4], sessionID: workout.syncID)
        let unlinked = WorkoutLog(date: .now, setsByMuscle: [.quads: 6])
        for log in [legacy, incomplete, unlinked] {
            log.adductorsValue = nil
            context.insert(log)
        }
        try context.save()
        #expect(try ExerciseCatalog.removeDuplicates(in: context))
        #expect(try !ExerciseCatalog.removeDuplicates(in: context))
        #expect(legacy.sets(for: .adductors) == 1 && legacy.sets(for: .quads) == 0.5)
        #expect(incomplete.sets(for: .quads) == 4 && incomplete.sets(for: .adductors) == 0)
        #expect(unlinked.sets(for: .quads) == 6 && unlinked.sets(for: .adductors) == 0)
    }

    @Test("Archived sets, CSV exports and chart search use the distinct group")
    func archivedTracking() {
        let row = HistoryRow(programID: UUID(), workoutEnded: .now, exerciseName: "Hip Adduction",
                             exerciseKey: "catalog:machine-hip-adduction", primaryMuscle: "Quads",
                             setType: "Working", setStatus: "Complete", reps: 10)
        let archived = ArchivedRow(row: row, batchID: UUID(), savedAt: .now, programStarted: .now, order: 0)
        #expect(HistoryParts.archived([archived], live: []).first?.session?.primary == .adductors)
        #expect(HistoryExport.csv(for: [], saved: [archived]).contains(",Adductors,"))
        var custom = row
        custom.exerciseKey = "own:\(UUID())"
        #expect(custom.trackedPrimaryMuscle == "Quads")
        for term in ["adductors", "inner thighs"] {
            #expect(ChartQuery(term, history: ChartSearchFixture.empty).muscles == [.adductors])
        }
    }

    @Test("Lists show adductors beside quads, and inner-thigh lifts credit them")
    func displayOrderAndHelpers() {
        #expect(Muscle.displayOrder.count == Muscle.allCases.count)
        #expect(Set(Muscle.displayOrder) == Set(Muscle.allCases))
        let quads = Muscle.displayOrder.firstIndex(of: .quads)!
        #expect(Muscle.displayOrder[quads + 1] == .adductors)
        for id in ["sumo-deadlift", "lateral-lunge"] {
            #expect(ExerciseCatalog.entriesByID[id]?.secondaryMuscles.contains(.adductors) == true, "\(id)")
        }
    }
}
