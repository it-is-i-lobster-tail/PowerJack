import Foundation
import Testing

@testable import PowerJack

@MainActor
struct AdaptiveForecastCalibrationTests {
    typealias Session = AdaptiveForecast.Session

    private struct Score {
        var n = 0
        var bias = 0.0
        var absolute = 0.0
        var covered = 0

        mutating func record(_ forecast: Double, observed: Double, width: Double) {
            let error = AdaptiveForecast.signedError(forecast: forecast, observed: observed)
            n += 1
            bias += error
            absolute += abs(error)
            if abs(error) <= width { covered += 1 }
        }

        var report: String {
            let size = Double(n)
            return String(format: "n=%d bias=%.3f MAPE=%.3f coverage=%.2f%%", n, bias / size, absolute / size, 100 * Double(covered) / size)
        }
    }

    private struct Comparison {
        var adaptive = Score()
        var baseline = Score()

        mutating func record(_ forecast: AdaptiveForecast, observed: Double) {
            adaptive.record(forecast.pounds, observed: observed, width: forecast.uncertainty)
            baseline.record(forecast.baselinePounds, observed: observed, width: forecast.baselineUncertainty)
        }

        func report(_ name: String) {
            print("Forecast replay \(name) | adaptive \(adaptive.report) | time-only \(baseline.report)")
        }
    }

    @Test("Replay the hand-written and simulator chart histories with each direct performance held out")
    func repositoryFixtures() {
        let chart = replay(ChartSearchFixture.history())
        chart.report("chart")
        #expect(chart.adaptive.n == 3)
        #expect(chart.adaptive.absolute <= chart.baseline.absolute)
        #expect(chart.adaptive.n == chart.baseline.n)
        #if DEBUG && targetEnvironment(simulator)
        let simulator = replay(ChartSearchSampleHistoryTests.history)
        simulator.report("simulator")
        #expect(simulator.adaptive.n >= 10)
        #endif
    }

    private func replay(_ history: StudyHistory) -> Comparison {
        let keys = Set(history.sessions.map(\.key))
        var structures: [String: ExerciseStructure] = [:]
        for entry in ExerciseCatalog.entries where keys.contains("catalog:" + entry.id) {
            let document = ExerciseSearch.Document(entry)
            structures[document.key] = document.structure
        }
        var result = Comparison()
        var prefix: [Session] = []
        for row in history.sessions where row.finished && !row.timed && !row.usesBands {
            let sets = row.done.compactMap { set -> (pounds: Double, reps: Int)? in
                guard let load = set.load, let reps = set.reps else { return nil }
                return (Double(load) / 10, reps)
            }
            guard let observed = LiftRules.oneRepMax(sets: sets, repsLeft: row.done.last?.rating?.rawValue) else { continue }
            if let last = prefix.last(where: { $0.key == row.key }),
               row.date.timeIntervalSince(last.date) >= AdaptiveForecast.breakDuration {
                let relative = prefix.map { session -> Session in
                    let similarity = structures[session.key].flatMap { lift in
                        structures[row.key].map { lift.similarity(to: $0) }
                    } ?? 0
                    return Session(key: session.key, date: session.date, pounds: session.pounds, similarity: similarity)
                }
                if let forecast = AdaptiveForecast.predict(target: row.key, maxPounds: last.pounds, history: relative, at: row.date) {
                    result.record(forecast, observed: observed)
                } else {
                    Issue.record("Missing prediction for \(row.key) on \(row.date)")
                }
            }
            prefix.append(Session(key: row.key, date: row.date, pounds: observed, similarity: 1))
        }
        return result
    }

    // Synthetic outcomes chosen independently of the prescription. Rotate six hypothetical
    // lifters per group so different amounts of prior history precede each response.
    private enum Group: String, CaseIterable {
        case sparse, stable, falling, improving, conflicting

        var outcomes: [Double] {
            switch self {
            case .sparse: [-10, -6, -5, -2, 0, 3]
            case .stable: [-7, -3, -1, 0, 2, 5]
            case .falling: [-12, -8, -6, -5, -2, 2]
            case .improving: [-5, -1, 1, 3, 6, 10]
            case .conflicting: [-8, -7, -6, -5, -4, -1]
            }
        }

        var sourceChanges: [Double] {
            switch self {
            case .sparse: []
            case .stable: [0]
            case .falling: [-10]
            case .improving: [12]
            case .conflicting: [12, -8]
            }
        }
    }

    @Test("Walk forward through simulated returns and check sensitivity without tuning on held-out outcomes")
    func syntheticReplay() throws {
        let variants: [(String, AdaptiveForecast.Calibration)] = [
            ("defaults", .init()), ("prior4", .init(priorReturns: 4)), ("prior16", .init(priorReturns: 16)),
            ("decline0.5%", .init(weeklyDecline: 0.005)), ("decline1.5%", .init(weeklyDecline: 0.015)),
            ("cap1%", .init(gainLimit: 0.01)), ("cap3%", .init(gainLimit: 0.03))
        ]
        for (name, calibration) in variants {
            var total = Comparison()
            for group in Group.allCases {
                let result = try simulate(group, calibration, total: &total)
                if name == "defaults" { result.report(group.rawValue) }
                #expect(result.adaptive.n == 72)
                #expect(result.adaptive.n == result.baseline.n)
            }
            total.report(name)
            #expect(total.adaptive.n == 360)
            #expect(total.adaptive.absolute.isFinite)
        }
    }

    @Test("Conflicting signals with falling, flat and rising outcomes across different gaps")
    func mixedOutcomes() throws {
        var total = Comparison()
        var random = SplitMix64(seed: 0x5077)
        for person in 0..<60 {
            var history: [Session] = []
            var date = Date(timeIntervalSinceReferenceDate: 0)
            var actual = Double(100 + person * 3)
            var sourceMax = [80.0, 160.0]
            for cycle in 0..<16 {
                let weeks = random.int(2...10)
                let start = date
                let prior = actual
                history.append(.init(key: "press", date: start, pounds: prior, similarity: 1))
                for source in 0...1 {
                    let high = (person + source).isMultiple(of: 2)
                    let shift = (high ? 1.0 : -1.0) * (0.04 + 0.10 * random.unit())
                    let base = sourceMax[source]
                    sourceMax[source] *= 1 + shift
                    for week in 0..<weeks {
                        let value = base * (week == 0 ? 1 : 1 + shift)
                        history.append(.init(key: "source\(source)", date: start.addingTimeInterval(Double(week) * 604_800),
                                             pounds: value, similarity: 0.91))
                    }
                }
                date.addTimeInterval(Double(weeks) * 604_800)
                let forecast = try #require(AdaptiveForecast.predict(target: "press", maxPounds: prior, history: history, at: date))
                #expect(forecast.signals.contains { $0.change > 0 })
                #expect(forecast.signals.contains { $0.change < 0 })
                #expect(forecast.pounds >= forecast.baselinePounds && forecast.pounds <= prior)
                // Balanced direct responses, independent of signal sign and prescription.
                let response = Double((person + cycle) % 3 - 1) * 0.06 + 0.04 * (random.unit() - 0.5)
                actual = prior * (1 + response)
                total.record(forecast, observed: actual)
                history.append(.init(key: "press", date: date, pounds: actual, similarity: 1, forecast: forecast))
                date.addTimeInterval(7 * 86_400)
            }
        }
        #expect(total.adaptive.n == 960)
        #expect(total.adaptive.absolute.isFinite)
        total.report("balanced mixed outcomes")
    }

    private func simulate(_ group: Group, _ calibration: AdaptiveForecast.Calibration, total: inout Comparison) throws -> Comparison {
        var result = Comparison()
        for person in 0..<6 {
            var date = Date(timeIntervalSinceReferenceDate: 0)
            var max = Double(135 + 40 * person)
            var history = [Session(key: "bench", date: date, pounds: max, similarity: 1)]
            var starting = [40.0, 150.0]
            for cycle in 0..<16 {
                for (index, change) in group.sourceChanges.enumerated() {
                    for week in 0...5 {
                        let pounds = starting[index] * (1 + change / 100 * Double(week) / 5)
                        history.append(Session(key: "source\(index)", date: date.addingTimeInterval(Double(week) * 604_800),
                                               pounds: pounds, similarity: 0.95))
                    }
                    starting[index] *= 1 + change / 100
                }
                date.addTimeInterval(42 * 86_400)
                let next = AdaptiveForecast.predict(target: "bench", maxPounds: max, history: history, at: date, calibration: calibration)
                let forecast = try #require(next)
                #expect(forecast.observations == cycle)
                #expect(forecast.pounds <= max * (1 + calibration.gainLimit))
                if group == .sparse || group == .falling {
                    #expect(abs(forecast.pounds - forecast.baselinePounds) < 1e-8)
                }
                let observed = max * (1 + group.outcomes[(cycle + person) % 6] / 100)
                if cycle >= 4 {
                    result.record(forecast, observed: observed)
                    total.record(forecast, observed: observed)
                }
                history.append(Session(key: "bench", date: date, pounds: observed, similarity: 1, forecast: forecast))
                max = observed
            }
        }
        return result
    }
}
