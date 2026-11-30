//
//  TravelNotices.swift
//  PowerJack
//
//  The two notices a trip sends: the evening before its end day, and that morning. Tapping either opens
//  the program page. `WorkoutReminders` keeps them in line with the current trip.
//

import Foundation

struct TravelNotice: Equatable {
    let id: String
    let date: Date
    let title: String
    let body: String
}

enum TravelNotices {
    nonisolated static let category = "travel"
    static let dayBeforeID = "travel-back-tomorrow"
    static let welcomeBackID = "travel-welcome-back"
    static var ids: [String] { [dayBeforeID, welcomeBackID] }

    /// The morning notice goes out at 8 AM.
    static let morningMinute = 8 * 60

    /// The notices still to come for `program`'s current trip, or none when it has no trip.
    static func make(for program: Program, eveningMinute: Int, at now: Date = .now, calendar: Calendar = .current) -> [TravelNotice] {
        guard let trip = program.currentTrip(at: now), let resume = program.resumeTitle(after: trip) else { return [] }
        let endDay = calendar.startOfDay(for: trip.end)
        let dayBefore = calendar.date(byAdding: .day, value: -1, to: endDay).flatMap {
            calendar.date(byAdding: .minute, value: eveningMinute, to: $0)
        }
        let morning = calendar.date(byAdding: .minute, value: morningMinute, to: endDay)

        let notices = [
            dayBefore.map {
                TravelNotice(
                    id: dayBeforeID, date: $0, title: "Back to it tomorrow",
                    body: "Your \(program.templateName) program picks up tomorrow with \(resume)."
                )
            },
            morning.map {
                TravelNotice(
                    id: welcomeBackID, date: $0, title: "Welcome back",
                    body: "Travel Mode is off. \(resume) is ready when you are."
                )
            },
        ]
        return notices.compactMap { $0 }.filter { $0.date > now }
    }
}
