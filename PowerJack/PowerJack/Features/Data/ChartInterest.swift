import Foundation

/// The lifts and muscles the lifter looks at on the Data tab, kept on this device only. Each look adds
/// a point, and points halve every 30 days, so recent interest counts most. Charts with nothing to show
/// by default pick the lift or muscle with the highest score.
struct ChartInterest: Codable, Equatable {
    static let storageKey = "data.chartInterest"
    static let version = 1
    static let halfLifeDays = 30.0

    /// A score as of `date`.
    struct Mark: Codable, Equatable {
        var score: Double
        var date: Date
    }

    private var version = Self.version
    private(set) var lifts: [String: Mark] = [:]
    private(set) var muscles: [String: Mark] = [:]

    init() {}

    /// Empty for missing, unreadable or other-version data.
    init(data: Data) {
        guard let saved = try? JSONDecoder().decode(Self.self, from: data), saved.version == Self.version else {
            self.init()
            return
        }
        self = saved
    }

    func score(lift key: String, now: Date = .now) -> Double { Self.decayed(lifts[key], now) }
    func score(muscle: Muscle, now: Date = .now) -> Double { Self.decayed(muscles[muscle.rawValue], now) }

    /// One look at the lifts and muscles a chart shows.
    func noting(lifts keys: [String], muscles: [Muscle], now: Date = .now) -> Self {
        var updated = self
        for key in Set(keys) { updated.lifts[key] = Self.bumped(lifts[key], now) }
        for muscle in Set(muscles) { updated.muscles[muscle.rawValue] = Self.bumped(self.muscles[muscle.rawValue], now) }
        // Forget what faded to almost nothing, so the store stays small.
        updated.lifts = updated.lifts.filter { Self.decayed($0.value, now) >= 0.01 }
        updated.muscles = updated.muscles.filter { Self.decayed($0.value, now) >= 0.01 }
        return updated
    }

    var encoded: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    private static func decayed(_ mark: Mark?, _ now: Date) -> Double {
        guard let mark else { return 0 }
        let days = max(0, now.timeIntervalSince(mark.date) / 86_400)
        return mark.score * pow(0.5, days / halfLifeDays)
    }

    private static func bumped(_ mark: Mark?, _ now: Date) -> Mark {
        Mark(score: decayed(mark, now) + 1, date: now)
    }
}

extension ChartInterest {
    /// Adds a look at the lifts and muscles a chart shows. The gallery reads it when it next rebuilds,
    /// so noting never redraws the screen.
    static func note(_ options: StudyOptions, in defaults: UserDefaults = .standard) {
        note(lifts: options.exerciseKeys + [options.secondExercise].compactMap { $0 }, muscles: options.muscles,
             in: defaults)
    }

    static func note(lifts: [String], muscles: [Muscle], in defaults: UserDefaults = .standard) {
        guard !lifts.isEmpty || !muscles.isEmpty else { return }
        defaults.set(saved(in: defaults).noting(lifts: lifts, muscles: muscles).encoded, forKey: storageKey)
    }

    static func saved(in defaults: UserDefaults = .standard) -> ChartInterest {
        ChartInterest(data: defaults.data(forKey: storageKey) ?? Data())
    }
}
