import Foundation

/// How fast a lift's estimated max is changing, and how that speed moves with how often the lift is trained.
///
/// A local linear trend model, read with a Kalman filter. Strength has a level and a slope (percent a week).
/// Each workout's estimated max, as 100·ln(max), is the level plus day-to-day noise. Workouts can be any
/// distance apart: between two of them the slope pulls back toward a target pace (mean reversion, so training
/// never implies endless acceleration) and the level moves by the slope integrated over the gap. The target pace is
/// a distributed lag on training frequency: a + b₁x₁ + b₂x₂ + b₃x₃ + b₄x₄, where xₖ is times trained k weeks before.
/// a and the b's ride in the state as constants, so the filter estimates them alongside the level and slope.
nonisolated struct StrengthTrend: Equatable, Sendable {
    /// One workout: weeks since the first workout, the calendar week it fell in, and 100·ln(estimated max).
    struct Observation: Equatable, Sendable {
        let time: Double
        let week: Int
        let value: Double
    }

    /// The frequency lags, in weeks. The workout's own week is left out: more workouts that week mean more
    /// chances at a high top set, which would read as an effect of frequency.
    static let lags = 1...4
    static let minimumWorkouts = 30
    static let minimumWeeks = 26.0
    static let z95 = 1.96

    /// Day-to-day noise in a workout's max (percent), how hard the slope gets nudged (percent a week, per √week),
    /// and how many weeks the slope takes to pull halfway back to its target. Each fit picks the most likely.
    static let noiseGrid = [1.0, 2.0, 3.5, 6.0]
    static let nudgeGrid = [0.02, 0.06, 0.18]
    static let halfLifeGrid = [4.0, 12.0, 36.0]

    /// Percent a week the max is changing now, and its standard error.
    let rate: Double
    let rateError: Double
    /// Extra percent a week of target pace for training it one more time every week: b₁ + b₂ + b₃ + b₄.
    let effect: Double
    let effectError: Double
    let workouts: Int
    let weeks: Double
    let noise: Double
    let halfLife: Double

    var rateIsClear: Bool { abs(rate) > Self.z95 * rateError }
    /// The 95% range for the frequency effect leaves out zero.
    var effectIsClear: Bool { abs(effect) > Self.z95 * effectError }
    var effectRange: ClosedRange<Double> { (effect - Self.z95 * effectError)...(effect + Self.z95 * effectError) }
    var rateRange: ClosedRange<Double> { (rate - Self.z95 * rateError)...(rate + Self.z95 * rateError) }

    /// Fits the workouts. `timesPerWeek[w]` is times trained in calendar week `w`; `now` is today in weeks
    /// since the first workout, and `nowWeek` today's calendar week. Nil with too little history.
    init?(_ observations: [Observation], timesPerWeek: [Double], now: Double, nowWeek: Int) {
        let sorted = observations.sorted { $0.time < $1.time }
        guard sorted.count >= Self.minimumWorkouts, let first = sorted.first, let last = sorted.last,
              last.time - first.time >= Self.minimumWeeks else { return nil }
        var best: (likelihood: Double, fit: Filter, noise: Double, halfLife: Double)?
        for noise in Self.noiseGrid {
            for nudge in Self.nudgeGrid {
                for halfLife in Self.halfLifeGrid {
                    var filter = Filter(first: first.value, noise: noise, nudge: nudge, halfLife: halfLife)
                    for observation in sorted.dropFirst() {
                        filter.step(to: observation.time, lags: Self.lagged(timesPerWeek, week: observation.week))
                        filter.observe(observation.value)
                    }
                    if filter.likelihood > best?.likelihood ?? -.infinity {
                        best = (filter.likelihood, filter, noise, halfLife)
                    }
                }
            }
        }
        guard var filter = best?.fit, let noise = best?.noise, let halfLife = best?.halfLife else { return nil }
        filter.step(to: max(now, last.time), lags: Self.lagged(timesPerWeek, week: nowWeek))
        let effects = Filter.firstLag..<Filter.size
        rate = filter.state[Filter.slope]
        rateError = filter.covariance[Filter.slope * Filter.size + Filter.slope].squareRoot()
        effect = effects.reduce(0) { $0 + filter.state[$1] }
        effectError = effects.reduce(0) { sum, i in
            sum + effects.reduce(0) { $0 + filter.covariance[i * Filter.size + $1] }
        }.squareRoot()
        workouts = sorted.count
        weeks = last.time - first.time
        self.noise = noise
        self.halfLife = halfLife
    }

    static func lagged(_ timesPerWeek: [Double], week: Int) -> [Double] {
        lags.map { week - $0 >= 0 && week - $0 < timesPerWeek.count ? timesPerWeek[week - $0] : 0 }
    }

    /// The Kalman filter. State: level, slope, a, b₁…b₄. Matrices are flat, row-major.
    struct Filter: Equatable, Sendable {
        static let level = 0, slope = 1, base = 2, firstLag = 3
        static let size = firstLag + StrengthTrend.lags.count

        var state: [Double]
        var covariance: [Double]
        var time = 0.0
        var likelihood = 0.0
        let noise: Double
        let nudge: Double
        /// How fast the slope pulls back to target, per week.
        let pull: Double

        init(first: Double, noise: Double, nudge: Double, halfLife: Double) {
            let n = Self.size
            state = Array(repeating: 0, count: n)
            state[Self.level] = first
            // Wide starting guesses: level ±20%, slope and target pace ±1% a week, each b ±0.5% a week.
            let spread = [20.0, 1, 1] + Array(repeating: 0.5, count: n - Self.firstLag)
            covariance = Array(repeating: 0, count: n * n)
            for i in 0..<n { covariance[i * n + i] = spread[i] * spread[i] }
            self.noise = noise
            self.nudge = nudge
            pull = log(2) / halfLife
        }

        /// Moves the state forward from the last workout to `next`, `x` holding times trained at each lag.
        mutating func step(to next: Double, lags x: [Double]) {
            let gap = next - time
            time = next
            guard gap > 0 else { return }
            let n = Self.size
            let kept = exp(-pull * gap)          // share of the slope's gap from target left after `gap` weeks
            let drift = (1 - kept) / pull        // ∫ kept over the gap: how much of the old slope the level still gets
            // target = a + Σ bₖxₖ. slope' = kept·slope + (1 − kept)·target; level' = level + drift·slope + (gap − drift)·target.
            var f = Array(repeating: 0.0, count: n * n)
            for i in 0..<n { f[i * n + i] = 1 }
            let targetRow = [1.0] + x
            f[Self.level * n + Self.slope] = drift
            f[Self.slope * n + Self.slope] = kept
            for (j, coefficient) in targetRow.enumerated() {
                f[Self.level * n + Self.base + j] = gap - drift
                f[Self.slope * n + Self.base + j] = 1 - kept
                f[Self.level * n + Self.base + j] *= coefficient
                f[Self.slope * n + Self.base + j] *= coefficient
            }
            state = (0..<n).map { i in (0..<n).reduce(0) { $0 + f[i * n + $1] * state[$1] } }
            // P = F P Fᵀ + Q, with Q from random nudges to the slope over the gap.
            let fp = Self.multiply(f, covariance, n)
            var next = Self.multiply(fp, Self.transpose(f, n), n)
            let q = nudge * nudge
            next[Self.level * n + Self.level] += q * gap * gap * gap / 3
            next[Self.level * n + Self.slope] += q * gap * gap / 2
            next[Self.slope * n + Self.level] += q * gap * gap / 2
            next[Self.slope * n + Self.slope] += q * gap
            covariance = next
        }

        /// Folds in one workout's 100·ln(max).
        mutating func observe(_ value: Double) {
            let n = Self.size
            let surprise = value - state[Self.level]
            let spread = covariance[Self.level * n + Self.level] + noise * noise
            likelihood -= 0.5 * (log(2 * .pi * spread) + surprise * surprise / spread)
            let gain = (0..<n).map { covariance[$0 * n + Self.level] / spread }
            let row = (0..<n).map { covariance[Self.level * n + $0] }
            for i in 0..<n {
                state[i] += gain[i] * surprise
                for j in 0..<n { covariance[i * n + j] -= gain[i] * row[j] }
            }
        }

        private static func multiply(_ a: [Double], _ b: [Double], _ n: Int) -> [Double] {
            var result = Array(repeating: 0.0, count: n * n)
            for i in 0..<n {
                for k in 0..<n where a[i * n + k] != 0 {
                    let value = a[i * n + k]
                    for j in 0..<n { result[i * n + j] += value * b[k * n + j] }
                }
            }
            return result
        }

        private static func transpose(_ a: [Double], _ n: Int) -> [Double] {
            (0..<n * n).map { a[($0 % n) * n + $0 / n] }
        }
    }
}
