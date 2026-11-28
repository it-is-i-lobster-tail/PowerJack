//
//  PowerJackRunCloudTests.swift
//  PowerJackTests
//

import CloudKit
import Foundation
import Testing
@testable import PowerJack

/// The optional iCloud copy of PowerJack Runs. Nothing here reaches iCloud.
@MainActor
struct PowerJackRunCloudTests {
    private let day = Date(timeIntervalSince1970: 1_800_000_000)

    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("PowerJackRunCloudTests-\(UUID().uuidString)")
    }

    private func defaults(backsUp: Bool) throws -> UserDefaults {
        let defaults = try #require(UserDefaults(suiteName: "PowerJackRunCloudTests-\(UUID().uuidString)"))
        defaults.set(backsUp, forKey: AppSettings.Key.iCloudBackup)
        return defaults
    }

    @Test func aRecordHoldsEveryFieldOfItsEntry() {
        let entry = PowerJackRun(title: "5 km run", meters: 5_000, createdAt: day)
            .finished(seconds: 1_500, meters: 5_010, at: day.addingTimeInterval(1_600))
        let record = CKRecord(recordType: PowerJackRunCloud.recordType, recordID: PowerJackRunCloud.recordID(entry.id))
        PowerJackRunCloud.fill(record, with: entry)
        #expect(PowerJackRunCloud.entry(from: record) == entry)
    }

    @Test func aDeviceOnlyDeletesRunsItRemovedItself() {
        let mine = UUID(), anotherDevices = UUID()
        #expect(PowerJackRunCloud.removedHere(heldBefore: [mine], heldNow: [], inICloud: [mine, anotherDevices]) == [mine])
        // A second iPhone whose App Group hasn't got the run never deletes it.
        #expect(PowerJackRunCloud.removedHere(heldBefore: [], heldNow: [], inICloud: [anotherDevices]).isEmpty)
    }

    @Test func iCloudBackupOffSendsNothing() throws {
        let store = PowerJackRunStore(folder: folder())
        store.save(PowerJackRun(title: "Run", minutes: 20, createdAt: day))
        let cloud = PowerJackRunCloud(stateURL: folder().appendingPathComponent("state.json"))
        PowerJackRunBridge.shareWithICloud(store: store, cloud: cloud, defaults: try defaults(backsUp: false))
        #expect(!cloud.isRunning)
        #expect(cloud.entries.isEmpty)
    }

    @Test func nothingStartsBeforeThereIsACardioStep() throws {
        let cloud = PowerJackRunCloud(stateURL: folder().appendingPathComponent("state.json"))
        PowerJackRunBridge.shareWithICloud(store: PowerJackRunStore(folder: folder()), cloud: cloud, defaults: try defaults(backsUp: true))
        #expect(!cloud.isRunning)
    }

    @Test func aRunFinishedElsewhereComesInThroughICloud() {
        let store = PowerJackRunStore(folder: folder())
        let waiting = PowerJackRun(title: "Run", minutes: 20, createdAt: day)
        let removed = PowerJackRun(title: "Old", minutes: 10, createdAt: day)
        store.save(waiting)
        store.save(removed)
        let done = waiting.finished(seconds: 1_200, meters: 4_000, at: day.addingTimeInterval(1_300))
        PowerJackRunBridge.takeFromICloud([done], deleted: [removed.id], store: store)
        #expect(store.entry(waiting.id) == done)
        #expect(store.entry(removed.id) == nil)
        // A late waiting copy never undoes done.
        PowerJackRunBridge.takeFromICloud([waiting], deleted: [], store: store)
        #expect(store.entry(waiting.id) == done)
    }
}
