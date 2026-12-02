import Foundation
import Testing
@testable import PowerJack

@MainActor
struct WorkoutHeartRateTests {
    @Test func rollingAverageAndExpiry() async throws {
        let rate = WorkoutHeartRate()
        defer { rate.clear() }
        let now = Date.now
        let older = HeartRateSample(id: UUID(), date: now.addingTimeInterval(-9), bpm: 100)
        let newest = HeartRateSample(id: UUID(), date: now.addingTimeInterval(-6.5), bpm: 120)
        let stale = HeartRateSample(id: UUID(), date: now.addingTimeInterval(-10), bpm: 180)
        rate.receive([newest, older, older, stale])
        try await Task.sleep(for: .milliseconds(100))
        #expect(rate.bpm == 110)
        try await Task.sleep(for: .seconds(2))
        #expect(rate.bpm == 120)
        try await Task.sleep(for: .seconds(1.6))
        #expect(rate.bpm == nil)
        // A dropout keeps the heart rate's place until the session clears it.
        #expect(rate.hasReading)
        rate.receive([stale])
        await Task.yield()
        #expect(rate.bpm == nil)
    }

    @Test func ignoresFutureAndInvalidReadings() async {
        let rate = WorkoutHeartRate()
        defer { rate.clear() }
        let now = Date.now
        rate.receive([
            HeartRateSample(id: UUID(), date: now.addingTimeInterval(30), bpm: 120),
            HeartRateSample(id: UUID(), date: now, bpm: 0),
            HeartRateSample(id: UUID(), date: now, bpm: .nan),
        ])
        await Task.yield()
        #expect(rate.bpm == nil)
    }

    @Test func clearDropsTheReadingAtOnce() async throws {
        let rate = WorkoutHeartRate()
        rate.receive([HeartRateSample(id: UUID(), date: .now, bpm: 130)])
        try await Task.sleep(for: .milliseconds(100))
        #expect(rate.bpm == 130)
        rate.clear()
        #expect(rate.bpm == nil)
        #expect(!rate.hasReading)
        // A new reading after a clear shows again.
        rate.receive([HeartRateSample(id: UUID(), date: .now, bpm: 90)])
        try await Task.sleep(for: .milliseconds(100))
        #expect(rate.bpm == 90)
        rate.clear()
    }
}
