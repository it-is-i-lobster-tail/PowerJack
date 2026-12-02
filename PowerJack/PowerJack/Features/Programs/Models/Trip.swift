//
//  Trip.swift
//  PowerJack
//
//  Time away from the gym. While a trip is on, its program waits where it is and picks up again on the
//  trip's end day. Planners, week counts and percent never see trips. A training trip runs a short
//  travel plan of its own (see `Program+Travel`).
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
    /// The travel plan's answers. A break trip leaves them as they are.
    var trainsValue: Bool = false
    /// A `TravelEquipment` raw value.
    var equipmentValue: String = ""
    var minutesValue: Int = 0
    var daysPerWeekValue: Int = 0
    var cardioValue: Bool = false
    var endedEarlyValue: Bool = false
    /// Skips what's left of the paused week when the trip ends, so the next week starts fresh.
    var skipRestOfWeekValue: Bool = false
    var syncIDValue: UUID?
    var programValue: Program?
    /// The travel plan the lifter trains on while away. Nil for a break.
    @Relationship(deleteRule: .cascade, inverse: \Program.travelTripValue)
    var travelProgramValue: Program?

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
    var trains: Bool { trainsValue }
    var travelProgram: Program? { travelProgramValue }
    var equipment: TravelEquipment { TravelEquipment(rawValue: equipmentValue) ?? .hotel }
    var minutes: Int { minutesValue }
    var daysPerWeek: Int { daysPerWeekValue }
    /// Some travel days end with a run in Wind Run.
    var runs: Bool { cardioValue }

    /// On until the start of its end day, unless it was ended early.
    func isCurrent(at date: Date = .now) -> Bool {
        !endedEarly && date < end
    }

    /// Makes this a training trip on `travelProgram`.
    func train(on travelProgram: Program, equipment: TravelEquipment, minutes: Int, daysPerWeek: Int, runs: Bool = false) {
        trainsValue = true
        cardioValue = runs
        equipmentValue = equipment.rawValue
        minutesValue = minutes
        daysPerWeekValue = daysPerWeek
        travelProgramValue = travelProgram
    }

    /// Weeks of travel plan the trip holds from `date`.
    func weeks(from date: Date, calendar: Calendar = .current) -> Int {
        Self.weeks(from: date, to: end, calendar: calendar)
    }

    /// A week for every 7 days or part of 7 from `date`'s day to `end`'s.
    static func weeks(from date: Date, to end: Date, calendar: Calendar = .current) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: end)).day ?? 0
        return max(1, Int((Double(days) / 7).rounded(.up)))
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

/// What the lifter has to train with on a trip. Stored as its raw value, read with a fallback.
enum TravelEquipment: String, CaseIterable, Identifiable {
    case hotel, dumbbells, bodyweight, fullGym

    var id: Self { self }

    var title: String {
        switch self {
        case .hotel: "Hotel gym"
        case .dumbbells: "Dumbbells and bodyweight"
        case .bodyweight: "Bodyweight only"
        case .fullGym: "Full gym"
        }
    }

    var hint: String? {
        switch self {
        case .hotel: "Dumbbells, a bench, one cable station"
        case .dumbbells: "No bench"
        case .bodyweight: nil
        case .fullGym: "All the equipment you usually use"
        }
    }
}
