//
//  WatchReplica.swift
//  PowerJack
//
//  The watch's side of the direct link with the iPhone. Every change the watch makes waits here
//  until the iPhone says it has it, and the watch only takes the iPhone's program once it does,
//  so nothing logged on the watch is ever overwritten before the iPhone has seen it.
//

import Foundation
import OSLog
import SwiftData

@MainActor
final class WatchReplica {
    private enum Key {
        static let install = "sync.install"
        static let lastChangeID = "sync.lastChangeID"
        static let pending = "sync.pendingChanges"
        static let running = "sync.runningOnIPhone"
        static let heard = "sync.heardFromIPhone"
        static let appliedMadeAt = "sync.appliedProgramMadeAt"
    }

    let defaults: UserDefaults

    /// The iPhone's program as last applied. The iPhone sends the same one several times for each
    /// change (as its answer, as a message, in the watch's context and over the workout session),
    /// so a copy already applied isn't applied again. Anything that changes the watch's rows another
    /// way forgets it: a change made here, or iCloud bringing rows (see `forgetApplied()`).
    private var lastApplied: ProgramSnapshot?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The watch's rows changed other than by the iPhone's program, so the next one is applied even if it's the same.
    func forgetApplied() {
        lastApplied = nil
    }

    /// Names this install of the watch app, so the iPhone counts its changes apart from another's.
    var install: UUID {
        if let saved = defaults.string(forKey: Key.install).flatMap(UUID.init(uuidString:)) { return saved }
        let install = UUID()
        defaults.set(install.uuidString, forKey: Key.install)
        return install
    }

    /// Changes the iPhone doesn't have yet, oldest first. Kept in memory once read: apart from the
    /// iPhone they pile up into the hundreds, and decoding them all again for each turn of the
    /// Digital Crown made the dial and Log Set slower as the workout went on.
    private(set) var pending: [WatchChange] {
        get {
            if let cachedPending { return cachedPending }
            let saved = defaults.data(forKey: Key.pending).flatMap { try? JSONDecoder().decode([WatchChange].self, from: $0) } ?? []
            cachedPending = saved
            return saved
        }
        set {
            cachedPending = newValue
            defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.pending)
        }
    }
    private var cachedPending: [WatchChange]?

    /// The program the iPhone last said is running.
    private(set) var runningOnIPhone: UUID? {
        get { defaults.string(forKey: Key.running).flatMap(UUID.init(uuidString:)) }
        set { defaults.set(newValue?.uuidString, forKey: Key.running) }
    }

    /// Whether the iPhone has ever sent its program, so the watch can tell "waiting for the iPhone"
    /// apart from "nothing running on it".
    private(set) var heardFromIPhone: Bool {
        get { defaults.bool(forKey: Key.heard) }
        set { defaults.set(newValue, forKey: Key.heard) }
    }

    /// Keeps a change made on the watch until the iPhone has it.
    @discardableResult
    func record(_ action: WatchChange.Action, at row: RowPath?, together: Bool, date: Date = .now, exerciseEdit: WatchChange.ExerciseEdit? = nil, skippedWorkout: Bool? = nil, enteredBand: UUID? = nil, hold: WatchChange.HoldChange? = nil, liftingSince: Date? = nil, confirmedMax: WatchChange.ConfirmedMax? = nil, adjustForBreak: Bool? = nil, replacingLast: Bool = false) -> WatchChange? {
        guard let row else {
            Logger.sync.warning("A watch change has no row to name")
            return nil
        }
        lastApplied = nil
        let id = defaults.integer(forKey: Key.lastChangeID) + 1
        defaults.set(id, forKey: Key.lastChangeID)
        let change = WatchChange(skippedWorkout: skippedWorkout, adjustForBreak: adjustForBreak, enteredBand: enteredBand, exerciseEdit: exerciseEdit, hold: hold, liftingSince: liftingSince, confirmedMax: confirmedMax, id: id, install: install, date: date, together: together, row: row, action: action)
        // One write, even when the change takes the place of the last one.
        var pending = pending
        if replacingLast { pending.removeLast() }
        pending.append(change)
        self.pending = pending
        return change
    }

    /// Takes the iPhone's program once it holds every change the watch made. Until then the watch keeps
    /// its own and sends what's pending again.
    /// - Returns: Whether the program was applied.
    @discardableResult
    func receive(_ snapshot: ProgramSnapshot, in context: ModelContext) throws -> Bool {
        // Each write here would rewrite the watch's settings, so only what changed is written.
        if !heardFromIPhone { heardFromIPhone = true }
        if let firstLifted = snapshot.firstLifted?.timeIntervalSince1970,
           defaults.object(forKey: LiftingLevel.iPhoneFirstLiftedKey) as? Double != firstLifted {
            defaults.set(firstLifted, forKey: LiftingLevel.iPhoneFirstLiftedKey)
        }
        let applied = snapshot.applied[install.uuidString] ?? 0
        var pending = pending
        if pending.contains(where: { $0.id <= applied }) {
            pending.removeAll { $0.id <= applied }
            self.pending = pending
        }
        guard pending.isEmpty else { return false }
        // The same program made again, say as the answer and then after the iPhone saved, is the same.
        guard !snapshot.matches(lastApplied) else { return true }
        guard !isOlderThanApplied(snapshot) else {
            Logger.sync.debug("Skipped a program older than the one applied")
            return false
        }
        lastApplied = nil
        try snapshot.apply(to: context)
        if let history = snapshot.adaptiveHistory, let programID = snapshot.travel?.syncID ?? snapshot.program?.syncID {
            history.saveForOfflineStart(programID: programID, defaults: defaults)
        } else if snapshot.program == nil {
            defaults.removeObject(forKey: AdaptiveHistory.cacheKey)
        }
        if let running = snapshot.program?.syncID, runningOnIPhone != running {
            runningOnIPhone = running
        }
        try SyncTidyUp.run(in: context, running: runningOnIPhone, trigger: "iPhone program", scope: .recent)
        lastApplied = snapshot
        if let madeAt = snapshot.madeAt { defaults.set(madeAt.timeIntervalSinceReferenceDate, forKey: Key.appliedMadeAt) }
        return true
    }

    /// Made before the program last applied, so it would undo what came since. A gap of more than a day
    /// means the iPhone's clock was set back, not a late copy, so that program is taken.
    private func isOlderThanApplied(_ snapshot: ProgramSnapshot) -> Bool {
        guard let madeAt = snapshot.madeAt, defaults.object(forKey: Key.appliedMadeAt) != nil else { return false }
        let applied = Date(timeIntervalSinceReferenceDate: defaults.double(forKey: Key.appliedMadeAt))
        return madeAt < applied && applied.timeIntervalSince(madeAt) < 24 * 3600
    }

    /// Keeps weight and reps dialed in on a set until the iPhone has them. Turning the Digital Crown
    /// makes many a second, so a newer one for the same set takes the place of the one still waiting.
    @discardableResult
    func recordEntry(weightTenthsPounds: Int?, reps: Int?, band: UUID? = nil, at row: RowPath?, together: Bool, date: Date = .now) -> WatchChange? {
        var weightTenthsPounds = weightTenthsPounds
        var reps = reps
        var band = band
        var replacingLast = false
        if let last = pending.last, last.exerciseEdit == nil, last.hold == nil, last.liftingSince == nil, last.confirmedMax == nil, last.row == row, case .enterSet(let lastWeight, let lastReps) = last.action {
            weightTenthsPounds = weightTenthsPounds ?? lastWeight
            reps = reps ?? lastReps
            band = band ?? last.enteredBand
            replacingLast = true
        }
        return record(.enterSet(weightTenthsPounds: weightTenthsPounds, reps: reps), at: row, together: together, date: date, enteredBand: band, replacingLast: replacingLast)
    }
}
