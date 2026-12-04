//
//  WatchSync.swift
//  PowerJackWatch
//
//  The watch's side of the direct link with the iPhone. Every change a screen makes is sent
//  straight away, over the workout session while one runs and over `DeviceLink` otherwise, and
//  waits in `WatchReplica` until the iPhone has it. Works with iCloud Backup off.
//

import CoreData
import Foundation
import Observation
import OSLog
import SwiftData

@MainActor
@Observable
final class WatchSync {
    @ObservationIgnored private let replica = WatchReplica()
    @ObservationIgnored private let store: WatchStore

    /// Whether the iPhone has sent its program yet. Until then an empty watch is waiting for it,
    /// not showing that nothing runs.
    private(set) var heardFromIPhone: Bool

    init(store: WatchStore) {
        self.store = store
        heardFromIPhone = replica.heardFromIPhone
        DeviceLink.shared.onSnapshot = { [weak self] in self?.receive(snapshot: $0) }
        // Opening the app asks before the link is up, so ask again once it is, and whenever the iPhone comes back.
        DeviceLink.shared.onConnected = { [weak self] in self?.push() }
        WorkoutMirroring.shared.onData = { [weak self] in self?.receive(snapshot: $0) }
        WorkoutMirroring.shared.workoutIsPaused = { [weak self] in self?.workoutOnScreen?.isPaused == true }
        // Changes made before the session came up, such as the set that resumed the workout, go over it at once.
        WorkoutMirroring.shared.onMirroring = { [weak self] in self?.push() }
        DeviceLink.shared.start()
        forgetAppliedAfterImports()
    }

    /// iCloud bringing rows changes the watch's copy, so the iPhone's next program is applied even if it's the same.
    private func forgetAppliedAfterImports() {
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSPersistentStoreRemoteChange) {
                self?.replica.forgetApplied()
            }
        }
    }

    /// Does what a screen did to the workout, saves it and sends it to the iPhone.
    func perform(_ change: (WatchActions) -> Void) {
        scheduledSend?.cancel()
        let wasPaused = workoutOnScreen?.isPaused == true
        change(WatchActions(replica: replica, together: isTogether))
        saveAndPush()
        // A set logged on a paused workout resumes it, so the session that measures heart rate starts.
        if WorkoutMirroring.resumes(wasPaused: wasPaused, workout: workoutOnScreen) {
            Task { await WorkoutMirroring.shared.begin() }
        }
    }

    /// Sends everything pending. With nothing pending it just asks the iPhone for its program.
    /// It goes both ways at once: the workout session is fastest while PowerJack runs on the iPhone,
    /// but iOS holds what it carries while PowerJack is asleep on a locked iPhone, often until the
    /// rest it started is over. A message over `DeviceLink` wakes PowerJack there, so the rest voice
    /// and the Live Activity follow the set on time. The iPhone applies each change only once.
    func push() {
        guard let changes = try? SyncPayload.encode(replica.pending) else { return }
        DeviceLink.shared.send(changes: changes)
        Task { _ = await WorkoutMirroring.shared.send(changes) }
    }

    private func currentWorkout(in context: ModelContext) throws -> Workout? {
        try context.fetch(FetchDescriptor<Program>()).training?.nextWorkout
    }

    /// The current workout, or nil while iCloud Backup switches stores and no model may be read.
    private var workoutOnScreen: Workout? {
        guard !store.isReplacingContainer, let context = store.container?.mainContext else { return nil }
        return try? currentWorkout(in: context)
    }

    private func receive(snapshot data: Data) {
        // No model may be read while iCloud Backup switches stores. The iPhone sends it again.
        guard !store.isReplacingContainer, let container = store.container else { return }
        let context = container.mainContext
        // A new container may hold other rows than the one the last program went to.
        if appliedContainer != ObjectIdentifier(container) {
            replica.forgetApplied()
            appliedContainer = ObjectIdentifier(container)
        }
        do {
            let snapshot = try SyncPayload.decode(ProgramSnapshot.self, from: data)
            defer { heardFromIPhone = replica.heardFromIPhone }
            let previous = try currentWorkout(in: context)
            let wasTraining = previous?.status == .active
            let wasPaused = previous?.isPaused == true
            guard try replica.receive(snapshot, in: context) else {
                // The iPhone doesn't have every change yet: send them before taking its program.
                push()
                return
            }
            let current = try currentWorkout(in: context)
            if current?.isPaused == true || (wasTraining && current?.status != .active) {
                // Finished on the iPhone: the watch measured it, so the watch saves it to Health.
                let finished = previous.map { !$0.isDeleted && $0.status == .complete } ?? false
                WorkoutMirroring.shared.end(finished: finished)
            } else if WorkoutMirroring.resumes(wasPaused: wasPaused, workout: current) {
                Task { await WorkoutMirroring.shared.begin() }
            }
        } catch {
            Logger.sync.error("Could not apply the iPhone's program: \(error.localizedDescription)")
        }
    }

    @ObservationIgnored private var scheduledSend: Task<Void, Never>?
    @ObservationIgnored private var appliedContainer: ObjectIdentifier?

    private var isTogether: Bool {
        DeviceLink.shared.isReachable || WorkoutMirroring.shared.isMirroring
    }

    /// Like `perform`, for a change made many times a second, such as turning the Digital Crown:
    /// the screen shows it at once, and it's saved and sent once the crown rests for a moment.
    func performSoon(_ change: (WatchActions) -> Void) {
        change(WatchActions(replica: replica, together: isTogether))
        scheduledSend?.cancel()
        scheduledSend = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.saveAndPush()
        }
    }

    private func saveAndPush() {
        guard !store.isReplacingContainer else { return }
        do {
            try store.container?.mainContext.save()
        } catch {
            Logger.sync.error("Could not save the watch's change: \(error.localizedDescription)")
        }
        push()
    }
}
