import Testing
@testable import PowerJack

@MainActor
struct DistributedLagTests {
    /// A small seeded generator so every run sees the same "random" weeks.
    private struct Seeded {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(1 << 53)
        }
        /// Roughly normal, mean 0, standard deviation 1.
        mutating func normal() -> Double { (0..<12).reduce(0) { sum, _ in sum + next() } - 6 }
    }

    /// Times trained each week: 0 to 3.
    private func frequencies(_ weeks: Int, seed: UInt64) -> [Double] {
        var random = Seeded(state: seed)
        return (0..<weeks).map { _ in Double(Int(random.next() * 4)) }
    }

    @Test func recoversExactLags() throws {
        let x = frequencies(120, seed: 1)
        let y: [Double?] = x.indices.map { t in
            t < 2 ? nil : 0.2 + 0.3 * x[t - 1] + 0.1 * x[t - 2]
        }
        let fit = try #require(DistributedLag(y: y, x: x, lags: 1...4))
        #expect(abs(fit.beta(1) - 0.3) < 1e-9)
        #expect(abs(fit.beta(2) - 0.1) < 1e-9)
        #expect(abs(fit.beta(3)) < 1e-9 && abs(fit.beta(4)) < 1e-9)
        #expect(abs(fit.longRun - 0.4) < 1e-9)
    }

    @Test func findsARealEffectInNoise() throws {
        let x = frequencies(300, seed: 2)
        var noise = Seeded(state: 3)
        let y: [Double?] = x.indices.map { t in
            t < 2 ? nil : 0.1 + 0.15 * x[t - 1] + 0.1 * x[t - 2] + 0.5 * noise.normal()
        }
        let fit = try #require(DistributedLag(y: y, x: x, lags: 1...4))
        #expect(abs(fit.longRun - 0.25) < fit.longRunMargin)
        #expect(fit.longRun - fit.longRunMargin > 0)
    }

    @Test func noEffectStaysUnclear() throws {
        let x = frequencies(150, seed: 4)
        var noise = Seeded(state: 5)
        let y: [Double?] = x.indices.map { _ in 0.2 + noise.normal() }
        let fit = try #require(DistributedLag(y: y, x: x, lags: 1...4))
        #expect(abs(fit.longRun) < fit.longRunMargin)
    }

    @Test func skipsMissingWeeksAndCountsRows() throws {
        let x = frequencies(80, seed: 6)
        let y: [Double?] = x.indices.map { t in t.isMultiple(of: 3) ? nil : 0.5 * x[max(t - 1, 0)] }
        let fit = try #require(DistributedLag(y: y, x: x, lags: 1...4))
        #expect(fit.rows == (4..<80).filter { !$0.isMultiple(of: 3) }.count)
        #expect(abs(fit.beta(1) - 0.5) < 1e-9)
    }

    @Test func needsEnoughWeeksAndVariety() {
        let x = frequencies(20, seed: 7)
        #expect(DistributedLag(y: x.map { $0 }, x: x, lags: 1...4) == nil)
        let flat = Array(repeating: 2.0, count: 100)
        #expect(DistributedLag(y: flat.map { $0 }, x: flat, lags: 1...4) == nil)
    }

    @Test func predictsTheFittedRate() throws {
        let x = frequencies(120, seed: 8)
        let y: [Double?] = x.indices.map { t in t < 1 ? nil : 0.2 + 0.3 * x[t - 1] }
        let fit = try #require(DistributedLag(y: y, x: x, lags: 1...4))
        let now = try #require(fit.predicted(week: 119, x: x))
        #expect(abs(now.value - (0.2 + 0.3 * x[118])) < 1e-9)
    }
}
