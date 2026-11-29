//
//  PowerJackStore.swift
//  PowerJack
//
//  Owns the app's model container and turns iCloud Backup on or off.
//

import CloudKit
import CoreData
import Foundation
import Observation
import OSLog
import SwiftData
import UIKit

@MainActor
@Observable
final class PowerJackStore {
    /// Replaced when iCloud Backup is switched, so views must rebuild from it.
    /// Nil while the store won't open: see `openError`.
    private(set) var container: ModelContainer?
    /// Why the store didn't open, until `retryOpening()` opens it.
    private(set) var openError: (any Error)?
    private(set) var syncsWithICloud: Bool
    /// True between an iCloud Backup switch and `replaceContainer()`. The screens come down first,
    /// because reading a model after its container closes crashes the app.
    private(set) var isReplacingContainer = false

    let allowsExternalSync: Bool
    private let inMemory: Bool
    /// Opens the store for an in-memory flag and the iCloud Backup setting. Tests pass one that fails.
    @ObservationIgnored private let opener: (_ inMemory: Bool, _ syncsWithICloud: Bool) throws -> ModelContainer
    @ObservationIgnored private var scheduledTidyUp: Task<Void, Never>?
    /// The container `catchUpAfterLaunch()` last ran on, so it runs once per container.
    @ObservationIgnored private weak var caughtUpContainer: ModelContainer?
    /// At most this many programs, and this many history batches, are saved per launch, so a big store
    /// catches up over a few launches. Each one takes a tenth of a second or so.
    static let catchUpLimit = 25
    /// What the scheduled tidy-up follows, for the trace.
    @ObservationIgnored private var tidyUpTriggers: Set<String> = []
    /// At most one tidy-up pass this often, however many changes iCloud or the watch bring.
    static let tidyUpInterval: Duration = .seconds(1.5)

    // The zone SwiftData's CloudKit mirroring writes every record to.
    private static let cloudKitZone = CKRecordZone.ID(zoneName: "com.apple.coredata.cloudkit.zone")

    init(
        inMemory: Bool = false,
        opener: @escaping (_ inMemory: Bool, _ syncsWithICloud: Bool) throws -> ModelContainer = PowerJackStore.openContainer
    ) {
        self.inMemory = inMemory
        self.opener = opener
        allowsExternalSync = true
        let savedSetting = UserDefaults.standard.object(forKey: AppSettings.Key.iCloudBackup) as? Bool
        let syncs = !inMemory && (savedSetting ?? AppSettings.Default.iCloudBackup)
        #if DEBUG
        if !inMemory, CloudKitSchemaSetup.isRequested {
            CloudKitSchemaSetup.run()
        }
        #endif
        syncsWithICloud = syncs
        retryOpening()
        if container == nil { retryWhenPossible() }
        mergeDuplicatesAfterImports()
        PowerJackSchema.logCloudKitErrors()
    }

    #if DEBUG && targetEnvironment(simulator)
    /// A separate, local-only simulator database. Its workouts stay off iCloud and paired watches.
    init(simulatorTrainingContainer: ModelContainer) {
        self.container = simulatorTrainingContainer
        opener = { _, _ in simulatorTrainingContainer }
        inMemory = false
        syncsWithICloud = false
        allowsExternalSync = false
    }
    #endif

    /// Opens the store if it isn't open yet. A store that won't open is never deleted, moved or reset:
    /// it stays as it is until it opens, after the first unlock or once storage is freed.
    func retryOpening() {
        guard container == nil, !isReplacingContainer else { return }
        do {
            container = try opener(inMemory, syncsWithICloud)
            if openError != nil { TraceLog.record(.data, "Store opened on a retry") }
            openError = nil
        } catch {
            // `PowerJackSchema.makeModelContainer` has already traced it.
            Logger.persistence.error("Could not open PowerJack's store: \(error.localizedDescription)")
            openError = error
        }
    }

    /// The store's file stays locked until the first unlock after a restart, and a full disk can stop a
    /// migration, so a store that didn't open is tried again when the phone unlocks or PowerJack returns.
    private func retryWhenPossible() {
        for name in [UIApplication.protectedDataDidBecomeAvailableNotification, UIApplication.willEnterForegroundNotification] {
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: name) {
                    self?.retryOpening()
                }
            }
        }
    }

    /// What went wrong, for Share Diagnostics when tracing is off: kind and codes only, never names.
    var openFailureSummary: String? {
        openError.map { "PowerJack \(TraceLog.appVersion) couldn't open its store: \(TraceLog.describe($0))" }
    }

    func turnOnICloudBackup() {
        guard allowsExternalSync else { return }
        TraceLog.record(.iCloud, "iCloud Backup: turning on")
        saveBeforeSwitching()
        switchContainer(syncsWithICloud: true)
        Logger.sync.info("iCloud Backup turned on")
    }

    /// Deletes the copy in iCloud, then stops syncing. Data on this iPhone is kept.
    /// If iCloud can't be reached, nothing changes and the error is thrown.
    func turnOffICloudBackup() async throws {
        guard allowsExternalSync else { return }
        // Saved before the iCloud copy goes, so the save can't upload into it again.
        TraceLog.record(.iCloud, "iCloud Backup: turning off, deleting the iCloud copy")
        saveBeforeSwitching()
        do {
            try await CKContainer(identifier: PowerJackSchema.cloudKitContainerID)
                .privateCloudDatabase
                .deleteRecordZone(withID: Self.cloudKitZone)
        } catch let error as CKError where Self.hasNoCopyToDelete(error) {
            Logger.sync.info("No iCloud copy to delete: \(error.localizedDescription)")
            TraceLog.record(.iCloud, "iCloud Backup: no iCloud copy to delete (\(TraceLog.describe(error)))")
        } catch {
            Logger.sync.error("Could not delete the iCloud copy: \(error.localizedDescription)")
            TraceLog.record(.iCloud, "iCloud Backup: could not delete the iCloud copy, staying on (\(TraceLog.describe(error)))")
            throw error
        }
        switchContainer(syncsWithICloud: false)
        Logger.sync.info("iCloud Backup turned off and the iCloud copy deleted")
    }

    /// Nothing was uploaded yet, or this iPhone isn't signed in to iCloud, so it backed nothing up
    /// and backup can be turned off without deleting anything.
    static func hasNoCopyToDelete(_ error: CKError) -> Bool {
        error.code == .zoneNotFound || error.code == .notAuthenticated
    }

    /// Whether this iPhone is signed in to iCloud, so backup can actually run.
    func iCloudAccountAvailable() async -> Bool {
        guard allowsExternalSync else { return false }
        let status = try? await CKContainer(identifier: PowerJackSchema.cloudKitContainerID).accountStatus()
        return status == .available
    }

    /// Only asks for the switch. The root view calls `replaceContainer()` once no screen holds
    /// a model from the current container.
    private func switchContainer(syncsWithICloud: Bool) {
        self.syncsWithICloud = syncsWithICloud
        UserDefaults.standard.set(syncsWithICloud, forKey: AppSettings.Key.iCloudBackup)
        isReplacingContainer = true
        TraceLog.record(.iCloud, "iCloud Backup: screens closing to switch stores, iCloud \(syncsWithICloud ? "on" : "off")")
    }

    /// Opens the container for the current iCloud Backup setting, after a switch. If it won't open,
    /// the current container stays and the setting goes back to match it.
    func replaceContainer() {
        guard isReplacingContainer else { return }
        defer { isReplacingContainer = false }
        do {
            let replacement = try opener(inMemory, syncsWithICloud)
            // A save still scheduled on the old container would run after it closes.
            container?.mainContext.autosaveEnabled = false
            container = replacement
            TraceLog.record(.iCloud, "iCloud Backup: store opened after the switch (iCloud \(syncsWithICloud ? "on" : "off"))")
        } catch {
            Logger.sync.error("Could not open the store after switching iCloud Backup: \(error.localizedDescription)")
            TraceLog.record(.iCloud, "iCloud Backup: store didn't open after the switch, so the setting goes back (\(TraceLog.describe(error)))")
            syncsWithICloud.toggle()
            UserDefaults.standard.set(syncsWithICloud, forKey: AppSettings.Key.iCloudBackup)
        }
    }

    /// The new container reads the same data, so anything not yet saved would be lost.
    private func saveBeforeSwitching() {
        do {
            try container?.mainContext.save()
        } catch {
            Logger.sync.error("Could not save before switching iCloud Backup: \(error.localizedDescription)")
            TraceLog.record(.iCloud, "iCloud Backup: save before the switch failed (\(TraceLog.describe(error)))")
        }
    }

    /// A new iPhone seeds the built-in catalog before its synced data arrives, and the watch can
    /// sync the same workout through iCloud and straight from the watch, so tidy up each time
    /// iCloud changes the store.
    private func mergeDuplicatesAfterImports() {
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSPersistentStoreRemoteChange) {
                self?.scheduleTidyUp(after: "iCloud import")
            }
        }
    }

    /// Tidies up once the changes coming in settle, at most once per `tidyUpInterval`: an iCloud import
    /// or a workout's worth of watch messages can bring many changes a second.
    func scheduleTidyUp(after trigger: String) {
        tidyUpTriggers.insert(trigger)
        guard scheduledTidyUp == nil else { return }
        scheduledTidyUp = Task { [weak self] in
            try? await Task.sleep(for: Self.tidyUpInterval)
            guard let self else { return }
            scheduledTidyUp = nil
            let triggers = tidyUpTriggers.sorted().joined(separator: ", ")
            tidyUpTriggers = []
            // The store being replaced can't be read; the new one tidies up after its next import.
            guard !isReplacingContainer else { return }
            mergeCatalogDuplicates()
            tidyUpAfterSync(trigger: triggers)
        }
    }

    /// See `SyncTidyUp`.
    func tidyUpAfterSync(trigger: String) {
        guard let container else { return }
        do {
            try SyncTidyUp.run(in: container.mainContext, trigger: trigger, scope: .recent)
        } catch {
            Logger.sync.error("Could not tidy up after syncing: \(error.localizedDescription)")
        }
    }

    private func mergeCatalogDuplicates() {
        guard let context = container?.mainContext else { return }
        do {
            let mergedExercises = try ExerciseCatalog.removeDuplicates(in: context)
            let mergedTemplates = try TemplateCatalog.removeDuplicates(in: context)
            BandList.removeDuplicates(in: context)
            guard mergedExercises || mergedTemplates || context.hasChanges else { return }
            try context.save()
            Logger.sync.info("Merged duplicate catalog rows after an iCloud import")
        } catch {
            Logger.sync.error("Could not merge duplicate catalog rows: \(error.localizedDescription)")
        }
    }

    /// Housekeeping that can wait until the first screen is up: it used to run while the store opened,
    /// before the first frame, and takes seconds on a big store. The root view starts it once the screens
    /// appear, and again after an iCloud Backup switch opens a new container.
    func catchUpAfterLaunch() async {
        guard let container, caughtUpContainer !== container, !isReplacingContainer else { return }
        caughtUpContainer = container
        let context = container.mainContext

        guard await inTurns("Save an ended program", on: container, { Self.saveEndedPrograms(in: context) }),
              await isStillCurrent(container) else { return }
        Self.timed("Prune old receipts") { Self.pruneOldReceipts(in: context) }
        guard await inTurns("Backfill a lean history batch", on: container, { Self.backfillLeanHistory(in: context) }),
              !inMemory, await isStillCurrent(container) else { return }
        Self.timed("Schema mark") { DeviceSchemaMark.updateAtLaunch(in: context) }
    }

    /// Runs `step`, which saves one program or batch, up to `catchUpLimit` times or until nothing is left,
    /// giving the screens a turn before each. False when the store was switched and the rest should wait.
    private func inTurns(_ name: StaticString, on container: ModelContainer, _ step: () -> Int) async -> Bool {
        for _ in 0..<Self.catchUpLimit {
            guard await isStillCurrent(container) else { return false }
            if Self.timed(name, step) == 0 { break }
        }
        return true
    }

    /// Pauses for a moment, so the screens can draw and take touches, then checks the store is still `container`.
    /// A switch of stores stops the catch-up: the new store catches up once it opens.
    private func isStillCurrent(_ container: ModelContainer) async -> Bool {
        try? await Task.sleep(for: .milliseconds(1))
        return container === self.container && !isReplacingContainer
    }

    /// Fills the long history with any program that ended before it existed, or while this
    /// iPhone wasn't the one running it. A failure never stops the app opening: the export tries again.
    /// - Returns: How many were saved: one, or none when none are left or it failed.
    private static func saveEndedPrograms(in context: ModelContext) -> Int {
        do {
            return try HistoryArchive.saveEndedPrograms(in: context, limit: 1)
        } catch {
            Logger.persistence.error("Could not save ended programs' history: \(error.localizedDescription)")
            return 0
        }
    }

    /// Receipts only matter for a while after their set was logged. Only the iPhone prunes, and the
    /// watch gets the deletions through iCloud. A failure only logs: the next launch tries again.
    private static func pruneOldReceipts(in context: ModelContext) {
        guard SyncDevice.current == SyncDevice.iPhone else { return }
        do {
            try SyncTidyUp.pruneOldReceipts(in: context)
        } catch {
            context.rollback()
            Logger.sync.error("Could not delete old set receipts: \(error.localizedDescription)")
        }
    }

    /// Gives history saved before the lean shape its lean rows. Only the iPhone writes history.
    /// A failure never stops the app opening: reads fall back to the old rows, and the next launch tries again.
    /// - Returns: How many batches were written: one, or none when none are left or it failed.
    private static func backfillLeanHistory(in context: ModelContext) -> Int {
        guard SyncDevice.current == SyncDevice.iPhone else { return 0 }
        do {
            return try HistoryArchive.backfillLeanHistory(in: context, limit: 1)
        } catch {
            context.rollback()
            Logger.persistence.error("Could not write the lean history: \(error.localizedDescription)")
            return 0
        }
    }

    static func openContainer(inMemory: Bool, syncsWithICloud: Bool) throws -> ModelContainer {
        let container = try timed("Open store") {
            try PowerJackSchema.makeModelContainer(inMemory: inMemory, syncsWithICloud: syncsWithICloud)
        }
        let context = container.mainContext
        timed("Seed catalogs") {
            seedCatalogs(in: context)
            BandList.seed(in: context, oncePerDevice: inMemory ? nil : .standard)
            try? context.save()
        }
        if !inMemory { timed("Fill own exercise movements") { fillOwnExerciseMovements(in: context) } }
        // The rest waits for the first screen: see `catchUpAfterLaunch()`.
        return container
    }

    private static let signposter = OSSignposter(logger: .persistence)

    /// Times one step of opening the store or catching up, as an interval in Instruments and a line in the log.
    private static func timed<Result>(_ name: StaticString, _ step: () throws -> Result) rethrows -> Result {
        let interval = signposter.beginInterval(name)
        let start = ContinuousClock.now
        defer {
            signposter.endInterval(name, interval)
            let milliseconds = (ContinuousClock.now - start) / .milliseconds(1)
            Logger.persistence.info("\(String(describing: name), privacy: .public) took \(milliseconds, format: .fixed(precision: 1)) ms")
        }
        return try step()
    }

    /// A seed that fails is undone and tried again next launch, so it never keeps the app from opening.
    private static func seedCatalogs(in context: ModelContext) {
        do {
            try ExerciseCatalog.adoptSameNameCopies(in: context)
            try ExerciseCatalog.seed(in: context)
            try TemplateCatalog.seed(in: context)
        } catch {
            context.rollback()
            Logger.persistence.error("Could not seed the built-in catalog, trying again next launch: \(error.localizedDescription)")
        }
    }

    /// Once per device. Silent for now: `fillExisting` returns the names it filled, should a note list them.
    /// An in-memory store skips it, so a preview never marks the device's real store as done.
    private static func fillOwnExerciseMovements(in context: ModelContext) {
        do {
            try MovesLike.fillExisting(in: context)
        } catch {
            context.rollback()
            Logger.persistence.error("Could not fill in own exercises' movements, trying again next launch: \(error.localizedDescription)")
        }
    }
}
