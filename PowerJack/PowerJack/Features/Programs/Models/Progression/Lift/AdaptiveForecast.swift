import Foundation

/// A prediction made at Start, before the first set back. Rebuild personal learning from
/// completed sessions so edits, sync replay and deletion never increment a separate counter.
nonisolated struct AdaptiveForecast: Codable, Equatable, Sendable {
    static let breakDuration: TimeInterval = 14 * 86_400

    /// A session's estimate from completed work, independent of the prescribed weight.
    /// The caller supplies one lifter's history, with similarity relative to the target.
    struct Session: Codable, Equatable, Sendable {
        let key: String
        let date: Date
        let pounds: Double
        let similarity: Double
        var forecast: AdaptiveForecast?
    }

    /// The comparison for one source lift. Keep it with the prediction in case history changes.
    struct Signal: Codable, Equatable, Sendable {
        let source: String
        let change: Double
        let variance: Double
        let strength: Double
        let transfer: Double
    }

    /// Experimental settings for replay comparisons. See docs/adaptive-forecast.md.
    struct Calibration: Sendable {
        var weeklyDecline = 0.01
        var priorReturns = 8.0
        var gainLimit = 0.02
    }

    let target: String
    let at: Date
    let maxPounds: Double
    let signals: [Signal]
    let baselinePounds: Double
    let projectedPounds: Double
    let pounds: Double

    /// Historical signed and absolute percentage errors and fraction inside the forecast interval.
    let observations: Int
    let bias: Double
    let meanAbsoluteError: Double
    let coverage: Double?
    /// Half widths in signed percentage error, estimated separately for the two methods.
    let uncertainty: Double
    let baselineUncertainty: Double

    static func signedError(forecast: Double, observed: Double) -> Double {
        100 * (forecast - observed) / observed
    }

    /// Empty groups retain no influence. Use real elapsed ages, including gaps between observations.
    static func ageWeights(days: [Double]) -> [Double] {
        let scores = days.map { $0 < 365 ? recency($0) : 0 }
        let recent = scores.reduce(0, +)
        let old = Double(scores.filter { $0 == 0 }.count)
        return scores.map { $0 > 0 ? 0.75 * $0 / recent : 0.25 / old }
    }

    /// Limit the total precision of sparse histories too. A single observation supplies
    /// 0.75 effective observations on day zero and smoothly falls to 0.25 by day 365.
    private static func recency(_ age: Double) -> Double {
        0.75 - 0.5 * log1p(min(365, max(0, age)) / 30) / log1p(365 / 30.0)
    }

    static func predict(
        target: String, maxPounds: Double, history: [Session], at date: Date,
        calibration: Calibration = Calibration()
    ) -> Self? {
        guard maxPounds.isFinite, maxPounds > 0,
              let last = history.lazy.filter({ $0.key == target && $0.date < date && $0.pounds > 0 && $0.pounds.isFinite })
                .map(\.date).max(),
              date.timeIntervalSince(last) >= breakDuration else { return nil }

        // Target first at equal times. A simultaneous related session can anchor the next
        // gap, but was not knowable when making the current prediction.
        let ordered = history.filter {
            $0.date < date && $0.pounds.isFinite && $0.pounds > 0 && ($0.key == target || $0.similarity > 0)
        }.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            if $0.key != $1.key { return $0.key == target || ($1.key != target && $0.key < $1.key) }
            return $0.forecast != nil && $1.forecast == nil
        }
        var replay = Replay(target: target, calibration: calibration)
        var previous: Session?
        for session in ordered {
            if previous?.key == session.key && previous?.date == session.date { continue }
            replay.record(session)
            previous = session
        }
        return replay.forecast(maxPounds: maxPounds, at: date)
    }

    private struct Outcome {
        let forecast: AdaptiveForecast
        let date: Date
        let observed: Double
    }

    /// Replay only the returns for this direction. Related lifts' own predictions never update this fit.
    private struct Replay {
        let target: String
        let calibration: Calibration
        var outcomes: [Outcome] = []
        var direct: Session?
        var anchors: [String: Session] = [:]
        var related: [String: [Session]] = [:]

        mutating func record(_ session: Session) {
            if session.key != target {
                if let direct, session.date > direct.date {
                    related[session.key, default: []].append(session)
                } else {
                    anchors[session.key] = session
                }
                return
            }
            if let direct, session.date.timeIntervalSince(direct.date) >= breakDuration {
                // For older workouts reconstruct from the prefix, without using this return's load.
                let prediction: AdaptiveForecast?
                if let saved = session.forecast, saved.target == target,
                   saved.at > direct.date, saved.at <= session.date, saved.maxPounds > 0 {
                    prediction = saved
                } else {
                    prediction = forecast(maxPounds: direct.pounds, at: session.date)
                }
                if let prediction {
                    outcomes.append(Outcome(forecast: prediction, date: session.date, observed: session.pounds))
                }
            }
            for (key, work) in related { anchors[key] = work.last }
            related.removeAll(keepingCapacity: true)
            direct = session
        }

        func forecast(maxPounds: Double, at date: Date) -> AdaptiveForecast? {
            guard let direct else { return nil }
            let weeks = date.timeIntervalSince(direct.date) / 604_800
            let decline = min(0.20, (weeks - 1) * calibration.weeklyDecline)
            let fit = Fit(outcomes: outcomes, at: date, calibration: calibration)
            let signals = related.keys.sorted().compactMap { key -> Signal? in
                guard let anchor = anchors[key], let work = related[key], let latest = work.last else { return nil }
                let weeksWorked = Set(work.map { floor($0.date.timeIntervalSince(direct.date) / 604_800) })
                let consistency = min(1, Double(weeksWorked.count) / max(3, weeks - 1))
                let stale = max(0, date.timeIntervalSince(latest.date) / 604_800 - 1)
                let anchorAge = max(0, direct.date.timeIntervalSince(anchor.date) / 604_800 - 4)
                let similarity = min(1, latest.similarity)
                let strength = similarity * similarity * consistency * exp(-(stale + anchorAge) / 4)
                guard strength > 0 else { return nil }
                // A single strong last session should not erase an inconsistent run.
                // Blend every comparison with a one-week half-life relative to the latest.
                var mass = 0.0, sum = 0.0, squared = 0.0
                for session in work {
                    let weight = exp2(session.date.timeIntervalSince(latest.date) / 604_800)
                    let change = min(0.25, max(-0.25, session.pounds / anchor.pounds - 1))
                    mass += weight
                    sum += weight * change
                    squared += weight * change * change
                }
                let change = sum / mass
                let variance = max(0, squared / mass - change * change)
                return Signal(source: key, change: change, variance: variance, strength: strength, transfer: fit.transfer(from: key))
            }

            let evidence = Evidence(signals: signals)
            let uncertainty = fit.interval(extra: 2 * (1 - evidence.confidence) + 100 * evidence.spread)
            let projection = evidence.confidence * evidence.gain - (1 - evidence.confidence) * decline
            // Taper increases near the confidence and uncertainty gates to avoid large jumps.
            let trust = min(1, max(0, (evidence.confidence - 0.5) / 0.3))
            let precision = min(1, max(0, (12 - uncertainty) / 4))
            let gain = min(calibration.gainLimit, projection * 0.5 * trust * precision)
            return AdaptiveForecast(
                target: target, at: date, maxPounds: maxPounds, signals: signals,
                baselinePounds: maxPounds * (1 - decline),
                projectedPounds: maxPounds * (1 + projection),
                pounds: maxPounds * (1 + (projection > 0 ? gain : projection)),
                observations: outcomes.count, bias: fit.bias, meanAbsoluteError: fit.meanAbsoluteError,
                coverage: outcomes.isEmpty ? nil : fit.coverage, uncertainty: uncertainty,
                baselineUncertainty: fit.interval(extra: 2, baseline: true)
            )
        }
    }

    private struct Evidence {
        let gain: Double
        let spread: Double
        let confidence: Double

        init(signals: [Signal]) {
            let total = signals.reduce(0) { $0 + $1.strength }
            guard total > 0 else {
                gain = 0
                spread = 0
                confidence = 0
                return
            }
            let mean = signals.reduce(0) { $0 + $1.strength * $1.change } / total
            gain = max(0, signals.reduce(0) { $0 + $1.strength * $1.change * $1.transfer } / total)
            let variance = signals.reduce(0) { $0 + $1.strength * ($1.variance + pow($1.change - mean, 2)) } / total
            spread = sqrt(variance)
            // Many weak matches can't substitute for one close match. Falling work gets time-only decline.
            let best = signals.map(\.strength).max() ?? 0
            confidence = mean < 0 ? 0 : min(1, best / 0.81) / (1 + variance / pow(0.05, 2))
        }
    }

    /// Gaussian slope model, centred on partial transfer with eight 10% changes' worth
    /// of prior precision. Each return spends at most one observation across all sources.
    private struct Fit {
        struct Slope {
            var xy = 0.0
            var xx = 0.0
        }
        var slopes: [String: Slope] = [:]
        let prior: Double
        var bias = 0.0
        var meanAbsoluteError = 0.0
        var coverage = 0.0
        var squared = 0.0
        var squaredBaseline = 0.0
        var count = 0.0

        init(outcomes: [Outcome], at date: Date, calibration: Calibration) {
            prior = calibration.priorReturns * 0.1 * 0.1
            let days = outcomes.map { date.timeIntervalSince($0.date) / 86_400 }
            let weights = ageWeights(days: days)
            guard let largest = weights.max() else { return }
            let mass = weights.reduce(0, +)
            let scale = min(days.map(recency).reduce(0, +) / mass, 1 / largest)
            for (outcome, weight) in zip(outcomes, weights) {
                let prediction = outcome.forecast
                let error = signedError(forecast: prediction.pounds, observed: outcome.observed)
                let baseline = signedError(forecast: prediction.baselinePounds, observed: outcome.observed)
                bias += weight * error / mass
                meanAbsoluteError += weight * abs(error) / mass
                if abs(error) <= prediction.uncertainty { coverage += weight / mass }
                let precision = weight * scale
                count += precision
                squared += precision * pow(min(30, abs(error)), 2)
                squaredBaseline += precision * pow(min(30, abs(baseline)), 2)

                let total = prediction.signals.reduce(0) { $0 + $1.strength }
                guard total > 0 else { continue }
                let y = min(0.15, max(-0.15, outcome.observed / prediction.maxPounds - 1))
                for signal in prediction.signals where signal.change != 0 {
                    let x = signal.change
                    let leverage = min(1, 0.01 / (x * x))
                    let share = precision * leverage * signal.strength / max(1, total)
                    slopes[signal.source, default: Slope()].xy += share * x * y
                    slopes[signal.source, default: Slope()].xx += share * x * x
                }
            }
        }

        func transfer(from source: String) -> Double {
            let slope = slopes[source] ?? Slope()
            return min(1, max(0, (prior * 0.5 + slope.xy) / (prior + slope.xx)))
        }

        /// Approximate 90% interval on signed error, with four prior errors of 4 percentage points.
        /// Use RMS to widen it for persistent bias as well as scatter.
        func interval(extra: Double, baseline: Bool = false) -> Double {
            let sum = baseline ? squaredBaseline : squared
            return 1.645 * sqrt((4 * 16 + sum) / (4 + count)) + extra
        }
    }
}
