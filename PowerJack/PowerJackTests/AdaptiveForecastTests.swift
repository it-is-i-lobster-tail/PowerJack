import Foundation
import Testing

@testable import PowerJack

struct AdaptiveForecastTests {
    typealias Session = AdaptiveForecast.Session
    typealias Forecast = AdaptiveForecast

    private func day(_ value: Double) -> Date { Date(timeIntervalSinceReferenceDate: value * 86_400) }
    private func bench(_ date: Double, pounds: Double = 235, forecast: Forecast? = nil) -> Session {
        Session(key: "bench", date: day(date), pounds: pounds, similarity: 1, forecast: forecast)
    }

    private func related(_ gain: Double, from offset: Double = 0, key: String = "dumbbell",
                         start: Double = 50, similarity: Double = 0.95) -> [Session] {
        (0...5).map { week in
            Session(key: key, date: day(offset + 7 * Double(week)), pounds: start * (1 + gain * Double(week) / 5),
                    similarity: similarity)
        }
    }

    private func forecast(_ history: [Session], at date: Double = 42) throws -> Forecast {
        try #require(Forecast.predict(target: "bench", maxPounds: 235, history: history, at: day(date)))
    }

    @Test("The clock ignores related work, excludes future data and preserves first use")
    func directClock() throws {
        let onlyRelated = related(0.12)
        #expect(Forecast.predict(target: "bench", maxPounds: 235, history: onlyRelated, at: day(42)) == nil)
        let past = [bench(0)] + onlyRelated
        #expect(Forecast.predict(target: "bench", maxPounds: 235, history: past, at: day(14).addingTimeInterval(-1)) == nil)
        #expect(try forecast(past, at: 14).baselinePounds == 235 * 0.99)
        #expect(try forecast(past, at: 14.1).baselinePounds < 235 * 0.99)
        #expect(try forecast(past + [bench(42), bench(44)]) == forecast(past))
        #expect(try forecast([bench(0)], at: 1_000).pounds == 235 * 0.8)
    }

    @Test("The same time-only rule applies on both sides of 90 days and stops at the 20% floor")
    func longBreak() throws {
        for days in [14.0, 21, 89, 90, 91, 112, 147, 365] {
            let prediction = try forecast([bench(0)], at: days)
            let expected = 235 * (1 - min(0.20, 0.01 * (days / 7 - 1)))
            #expect(abs(prediction.pounds - expected) < 1e-8)
            #expect(prediction.pounds == prediction.baselinePounds)
        }
    }

    @Test("The six-week 235 lb bench return can decline, hold or take part of a gain")
    func benchReturn() throws {
        let none = try forecast([bench(0)])
        #expect(none.pounds == 235 * 0.95)
        #expect(none.signals.isEmpty)
        let missing = try forecast([bench(0)] + related(0.12).dropFirst())
        #expect(missing == none)
        #expect(try forecast([bench(0)] + related(-0.1)).pounds == none.pounds)
        #expect(try forecast([bench(0)] + related(0)).pounds == 235)
        let improving = try forecast([bench(0)] + related(0.12))
        #expect(improving.baselinePounds == none.pounds)
        #expect(improving.pounds > 235)
        #expect(improving.pounds < improving.projectedPounds)
        #expect(improving.pounds <= 235 * 1.02)
        let scaled = try forecast([bench(0)] + related(0.12, start: 100))
        #expect(improving == scaled)
        let sparse = try forecast([bench(0), related(0.12)[0], related(0.12)[5]])
        #expect(sparse.pounds <= 235)
        let weak = try forecast([bench(0)] + related(0.12, similarity: 0.2))
        #expect(weak.pounds < improving.pounds)
        let mixed = try forecast([bench(0)] + related(0.12) + related(-0.08, key: "incline"))
        #expect(mixed.uncertainty > improving.uncertainty)
        #expect(mixed.pounds <= 235)
    }

    @Test("One unusual return changes a directional fit slightly and is counted once on replay")
    func transfer() throws {
        let before = [bench(0)] + related(0.10)
        let saved = try forecast(before)
        let after = before + [bench(42, pounds: 500, forecast: saved)] + related(0.10, from: 42, start: 55)
        let updated = try forecast(after, at: 84)
        #expect(updated.observations == 1)
        #expect(updated.bias == Forecast.signedError(forecast: saved.pounds, observed: 500))
        #expect(updated.meanAbsoluteError == -updated.bias)
        #expect(updated.coverage == 0)
        #expect(updated.uncertainty > saved.uncertainty)
        let slope = try #require(updated.signals.first?.transfer)
        #expect(slope > 0.5 && slope < 0.6)
        #expect(try forecast((after + after).reversed(), at: 84) == updated)
        let data = try JSONEncoder().encode(after)
        #expect(try forecast(JSONDecoder().decode([Session].self, from: data), at: 84) == updated)

        // A prior return to bench supplies no dumbbell return. The reverse stays on its prior.
        let reverse = try #require(Forecast.predict(target: "dumbbell", maxPounds: 60, history: after + [bench(91)], at: day(98)))
        #expect(reverse.observations == 0)
        #expect(reverse.signals.first?.source == "bench")
        #expect(reverse.signals.first?.transfer == 0.5)
    }

    @Test("A sustained step change can reach each experimental ceiling but never the projected gain")
    func gainCeilings() throws {
        let baseline = related(0)
        let history = [bench(0), baseline[0]] + related(0, start: 60).dropFirst()
        for cap in [0.01, 0.02, 0.03] {
            let prediction = try #require(Forecast.predict(
                target: "bench", maxPounds: 235, history: history, at: day(42), calibration: .init(gainLimit: cap)
            ))
            #expect(prediction.pounds == 235 * (1 + cap))
            #expect(prediction.pounds < prediction.projectedPounds)
        }
    }

    @Test("An archived prediction stays frozen when earlier logs change")
    func frozenPrediction() throws {
        let saved = try forecast([bench(0)] + related(0.12))
        let history = [bench(0), bench(42, pounds: 235, forecast: saved)]
        let prediction = try forecast(history, at: 84)
        #expect(abs(prediction.bias - Forecast.signedError(forecast: saved.pounds, observed: 235)) < 1e-8)
        let legacy = try forecast([bench(0), bench(42)], at: 84)
        #expect(legacy.bias < 0)
        #expect(legacy.coverage == 1)
        #expect(Forecast.signedError(forecast: 110, observed: 100) == 10)
        #expect(Forecast.signedError(forecast: 410, observed: 400) == 2.5)
    }

    @Test("Repeated direct returns update only the observed pair and do not leak between lifters")
    func repeatedEvidence() throws {
        var history = [bench(0)]
        var first = 0.0
        for cycle in 0..<6 {
            let start = 42 * Double(cycle)
            history += related(0.10, from: start)
            let prediction = try forecast(history, at: start + 42)
            if cycle == 1 { first = try #require(prediction.signals.first?.transfer) }
            history.append(bench(start + 42, pounds: 250, forecast: prediction))
        }
        history += related(0.10, from: 252)
        let final = try forecast(history, at: 294)
        let slope = try #require(final.signals.first?.transfer)
        #expect(first > 0.5 && slope > first)
        let other = try forecast([bench(0)] + related(0.10))
        #expect(other.signals.first?.transfer == 0.5)
        let opposite = try forecast(history + related(0.10, from: 252, key: "incline"), at: 294)
        #expect(opposite.signals.last?.transfer == 0.5)
    }

    @Test("One strong final set cannot hide repeated weakness on a related lift")
    func inconsistentSource() throws {
        let strong = related(0.12)
        var uneven = Array(related(-0.20).dropLast())
        uneven.append(try #require(strong.last))
        let good = try forecast([bench(0)] + strong)
        let mixed = try forecast([bench(0)] + uneven)
        #expect(mixed.uncertainty > good.uncertainty)
        #expect(mixed.pounds <= 235)
    }

    @Test("An isolated return ages continuously even when it crosses into the old group")
    func boundaryContinuity() throws {
        let past = [bench(0)] + related(0.10) + [bench(42, pounds: 260)]
        // Weekly direct work keeps the first observed return isolated.
        let weekly = (1...46).map { bench(42 + Double($0 * 7)) }
        let log = past + weekly + related(0.10, from: 364)
        let before = try forecast(log, at: 407 - 1.0 / 86_400)
        let after = try forecast(log, at: 407)
        #expect(after.observations == 1)
        #expect(abs(before.uncertainty - after.uncertainty) < 0.001)
        #expect(abs(before.pounds - after.pounds) < 0.001)
    }

    @Test("Real gaps determine logarithmic weighting and day 365 belongs to the older group")
    func ages() {
        #expect(Forecast.ageWeights(days: []).isEmpty)
        #expect(Forecast.ageWeights(days: [10]) == [0.75])
        #expect(Forecast.ageWeights(days: [365, 5_000]) == [0.125, 0.125])
        let weights = Forecast.ageWeights(days: [0, 30, 364.99, 365, 900])
        #expect(weights[0] > weights[1] && weights[1] > weights[2])
        #expect(abs(weights.prefix(3).reduce(0, +) - 0.75) < 1e-12)
        #expect(weights[3] == 0.125 && weights[4] == 0.125)
        #expect(Forecast.ageWeights(days: [0, 1])[0] < Forecast.ageWeights(days: [0, 300])[0])
    }
}
