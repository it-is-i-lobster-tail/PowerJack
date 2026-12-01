//
//  PhoneSync.swift
//  PowerJack
//
//  Keeps the watch in step with the iPhone, straight over `DeviceLink` and `WorkoutMirroring`:
//  it answers the watch's changes with the program, and sends the program again whenever it's saved.
//

import Foundation
import OSLog
import SwiftData

@MainActor
final class PhoneSync {
    static let shared = PhoneSync()

    private let referee = PhoneReferee()
    private weak var store: PowerJackStore?
    private var scheduledSend: Task<Void, Never>?

    func start(store: PowerJackStore) {
        self.store = store
        DeviceLink.shared.onChanges = { [weak self] in self?.receive(changes: $0) }
        // A watch app that turns up later, or a link that comes up after launch, gets the program then.
        DeviceLink.shared.onWatchAppAvailable = { [weak self] in self?.scheduleSend() }
        WorkoutMirroring.shared.onData = { [weak self] in self?.receive(changes: $0) }
        WorkoutMirroring.shared.workoutIsPaused = { [weak self] in
            self?.activeWorkout?.isPaused == true
        }
        WorkoutMirroring.shared.start()
        DeviceLink.shared.start()
        Task { [weak self] in
            for await notification in NotificationCenter.default.notifications(named: ModelContext.didSave) {
                // Only saves of the training data, not of other stores such as the gallery search journal.
                // Read from the notification, never its context: its container may be gone by now.
                guard let self, HistoryChanges.counts(HistoryChanges.changed(in: notification)) else { continue }
                scheduleSend()
                // A workout started, paused, resumed or finished, here or on the watch.
                if context != nil { PhoneHeartRate.shared.follow(activeWorkout) }
            }
        }
        scheduleSend()
    }

    /// Nil while iCloud Backup switches stores, when no model may be read, or while the store won't open.
    private var context: ModelContext? {
        guard let store, !store.isReplacingContainer else { return nil }
        return store.container?.mainContext
    }

    /// The active program's current workout.
    private var activeWorkout: Workout? {
        guard let context else { return nil }
        return (try? context.fetch(FetchDescriptor<Program>()))?.active?.nextWorkout
    }

    private func receive(changes data: Data) -> Data? {
        guard let context else {
            TraceLog.record(.watch, "Dropped the watch's changes while the store is switching or not open")
            return nil
        }
        do {
            let changes = try SyncPayload.decode([WatchChange].self, from: data)
            TraceLog.record(.watch, "Received \(changes.count) changes from the watch")
            // What the watch did is applied straight away. The tidy-up, which only cleans up after
            // iCloud, waits to run once for a burst of messages.
            let snapshot = try referee.receive(changes, in: context, tidiesUp: false)
            store?.scheduleTidyUp(after: "watch changes")
            // A set logged on the watch starts a rest, often with the iPhone locked and PowerJack's
            // screens not running to notice, so the voice and the Live Activity follow it here.
            let program = (try? context.fetch(FetchDescriptor<Program>()))?.active
            RestVoice.shared.follow(program?.nextWorkout)
            Task { await RestLiveActivityController.follow(program) }
            return try SyncPayload.encode(snapshot)
        } catch {
            Logger.sync.error("Could not apply the watch's changes: \(error.localizedDescription)")
            TraceLog.record(.watch, "Could not apply the watch's changes: \(TraceLog.describe(error))")
            return nil
        }
    }

    /// Waits for saves to settle, so a burst of edits sends the program once.
    private func scheduleSend() {
        scheduledSend?.cancel()
        scheduledSend = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await self?.send()
        }
    }

    private func send() async {
        // Building the program is a fetch, an encode and a compress on the main thread, so it's
        // only done when a watch app can get it. `onWatchAppAvailable` sends once one can.
        guard let context, DeviceLink.shared.hasWatchApp else { return }
        do {
            let snapshot = try SyncPayload.encode(try referee.snapshot(in: context))
            let delivery = DeviceLink.shared.send(snapshot: snapshot)
            let mirrored = await WorkoutMirroring.shared.send(snapshot)
            TraceLog.record(.watch, "Program for the watch (\(snapshot.count) bytes): \(delivery.rawValue)\(mirrored ? ", mirrored" : "")")
        } catch {
            Logger.sync.error("Could not send the program to the watch: \(error.localizedDescription)")
            TraceLog.record(.watch, "Could not send the program to the watch: \(TraceLog.describe(error))")
        }
    }
}
