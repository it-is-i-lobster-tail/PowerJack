import Foundation

/// A finite distributed lag regression on a weekly series:
///
///     y(t) = a + b·years(t) + Σ β(s)·x(t − s) + u(t),   s in `lags`
///
/// fitted by ordinary least squares. Neighbouring weeks are correlated, so the standard errors are
/// Newey–West (heteroskedasticity and autocorrelation consistent) rather than the plain OLS ones.
struct DistributedLag {
    /// Weeks a year, for the time trend.
    static let weeksPerYear = 52.0
    /// z for a two-sided 95% interval.
    static let z95 = 1.96

    let lags: ClosedRange<Int>
    /// a, b, then β for each lag in order.
    let coefficients: [Double]
    /// Newey–West covariance of the coefficients.
    let covariance: [[Double]]
    /// Weeks used in the fit.
    let rows: Int

    /// The β for one lag.
    func beta(_ lag: Int) -> Double { coefficients[2 + lag - lags.lowerBound] }

    /// The long-run multiplier: Σβ, how much y moves when x stays 1 higher across every lag.
    var longRun: Double { coefficients[2...].reduce(0, +) }

    /// Half the 95% interval around `longRun`.
    var longRunMargin: Double {
        let indexes = 2..<coefficients.count
        let variance = indexes.reduce(0) { sum, i in sum + indexes.reduce(0) { $0 + covariance[i][$1] } }
        return Self.z95 * variance.squareRoot()
    }

    /// The fitted y in week `t` of the series and half its 95% interval.
    func predicted(week t: Int, x: [Double]) -> (value: Double, margin: Double)? {
        guard let row = Self.row(t, x: x, lags: lags) else { return nil }
        let value = zip(row, coefficients).reduce(0) { $0 + $1.0 * $1.1 }
        var variance = 0.0
        for i in row.indices { for j in row.indices { variance += row[i] * covariance[i][j] * row[j] } }
        return (value, Self.z95 * max(variance, 0).squareRoot())
    }

    /// Fits y against x's lags. `y` and `x` are one value a week; a nil y is a week with nothing to explain.
    /// Nil with too few weeks for the number of coefficients or when the weeks can't tell them apart.
    init?(y: [Double?], x: [Double], lags: ClosedRange<Int>, minimumRows: Int = 26) {
        precondition(y.count == x.count && lags.lowerBound >= 0)
        var weeks: [Int] = []
        var design: [[Double]] = []
        var outcome: [Double] = []
        for t in y.indices {
            guard let value = y[t], let row = Self.row(t, x: x, lags: lags) else { continue }
            weeks.append(t)
            design.append(row)
            outcome.append(value)
        }
        let n = design.count
        let k = 2 + lags.count
        guard n >= max(minimumRows, k + 5) else { return nil }

        // OLS: β = (X'X)⁻¹ X'y.
        var xtx = Array(repeating: Array(repeating: 0.0, count: k), count: k)
        var xty = Array(repeating: 0.0, count: k)
        for (row, value) in zip(design, outcome) {
            for i in 0..<k {
                xty[i] += row[i] * value
                for j in 0..<k { xtx[i][j] += row[i] * row[j] }
            }
        }
        guard let inverse = Self.inverse(xtx) else { return nil }
        let beta = (0..<k).map { i in (0..<k).reduce(0) { $0 + inverse[i][$1] * xty[$1] } }
        let residuals = zip(design, outcome).map { row, value in value - zip(row, beta).reduce(0) { $0 + $1.0 * $1.1 } }

        // Newey–West: S = Σ u²zz' + Σ_l w_l Σ u_t u_{t−l} (z_t z_{t−l}' + z_{t−l} z_t'), Bartlett weights.
        let bandwidth = max(1, Int(4 * pow(Double(n) / 100, 2.0 / 9)))
        let index = Dictionary(uniqueKeysWithValues: weeks.enumerated().map { ($1, $0) })
        var s = Array(repeating: Array(repeating: 0.0, count: k), count: k)
        for a in 0..<n {
            let ua = residuals[a], za = design[a]
            for i in 0..<k { for j in 0..<k { s[i][j] += ua * ua * za[i] * za[j] } }
            for lag in 1...bandwidth {
                guard let b = index[weeks[a] - lag] else { continue }
                let weight = 1 - Double(lag) / Double(bandwidth + 1)
                let ub = residuals[b], zb = design[b]
                for i in 0..<k {
                    for j in 0..<k { s[i][j] += weight * ua * ub * (za[i] * zb[j] + zb[i] * za[j]) }
                }
            }
        }
        // V = (X'X)⁻¹ S (X'X)⁻¹, scaled by n / (n − k) for the coefficients spent.
        let scale = Double(n) / Double(n - k)
        let middle = Self.multiply(inverse, s)
        covariance = Self.multiply(middle, inverse).map { $0.map { $0 * scale } }
        coefficients = beta
        rows = n
        self.lags = lags
    }

    /// 1, years since the series began, then x at each lag. Nil before the longest lag has history.
    private static func row(_ t: Int, x: [Double], lags: ClosedRange<Int>) -> [Double]? {
        guard t - lags.upperBound >= 0, t - lags.lowerBound < x.count else { return nil }
        return [1, Double(t) / weeksPerYear] + lags.map { x[t - $0] }
    }

    private static func multiply(_ a: [[Double]], _ b: [[Double]]) -> [[Double]] {
        a.map { row in b[0].indices.map { j in row.indices.reduce(0) { $0 + row[$1] * b[$1][j] } } }
    }

    /// Gauss–Jordan with partial pivoting. Nil when the matrix is singular.
    private static func inverse(_ matrix: [[Double]]) -> [[Double]]? {
        let n = matrix.count
        var a = matrix
        var result = (0..<n).map { i in (0..<n).map { $0 == i ? 1.0 : 0.0 } }
        let scale = matrix.flatMap { $0 }.map(abs).max() ?? 0
        guard scale > 0 else { return nil }
        for column in 0..<n {
            guard let pivot = (column..<n).max(by: { abs(a[$0][column]) < abs(a[$1][column]) }),
                  abs(a[pivot][column]) > 1e-10 * scale else { return nil }
            a.swapAt(column, pivot)
            result.swapAt(column, pivot)
            let divisor = a[column][column]
            a[column] = a[column].map { $0 / divisor }
            result[column] = result[column].map { $0 / divisor }
            for other in 0..<n where other != column {
                let factor = a[other][column]
                guard factor != 0 else { continue }
                a[other] = zip(a[other], a[column]).map { $0 - factor * $1 }
                result[other] = zip(result[other], result[column]).map { $0 - factor * $1 }
            }
        }
        return result
    }
}
