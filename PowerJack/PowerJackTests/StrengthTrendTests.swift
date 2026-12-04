import Foundation
import Testing
@testable import PowerJack

@MainActor
struct StrengthTrendTests {
    /// A small seeded generator so every run sees the same "random" history.
    private struct Seeded {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(1 << 53)
        }
        /// Roughly normal, mean 0, standard deviation 1.
        mutating func normal() -> Double { (0..<12).reduce(0) { sum, _ in sum + next() } - 6 }
    }

    /// A made-up lifter whose slope pulls toward `base + Σ bₖ·xₖ` with a 12-week half-life.
    /// Workouts land on random days of the week; each reads 100·ln(max) plus noise.
    private func history(weeks: Int, base: Double, b: [Double], noise: Double, seed: UInt64)
        -> (observations: [StrengthTrend.Observation], timesPerWeek: [Double]) {
        var random = Seeded(state: seed)
        // Lifters train in stretches: 0 to 3 times a week, changing every 8 weeks.
        var stretch = 0.0
        let times = (0..<weeks).map { week -> Double in
            if week.isMultiple(of: 8) { stretch = Double(Int(random.next() * 4)) }
            return stretch
        }
        let pull = Foundation.log(2.0) / 12
        var level = 100 * Foundation.log(2000.0), slope = base
        var observations: [StrengthTrend.Observation] = []
        let day = 1.0 / 7
        for week in 0..<weeks {
            let target = base + b.enumerated().reduce(0) { sum, lag in
                week - lag.offset - 1 >= 0 ? sum + lag.element * times[week - lag.offset - 1] : sum
            }
            let days = Set((0..<Int(times[week])).map { _ in Int(random.next() * 7) })
            for d in 0..<7 {
                if days.contains(d) {
                    observations.append(.init(time: Double(week) + Double(d) * day, week: week,
                                              value: level + noise * random.normal()))
                }
                slope += (target - slope) * pull * day
                level += slope * day
            }
        }
        return (observations, times)
    }

    private func fit(_ h: (observations: [StrengthTrend.Observation], timesPerWeek: [Double])) -> StrengthTrend? {
        let weeks = h.timesPerWeek.count
        return StrengthTrend(h.observations, timesPerWeek: h.timesPerWeek, now: Double(weeks) - 0.5, nowWeek: weeks - 1)
    }

    @Test func findsARealFrequencyEffect() throws {
        let trend = try #require(fit(history(weeks: 156, base: -0.2, b: [0.15, 0.1, 0.05, 0], noise: 2, seed: 1)))
        #expect(trend.effectIsClear, "effect \(trend.effect) ± \(trend.effectError)")
        #expect(trend.effectRange.contains(0.3), "effect \(trend.effect) ± \(trend.effectError)")
    }

    @Test func noEffectStaysUnclear() throws {
        let trend = try #require(fit(history(weeks: 104, base: 0.1, b: [0, 0, 0, 0], noise: 3, seed: 2)))
        #expect(!trend.effectIsClear)
        #expect(trend.rateRange.contains(0.1))
    }

    @Test func readsASteadyRateFromUnevenWorkouts() throws {
        let trend = try #require(fit(history(weeks: 80, base: 0.25, b: [0, 0, 0, 0], noise: 0.5, seed: 3)))
        #expect(abs(trend.rate - 0.25) < 0.05)
    }

    @Test func needsEnoughHistory() {
        #expect(fit(history(weeks: 12, base: 0.2, b: [0, 0, 0, 0], noise: 2, seed: 4)) == nil)
    }
}
