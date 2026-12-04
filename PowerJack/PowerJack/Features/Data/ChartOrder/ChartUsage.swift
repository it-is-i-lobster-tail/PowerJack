import Foundation

/// How often the lifter opens each gallery chart and how long they look at it, kept on this device only.
/// The gallery puts the most used charts first. Each tile has its own key (see `GalleryTileKey`).
///
/// A tap counts as 1. Looking counts too: every 30 seconds on a chart's page equal one tap, with each
/// look capped at a minute, so one long read can't outweigh steady use. The last 30 days weigh 70%,
/// days 31 to 90 weigh 30%, and anything older is forgotten.
struct ChartUsage: Codable, Equatable {
    static let storageKey = "data.chartUsage"
    static let version = 1

    static let secondsPerTap = 30.0
    static let viewCap = 60.0
    static let recentDays = 30
    static let keptDays = 90
    static let recentWeight = 0.7
    static let olderWeight = 0.3

    /// One chart's use on one day.
    struct Day: Codable, Equatable {
        var day: Date
        var taps = 0
        var seconds = 0.0
    }

    private var version = Self.version
    private(set) var days: [String: [Day]] = [:]

    init() {}

    /// Empty for missing, unreadable or other-version data.
    init(data: Data) {
        guard let saved = try? JSONDecoder().decode(Self.self, from: data), saved.version == Self.version else {
            self.init()
            return
        }
        self = saved
    }

    var encoded: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    /// One open of the chart from the gallery.
    func tapping(_ key: String, now: Date = .now, calendar: Calendar = .current) -> Self {
        updating(key, now: now, calendar: calendar) { $0.taps += 1 }
    }

    /// One look at the chart's page, capped so a long look counts as a short one.
    func viewing(_ key: String, seconds: Double, now: Date = .now, calendar: Calendar = .current) -> Self {
        let counted = min(max(seconds, 0), Self.viewCap)
        guard counted > 0 else { return self }
        return updating(key, now: now, calendar: calendar) { $0.seconds += counted }
    }

    /// Every used chart's score as of `now`.
    func scores(now: Date = .now, calendar: Calendar = .current) -> [String: Double] {
        days.mapValues { Self.score($0, now: now, calendar: calendar) }.filter { $0.value > 0 }
    }

    func score(_ key: String, now: Date = .now, calendar: Calendar = .current) -> Double {
        Self.score(days[key] ?? [], now: now, calendar: calendar)
    }

    /// Drops use older than 90 days, so the store stays small.
    func pruned(now: Date = .now, calendar: Calendar = .current) -> Self {
        var updated = self
        updated.days = days.compactMapValues { entries in
            let kept = entries.filter { Self.age($0.day, now: now, calendar: calendar) < Self.keptDays }
            return kept.isEmpty ? nil : kept
        }
        return updated
    }

    private func updating(_ key: String, now: Date, calendar: Calendar, change: (inout Day) -> Void) -> Self {
        var updated = self
        let today = calendar.startOfDay(for: now)
        var entries = days[key] ?? []
        if let index = entries.firstIndex(where: { $0.day == today }) {
            change(&entries[index])
        } else {
            var day = Day(day: today)
            change(&day)
            entries.append(day)
        }
        updated.days[key] = entries
        return updated.pruned(now: now, calendar: calendar)
    }

    private static func score(_ entries: [Day], now: Date, calendar: Calendar) -> Double {
        entries.reduce(0) { total, entry in
            let age = age(entry.day, now: now, calendar: calendar)
            let weight = age < recentDays ? recentWeight : age < keptDays ? olderWeight : 0
            return total + weight * (Double(entry.taps) + entry.seconds / secondsPerTap)
        }
    }

    /// Whole days before today: 0 for today.
    private static func age(_ day: Date, now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: now)).day ?? 0
    }
}
