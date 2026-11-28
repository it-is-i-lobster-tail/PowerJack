//
//  PowerJackRunBridge.swift
//  PowerJack
//
//  PowerJack's side of PowerJack Run: hands each cardio step to Wind Run as an entry in the App Group the two
//  apps share, and takes back the run's time and distance. Works with no network and no iCloud.
//

import Foundation
import OSLog
import SwiftData
import UIKit

enum PowerJackRunBridge {
    /// Whether Wind Run is on this iPhone, so a cardio step can be added. Wind Run must be installed to run one.
    static var isWindRunInstalled: Bool {
        return UIApplication.shared.canOpenURL(URL(string: "\(PowerJackRun.windRunScheme)://")!)
    }

    /// Wind Run's own workouts, for the cardio picker. Empty until Wind Run has opened once.
    static func windRunWorkouts(store: PowerJackRunStore? = .shared) -> [WindRunWorkout] {
        (store?.windRunWorkouts() ?? []).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Brings the entries and the cardio steps in line, whichever changed:
    /// - a step in a workout under way gets an entry, waiting, when it has none (at the start, or when added
    ///   mid-workout),
    /// - a run Wind Run saved marks its step done with its time and distance, and the workout moves on,
    /// - a step skipped here, or left undone when the workout finished, marks its entry skipped, so it leaves
    ///   Wind Run's phone and watch,
    /// - an entry is removed once its result is copied, and a skipped one a week later, so a run saved before
    ///   the skip still lands.
    /// Done and skipped are final on both sides, and the first result wins.
    /// - Returns: Whether any step changed. The caller saves.
    @MainActor
    @discardableResult
    static func sync(in context: ModelContext, store: PowerJackRunStore? = .shared, unit: WeightUnit = .current, now: Date = .now) -> Bool {
        guard let store else { return false }
        var changed = false
        let rows = cardioRows(in: context)
        let byRunID = Dictionary(rows.compactMap { row in row.cardioRunIDValue.map { ($0, row) } }, uniquingKeysWith: { first, _ in first })
        store.removeStale(now: now)
        var entries = Dictionary(store.entries().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        for entry in entries.values {
            // A run whose step isn't here is left alone: on this device its step may not have synced in yet.
            // A step taken out in Edit Days marks its run skipped (`stepsRemoved`), and a waiting one goes after
            // a week either way.
            guard let row = byRunID[entry.id] else {
                if !entry.isWaiting, entry.isPastKeeping(now: now) {
                    store.remove(entry.id)
                    entries[entry.id] = nil
                }
                continue
            }
            let workoutIsOn = row.workoutValue?.status == .active
            switch entry.status {
            case .done:
                // A run saved in Wind Run. Copied in even when the workout finished without it, since the run was
                // saved first; a step skipped before the run finished keeps its skip, as merging decided.
                if row.cardioResult == nil, row.status != .planned {
                    row.completeCardio(seconds: entry.durationSeconds ?? 0, meters: entry.distanceMeters ?? 0)
                    TraceLog.record(.workout, "PowerJack Run done in Wind Run")
                    changed = true
                }
                store.remove(entry.id)
                entries[entry.id] = nil
            case .waiting where row.isFinished || !workoutIsOn:
                // Skipped here, or the workout finished without it.
                store.save(entry.skipped(at: now))
                TraceLog.record(.workout, "PowerJack Run skipped")
            case .waiting:
                // The step's run changed in Edit Days.
                let title = row.cardioPlan?.title(unit: unit) ?? entry.title
                let plan = row.cardioPlan
                if entry.title != title || entry.minutes != plan?.minutes || entry.meters != plan?.meters || entry.windRunWorkoutID != plan?.workoutID {
                    var updated = entry
                    updated.title = title
                    updated.minutes = plan?.minutes
                    updated.meters = plan?.meters
                    updated.windRunWorkoutID = plan?.workoutID
                    updated.updatedAt = now
                    store.save(updated)
                }
            case .skipped:
                // Kept a week, so a run saved before the skip but arriving after it still lands.
                if entry.isPastKeeping(now: now) {
                    store.remove(entry.id)
                    entries[entry.id] = nil
                }
            }
        }

        // Steps in a workout under way that have no waiting run.
        for row in rows where row.workoutValue?.status == .active && row.status == .active {
            let existing = row.cardioRunIDValue.flatMap { entries[$0] }
            if existing?.isWaiting == true { continue }
            let plan = row.cardioPlan ?? CardioPlan()
            // The step keeps its run's id, so another device of the lifter's, whose App Group doesn't have it yet,
            // writes the same run rather than one that orphans it. Only a step brought back after its run was
            // skipped (Restore Exercise) needs a new one, since a skip is final.
            let id = existing?.status == .skipped ? UUID() : row.cardioRunIDValue ?? UUID()
            let entry = PowerJackRun(
                id: id,
                title: plan.title(unit: unit),
                windRunWorkoutID: plan.workoutID,
                minutes: plan.minutes,
                meters: plan.meters,
                createdAt: now
            )
            store.save(entry)
            entries[id] = entry
            if row.cardioRunIDValue != id {
                row.cardioRunIDValue = id
                changed = true
            }
            TraceLog.record(.workout, "PowerJack Run handed to Wind Run")
        }
        return changed
    }

    /// Steps taken out of a workout in Edit Days: their waiting runs leave Wind Run.
    @MainActor
    static func stepsRemoved(_ runIDs: [UUID], store: PowerJackRunStore? = .shared, now: Date = .now) {
        guard let store else { return }
        for id in runIDs {
            if let entry = store.entry(id), entry.isWaiting { store.save(entry.skipped(at: now)) }
        }
    }

    /// Every cardio step in the store: few, since only cardio steps point at the Cardio exercise.
    @MainActor
    private static func cardioRows(in context: ModelContext) -> [WorkoutExercise] {
        let id: String? = ExerciseCatalog.cardioID
        let cardio = (try? context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.catalogID == id }))) ?? []
        return cardio.flatMap { $0.workoutExercisesValue ?? [] }
    }

    /// The workout reached its cardio step: the strength session on the watch and the rest Live Activity end, as
    /// Pause Workout ends them, and Wind Run opens on the run's "When you're ready" page.
    @MainActor
    static func handOff(_ row: WorkoutExercise, in context: ModelContext, program: Program?, open: (URL) -> Void) {
        if sync(in: context) { context.saveTraced("cardio hand-off") }
        guard let id = row.cardioRunIDValue, !row.isFinished else { return }
        WorkoutMirroring.shared.endWatchWorkout()
        Task { await RestLiveActivityController.follow(program) }
        TraceLog.record(.workout, "Opened Wind Run for a cardio step")
        open(PowerJackRun.windRunURL(id: id))
    }

    /// PowerJack came back: takes in what Wind Run saved and, when a cardio step just finished with lifts still
    /// to go, starts the watch's strength session again, as Resume Workout does.
    @MainActor
    static func pickUp(in context: ModelContext, program: Program?) {
        let wasOnCardio = program?.nextWorkout?.isOnCardioStep == true
        guard sync(in: context) else { return }
        context.saveTraced("cardio pick-up")
        if let workout = program?.nextWorkout, wasOnCardio, workout.status == .active, !workout.isPaused,
           !workout.isOnCardioStep, !workout.allExercisesFinished {
            WorkoutMirroring.shared.openOnWatch()
        }
        Task { await RestLiveActivityController.follow(program) }
    }

    // MARK: iCloud

    /// With iCloud Backup on, iCloud gets the entries as they are here, so a run finished on another device,
    /// such as the watch with the iPhone left behind, comes back. With it off, nothing goes to iCloud.
    @MainActor
    static func shareWithICloud(store: PowerJackRunStore? = .shared, cloud: PowerJackRunCloud = .shared, defaults: UserDefaults = .standard) {
        let backsUp = defaults.object(forKey: AppSettings.Key.iCloudBackup) as? Bool ?? AppSettings.Default.iCloudBackup
        guard let store else { return }
        let entries = store.entries()
        // Started only once there's a cardio step to share, so lifters who don't run never touch it.
        cloud.setEnabled(backsUp && (cloud.isRunning || !entries.isEmpty))
        cloud.push(entries, deletingMissing: true)
    }

    /// Entries that came from iCloud, merged into the App Group files. `sync` then takes in any result.
    @MainActor
    static func takeFromICloud(_ entries: [PowerJackRun], deleted: [UUID], store: PowerJackRunStore? = .shared) {
        guard let store else { return }
        for entry in entries { store.save(entry) }
        for id in deleted where store.entry(id) != nil { store.remove(id) }
        TraceLog.record(.workout, "PowerJack Runs from iCloud: \(entries.count) changed, \(deleted.count) deleted")
    }

    /// Whether `url` is a `powerjack://powerjack-run` link back from Wind Run.
    static func isReturnLink(_ url: URL) -> Bool {
        url.scheme == PowerJackRun.powerJackScheme && url.host() == PowerJackRun.linkHost
    }
}
