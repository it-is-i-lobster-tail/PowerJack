//
//  Program+Resume.swift
//  PowerJack
//
//  Resume Program (Developer Tools): runs a stopped program again from where it stopped, so its
//  progression carries on. Nothing logged is touched; only what stopping did is undone.
//

import Foundation
import SwiftData
import OSLog

extension Program {
    /// The week the program stopped in. Weeks before it had finished, and weeks after it hadn't started.
    private var stoppedWeek: ProgramWeek? {
        programWeeks.first { $0.status == .stopped }
    }

    /// A stopped program with days left can run again. Travel plans and the watch's copies can't.
    var canResume: Bool {
        guard status == .stopped, !isTravel, !isFromSnapshot, let week = stoppedWeek else { return false }
        return !week.workouts.isEmpty
    }

    /// Runs the program again from where it stopped. The week it stopped in picks up again: a workout
    /// left partway is in progress, paused since the stop, and the rest wait to start. The caller stops
    /// the running program first, since only one runs.
    func resume() {
        guard canResume, let week = stoppedWeek else {
            Logger.program.warning("Cannot resume this Program.")
            return
        }
        TraceLog.record(.workout, "Resuming \(traceDescription) at week \(week.order + 1)")
        templateType.weekPlanner.reopen(week, in: self)
        forgetSavedHistory()
        statusValue = .active
        lockedValue = false
        for programWeek in programWeeks where programWeek.status == .stopped {
            programWeek.unstop(asCurrent: programWeek === week)
        }
    }

    /// Stopping saved the program's sets in the long history. While it runs again they'd only repeat it,
    /// and they'd miss what's logged from now on, so they go. Its next end saves it whole.
    private func forgetSavedHistory() {
        guard let modelContext else { return }
        do {
            try HistoryArchive.programWillResume(self, in: modelContext)
        } catch {
            Logger.persistence.error("Could not clear a resumed program's saved history: \(error.localizedDescription)")
        }
    }
}
