//
//  WatchStore.swift
//  PowerJackWatch
//
//  The watch's copy of the user's data. `WatchSync` keeps it in step with the iPhone directly,
//  and when iCloud Backup is on it also syncs through iCloud. Follows the iPhone's iCloud Backup
//  setting, which `DeviceLink` brings over; with it off the store stays on the watch.
//

import CoreData
import Foundation
import Observation
import OSLog
import SwiftData

@MainActor
@Observable
final class WatchStore {
    /// Replaced when iCloud Backup is switched on the iPhone, so views must rebuild from it.
    /// Nil while the store won't open, until `retryOpening()` opens it.
    private(set) var container: ModelContainer?
    private(set) var syncsWithICloud: Bool
    /// True between an iCloud Backup switch and `replaceContainer()`. The screens come down first,
    /// because reading a model after its container closes crashes the app.
    private(set) var isReplacingContainer = false
    @ObservationIgnored private var scheduledTidyUp: Task<Void, Never>?

    private static var runsInPreviews: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }

    private static var iCloudBackupSetting: Bool {
        SettingsSync.watchSyncsWithICloud()
    }

    init() {
        #if DEBUG
        if let demoType = WatchDemo.requestedType {
            syncsWithICloud = true
            container = WatchDemo.makeContainer(type: demoType)
            return
        }
        #endif
        let syncs = !Self.runsInPreviews && Self.iCloudBackupSetting
        syncsWithICloud = syncs
        container = Self.openContainer(syncsWithICloud: syncs)
        followICloudBackupSetting()
        tidyUpAfterImports()
        PowerJackSchema.logCloudKitErrors()
    }

    private func followICloudBackupSetting() {
        guard !Self.runsInPreviews else { return }
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UserDefaults.didChangeNotification) {
                guard let self, !isReplacingContainer, Self.iCloudBackupSetting != syncsWithICloud else { continue }
                switchContainer()
            }
        }
    }

    /// Only asks for the switch. The app calls `replaceContainer()` once no screen holds a model
    /// from the current container. The new container reads the same data, so it's saved first.
    private func switchContainer() {
        do {
            try container?.mainContext.save()
        } catch {
            Logger.sync.error("Could not save before switching iCloud Backup: \(error.localizedDescription)")
        }
        // A save still scheduled on the old container would run after it closes.
        container?.mainContext.autosaveEnabled = false
        syncsWithICloud = Self.iCloudBackupSetting
        isReplacingContainer = true
    }

    /// Opens the container for the current iCloud Backup setting, after a switch.
    /// If it won't open, the current container stays, and the next settings change tries again.
    func replaceContainer() {
        guard isReplacingContainer else { return }
        defer { isReplacingContainer = false }
        guard let replacement = Self.openContainer(syncsWithICloud: syncsWithICloud) else {
            syncsWithICloud.toggle()
            container?.mainContext.autosaveEnabled = true
            return
        }
        container = replacement
        Logger.sync.info("iCloud Backup turned \(self.syncsWithICloud ? "on" : "off") from iPhone")
    }

    /// Opens the store if it didn't open at launch. Its file is never deleted, moved or reset.
    func retryOpening() {
        guard container == nil, !isReplacingContainer else { return }
        container = Self.openContainer(syncsWithICloud: syncsWithICloud)
    }

    /// iCloud can bring the iPhone's own copy of rows the watch already copied from it directly,
    /// so tidy up after iCloud changes the store (see `SyncTidyUp`).
    private func tidyUpAfterImports() {
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSPersistentStoreRemoteChange) {
                self?.scheduleTidyUp()
            }
        }
    }

    /// At most one tidy-up this often: an iCloud import can bring many changes a second.
    private func scheduleTidyUp() {
        guard scheduledTidyUp == nil else { return }
        scheduledTidyUp = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self else { return }
            scheduledTidyUp = nil
            // The store being replaced can't be read; the new one tidies up after its next import.
            guard !isReplacingContainer, let context = container?.mainContext else { return }
            do {
                if try ExerciseCatalog.removeDuplicates(in: context) { try context.save() }
                BandList.removeDuplicates(in: context)
                if context.hasChanges { try context.save() }
                try SyncTidyUp.run(in: context, running: WatchReplica().runningOnIPhone, trigger: "iCloud import", scope: .recent)
            } catch {
                Logger.sync.error("Could not tidy up after an iCloud import: \(error.localizedDescription)")
            }
        }
    }

    /// The catalog isn't seeded here: everything the watch shows comes from the iPhone.
    /// Nil when the store won't open, which `PowerJackSchema.makeModelContainer` traces.
    private static func openContainer(syncsWithICloud: Bool) -> ModelContainer? {
        let container: ModelContainer
        do {
            container = try PowerJackSchema.makeModelContainer(inMemory: runsInPreviews, syncsWithICloud: syncsWithICloud)
        } catch {
            Logger.sync.error("Could not open the watch's store: \(error.localizedDescription)")
            return nil
        }
        let context = container.mainContext
        do {
            if try ExerciseCatalog.removeDuplicates(in: context) { try context.save() }
        } catch {
            context.rollback()
            Logger.sync.error("Could not upgrade exercise metadata: \(error.localizedDescription)")
        }
        if !runsInPreviews { DeviceSchemaMark.updateAtLaunch(in: context) }
        return container
    }
}
