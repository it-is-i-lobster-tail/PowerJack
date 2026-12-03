//
//  RestTicks.swift
//  PowerJack
//
//  When a rest countdown on screen needs redrawing.
//

import SwiftUI

/// Once a second while a rest runs, on its whole seconds, and not at all otherwise, so a screen
/// with no rest running isn't redrawn every second for nothing.
struct RestTicks: TimelineSchedule {
    let rest: RestPeriod?

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> [Date] {
        guard let rest, rest.endsAt > startDate else { return [startDate] }
        let elapsed = max(0, startDate.timeIntervalSince(rest.startedAt).rounded(.down))
        let first = rest.startedAt.addingTimeInterval(elapsed)
        // Through the rest's end, so the countdown goes once it's over.
        let count = Int(rest.endsAt.timeIntervalSince(first).rounded(.up))
        return [startDate] + (1...max(1, count)).map { first.addingTimeInterval(Double($0)) }
    }
}
