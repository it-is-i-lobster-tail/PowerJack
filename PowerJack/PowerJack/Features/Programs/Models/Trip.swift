//
//  Trip.swift
//  PowerJack
//
//  Time away from the gym. While a trip is on, its program waits where it is and picks up again on the
//  trip's end day. Planners, week counts and percent never see trips.
//

import Foundation
import SwiftData

@Model
final class Trip {
    // Defaults, optionals and no stored enums keep the model CloudKit-ready and readable by older versions.
    var startValue: Date?
    /// The start of the day the program picks up again.
    var endValue: Date?
    /// The order of the program week the trip comes after in the progress grid, -1 before week 1.
    var afterWeekValue: Int = 0
    /// The rest are for travel plans (not built yet). A break trip leaves them as they are.
    var trainsValue: Bool = false
    var equipmentValue: String = ""
    var minutesValue: Int = 0
    var daysPerWeekValue: Int = 0
    var cardioValue: Bool = false
    var endedEarlyValue: Bool = false
    /// Skips what's left of the paused week when the trip ends, so the next week starts fresh.
    var skipRestOfWeekValue: Bool = false
    var syncIDValue: UUID?
    var programValue: Program?

    init(start: Date, end: Date, afterWeek: Int, skipRestOfWeek: Bool) {
        self.startValue = start
        self.endValue = end
        self.afterWeekValue = afterWeek
        self.skipRestOfWeekValue = skipRestOfWeek
        self.syncIDValue = UUID()
    }
}

extension Trip {
    var start: Date { startValue ?? .distantPast }
    var end: Date { endValue ?? .distantPast }
    var afterWeek: Int { afterWeekValue }
    var endedEarly: Bool { endedEarlyValue }
    var skipsRestOfWeek: Bool { skipRestOfWeekValue }

    /// On until the start of its end day, unless it was ended early.
    func isCurrent(at date: Date = .now) -> Bool {
        !endedEarly && date < end
    }

    func change(end: Date, skipRestOfWeek: Bool) {
        endValue = end
        skipRestOfWeekValue = skipRestOfWeek
    }

    /// The skip is done once the trip is over (see `Program.endFinishedTrips`).
    func settle() {
        skipRestOfWeekValue = false
    }

    /// End Travel Now: the trip ends today and the program picks up right away.
    func endEarly(at date: Date = .now, calendar: Calendar = .current) {
        endedEarlyValue = true
        endValue = max(start, calendar.startOfDay(for: date))
    }
}
