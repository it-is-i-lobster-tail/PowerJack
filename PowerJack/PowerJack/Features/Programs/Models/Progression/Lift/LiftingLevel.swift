//
//  LiftingLevel.swift
//  PowerJack
//
//  How long someone has been lifting, which sets how fast a strength lift's max may rise. It's one stored date,
//  "lifting since", so a beginner becomes intermediate a year later without being asked again. With no choice
//  stored, history from PowerJack, imports or Apple Health stands in once it goes back at least a year.
//  The watch gets the choice with the iPhone's settings, and the iPhone's history with its program.
//

import Foundation
import SwiftData

enum LiftingLevel: Int, CaseIterable, Identifiable {
    case beginner, intermediate, advanced

    var id: Self { self }

    var title: String {
        switch self {
        case .beginner: "Beginner"
        case .intermediate: "Intermediate"
        case .advanced: "Advanced"
        }
    }

    /// How long someone at this level has been lifting, as a choice.
    var howLong: String {
        switch self {
        case .beginner: "Under 1 year"
        case .intermediate: "1–3 years"
        case .advanced: "3+ years"
        }
    }

    /// What the level means and does, for Settings.
    var note: String {
        switch self {
        case .beginner: "Lifting under a year. Your strength max can rise up to 3% a session."
        case .intermediate: "Lifting 1–3 years. Your strength max can rise up to 2% a session."
        case .advanced: "Lifting 3 years or more. Your strength max can rise up to 1% a session."
        }
    }

    /// The most a strength session can raise the max.
    var maxRiseShare: Double {
        switch self {
        case .beginner: 0.03
        case .intermediate: 0.02
        case .advanced: 0.01
        }
    }

    /// Years of lifting this level starts at.
    private var years: Double {
        switch self {
        case .beginner: 0
        case .intermediate: 1
        case .advanced: 3
        }
    }

    private static let yearSeconds = 365.25 * 86_400

    /// The level for someone lifting since `date`.
    static func level(since date: Date, now: Date = .now) -> LiftingLevel {
        let years = now.timeIntervalSince(date) / yearSeconds
        return allCases.last { years >= $0.years } ?? .beginner
    }

    // MARK: Stored

    /// The level to plan with. Unknown counts as intermediate, since PowerJack isn't built for beginners.
    static func current(in context: ModelContext?, now: Date = .now, defaults: UserDefaults = .standard) -> LiftingLevel {
        since(in: context, now: now, defaults: defaults).map { level(since: $0, now: now) } ?? .intermediate
    }

    /// Whether the level is known without asking: chosen before, or history at least a year old.
    static func isKnown(in context: ModelContext?, now: Date = .now, defaults: UserDefaults = .standard) -> Bool {
        since(in: context, now: now, defaults: defaults) != nil
    }

    /// Saves a choice as the date its lifting started, so the level grows with time.
    /// - Returns: The date saved.
    @discardableResult
    static func choose(_ level: LiftingLevel, now: Date = .now, defaults: UserDefaults = .standard) -> Date {
        let since = now.addingTimeInterval(-level.years * yearSeconds)
        defaults.set(since.timeIntervalSince1970, forKey: AppSettings.Key.liftingSince)
        return since
    }

    /// Saves a choice made on the watch, unless one was made here first.
    static func chooseFromWatch(since date: Date, defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: AppSettings.Key.liftingSince) == nil else { return }
        defaults.set(date.timeIntervalSince1970, forKey: AppSettings.Key.liftingSince)
    }

    /// The chosen date, else the earliest lifting in history when it's at least a year back. Less than a year of
    /// history doesn't say someone is a beginner; they may have lifted before PowerJack.
    private static func since(in context: ModelContext?, now: Date, defaults: UserDefaults) -> Date? {
        if let chosen = defaults.object(forKey: AppSettings.Key.liftingSince) as? Double {
            return Date(timeIntervalSince1970: chosen)
        }
        guard let first = firstLifted(in: context, defaults: defaults), level(since: first, now: now) != .beginner else { return nil }
        return first
    }

    /// On the watch, the earliest lifting the iPhone knows of, which the watch's own store may not hold.
    static let iPhoneFirstLiftedKey = "sync.iPhoneFirstLifted"

    /// The earliest lifting PowerJack knows of: a logged set, an imported set, or a strength workout in Apple Health.
    static func firstLifted(in context: ModelContext?, defaults: UserDefaults = .standard) -> Date? {
        var dates: [Date] = []
        if let context {
            if let set = WorkoutSet.firstCompletedAt(in: context) { dates.append(set) }
            if let imported = firstImported(in: context) { dates.append(imported) }
        }
        if let health = defaults.object(forKey: AppSettings.Key.healthStrengthSince) as? Double {
            dates.append(Date(timeIntervalSince1970: health))
        }
        if let iPhone = defaults.object(forKey: iPhoneFirstLiftedKey) as? Double {
            dates.append(Date(timeIntervalSince1970: iPhone))
        }
        return dates.min()
    }

    private static func firstImported(in context: ModelContext) -> Date? {
        var descriptor = FetchDescriptor<ImportedSet>(
            predicate: #Predicate { $0.trainingDay != "" },
            sortBy: [SortDescriptor(\.trainingDay)]
        )
        descriptor.fetchLimit = 1
        guard let day = (try? context.fetch(descriptor))?.first?.trainingDay else { return nil }
        // Training days are stored as "yyyy-MM-dd".
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: day)
    }
}
