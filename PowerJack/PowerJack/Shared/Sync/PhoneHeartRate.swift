//
//  PhoneHeartRate.swift
//  PowerJack
//
//  Live heart rate on the iPhone when no watch workout is running. The watch comes first: its
//  mirrored session sends readings (see `WorkoutMirroring`). Without it, the iPhone runs its own
//  strength training session, which reads heart rate from AirPods Pro 3 or Powerbeats Pro 2.
//  While that gives nothing, recent heart rate samples any source writes to Health, such as a
//  chest strap's app, fill in. With Save to Apple Health on, a workout finished on the iPhone
//  that no watch joined is saved to Health from the iPhone's session (see `HealthAccess`).
//

import Foundation
import HealthKit
import OSLog

/// Which heart rate sources run, from what the iPhone knows right now.
struct HeartRateSources: Equatable {
    var workoutIsRunning = false
    var watchIsMirroring = false
    /// The first seconds of a workout, while a watch may still start its session and mirror it here.
    var isWaitingForWatch = false
    var phoneHasFreshReading = false

    /// The iPhone's own workout session, for AirPods and other headphones that measure heart rate.
    var runsPhoneSession: Bool {
        workoutIsRunning && !watchIsMirroring && !isWaitingForWatch
    }

    /// Samples from any source in Health, while the iPhone's session has no reading of its own.
    var readsHealthSamples: Bool {
        runsPhoneSession && !phoneHasFreshReading
    }
}

extension Workout {
    /// Whether the workout is underway on its lifts, so heart rate shows: not paused, and not on a cardio step in Wind Run.
    var measuresHeartRate: Bool {
        status == .active && !isPaused && !isOnCardioStep
    }
}

@MainActor
final class PhoneHeartRate: NSObject {
    static let shared = PhoneHeartRate()

    /// How long a reading counts as live, and how long a watch gets to mirror its session.
    static let window: Duration = .seconds(10)

    private let healthStore = HKHealthStore()
    private(set) var sources = HeartRateSources() {
        didSet { if sources != oldValue { apply() } }
    }

    private var hasAskedForHealth = false
    private var askingForHealth: Task<Void, Never>?
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var isStartingSession = false
    /// Set when the session can't start or fails, so it isn't retried until the workout starts again.
    private var sessionIsUnavailable = false
    private var lastReading: Date?
    /// Set once a watch session mirrors here while the workout runs: the watch then saves it to Health.
    private var watchJoined = false
    private var watchWait: Task<Void, Never>?
    private var freshness: Task<Void, Never>?
    private var samplesQuery: Task<Void, Never>?

    /// Starts or stops heart rate to follow the active program's workout.
    func follow(_ workout: Workout?) {
        guard HealthAccess.isAvailable else { return }
        let isRunning = workout?.measuresHeartRate == true
        guard isRunning != sources.workoutIsRunning else { return }
        if isRunning {
            watchJoined = sources.watchIsMirroring
            let waitsForWatch = DeviceLink.shared.hasWatchApp && !sources.watchIsMirroring
            sources = HeartRateSources(workoutIsRunning: true, watchIsMirroring: sources.watchIsMirroring,
                                       isWaitingForWatch: waitsForWatch)
            if waitsForWatch {
                watchWait = Task {
                    try? await Task.sleep(for: Self.window)
                    guard !Task.isCancelled else { return }
                    sources.isWaitingForWatch = false
                }
            }
        } else {
            stop()
        }
    }

    /// The watch couldn't open PowerJack, so the iPhone measures heart rate without waiting.
    func watchIsUnavailable() {
        watchWait?.cancel()
        sources.isWaitingForWatch = false
    }

    /// A watch session mirrored here, or ended. The watch's readings come first.
    func watchIsMirroring(_ isMirroring: Bool) {
        if isMirroring {
            watchWait?.cancel()
            watchJoined = true
        }
        var sources = sources
        sources.isWaitingForWatch = false
        sources.watchIsMirroring = isMirroring
        sources.phoneHasFreshReading = false
        self.sources = sources
    }

    /// The workout was finished on the iPhone. Without a watch, the iPhone's session goes to Health.
    func finish() {
        endSession(saving: !watchJoined && HealthAccess.savesWorkouts)
        stop()
    }

    /// Stops measuring: the workout was paused, finished or left for Wind Run, or PowerJack is closing.
    func stop() {
        watchWait?.cancel()
        sessionIsUnavailable = false
        let watchIsMirroring = sources.watchIsMirroring
        sources = HeartRateSources(watchIsMirroring: watchIsMirroring)
        if !watchIsMirroring { WorkoutHeartRate.shared.clear() }
    }

    private func apply() {
        guard hasAskedForHealth || !sources.runsPhoneSession else {
            askForHealth()
            return
        }
        if sources.runsPhoneSession { startSession() } else { endSession() }
        if sources.readsHealthSamples { readHealthSamples() } else { stopReadingHealthSamples() }
    }

    /// Asks once, the first time the iPhone measures heart rate itself, in case Start Workout didn't (it was started on the watch).
    private func askForHealth() {
        guard askingForHealth == nil else { return }
        askingForHealth = Task {
            do {
                try await HealthAccess.request(healthStore)
            } catch {
                Logger.sync.info("Health permission not asked: \(error.localizedDescription)")
            }
            hasAskedForHealth = true
            askingForHealth = nil
            apply()
        }
    }

    // MARK: The iPhone's workout session

    private func startSession() {
        guard session == nil, !isStartingSession, !sessionIsUnavailable else { return }
        guard healthStore.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else {
            sessionIsUnavailable = true
            return
        }
        isStartingSession = true
        Task {
            defer { isStartingSession = false }
            do {
                let session = try HKWorkoutSession(healthStore: healthStore, configuration: WorkoutMirroring.configuration)
                let builder = session.associatedWorkoutBuilder()
                builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore,
                                                             workoutConfiguration: WorkoutMirroring.configuration)
                session.delegate = self
                builder.delegate = self
                self.session = session
                self.builder = builder
                session.startActivity(with: .now)
                try await builder.beginCollection(at: .now)
                TraceLog.record(.watch, "Started the iPhone's workout session for heart rate")
                // The workout stopped, or a watch mirrored in, while the session started.
                if !sources.runsPhoneSession { endSession() }
            } catch {
                sessionIsUnavailable = true
                endSession()
                sources.phoneHasFreshReading = false
                Logger.sync.info("iPhone workout session not started: \(error.localizedDescription)")
                TraceLog.record(.watch, "iPhone workout session not started: \(TraceLog.describe(error))")
            }
        }
    }

    /// Leaves `sources` alone, since `apply()` calls it.
    private func endSession(saving: Bool = false) {
        freshness?.cancel()
        guard let session, let builder else { return }
        self.session = nil
        self.builder = nil
        lastReading = nil
        session.end()
        TraceLog.record(.watch, "Ended the iPhone's workout session")
        Task { await HealthAccess.close(builder, saving: saving) }
    }

    private func received(bpm: Double, at date: Date, from builder: HKLiveWorkoutBuilder) {
        guard builder === self.builder, date != lastReading else { return }
        lastReading = date
        WorkoutHeartRate.shared.receive([HeartRateSample(id: UUID(), date: date, bpm: bpm)])
        sources.phoneHasFreshReading = true
        freshness?.cancel()
        freshness = Task {
            try? await Task.sleep(for: Self.window)
            guard !Task.isCancelled else { return }
            sources.phoneHasFreshReading = false
        }
    }

    private func sessionEnded(_ ended: HKWorkoutSession, failed: Bool) {
        guard ended === session else { return }
        if failed { sessionIsUnavailable = true }
        endSession()
        // Samples in Health fill in while the workout carries on.
        sources.phoneHasFreshReading = false
    }

    // MARK: Samples from any source in Health

    private func readHealthSamples() {
        guard samplesQuery == nil else { return }
        let start = Date.now.addingTimeInterval(-10)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: nil, options: .strictEndDate)
        let query = HKAnchoredObjectQueryDescriptor(predicates: [
            .quantitySample(type: HKQuantityType(.heartRate), predicate: predicate)
        ], anchor: nil)
        samplesQuery = Task {
            do {
                for try await update in query.results(for: healthStore) {
                    guard !Task.isCancelled else { return }
                    let unit = HKUnit.count().unitDivided(by: .minute())
                    WorkoutHeartRate.shared.receive(update.addedSamples.map {
                        HeartRateSample(id: $0.uuid, date: $0.endDate, bpm: $0.quantity.doubleValue(for: unit))
                    })
                }
            } catch {
                Logger.sync.debug("Health heart rate samples stopped: \(error.localizedDescription)")
            }
        }
    }

    private func stopReadingHealthSamples() {
        samplesQuery?.cancel()
        samplesQuery = nil
    }
}

extension PhoneHeartRate: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended else { return }
        Task { @MainActor in self.sessionEnded(workoutSession, failed: false) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let traced = TraceLog.describe(error)
        Task { @MainActor in
            TraceLog.record(.watch, "iPhone workout session failed: \(traced)")
            self.sessionEnded(workoutSession, failed: true)
        }
    }
}

extension PhoneHeartRate: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let heartRate = HKQuantityType(.heartRate)
        guard collectedTypes.contains(heartRate),
              let statistics = workoutBuilder.statistics(for: heartRate),
              let quantity = statistics.mostRecentQuantity(),
              let date = statistics.mostRecentQuantityDateInterval()?.end else { return }
        let bpm = quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        Task { @MainActor in self.received(bpm: bpm, at: date, from: workoutBuilder) }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
