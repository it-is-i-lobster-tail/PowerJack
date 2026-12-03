//
//  WorkoutMirroring.swift
//  PowerJack
//
//  Starting a workout on the iPhone opens it on the watch too (`openOnWatch`).
//  While a workout is open on the watch, it runs a strength training session that HealthKit
//  mirrors to the iPhone. That keeps the watch app on screen and gives both devices a fast,
//  direct channel without polling: the watch sends its changes, the iPhone answers with its
//  program. With Save to Apple Health on, the watch saves the finished workout, with the heart
//  rate and energy it measured (see `HealthAccess`). Without Health permission, `DeviceLink` does the job.
//

import Foundation
import HealthKit
import OSLog

@MainActor
final class WorkoutMirroring: NSObject {
    static let shared = WorkoutMirroring()

    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    var workoutIsPaused: (() -> Bool)?

    /// Whether a change resumed the workout, so the watch's session should start. Logging a set on
    /// a paused workout resumes it, on either device, as Resume Workout does.
    static func resumes(wasPaused: Bool, workout: Workout?) -> Bool {
        guard let workout else { return false }
        return wasPaused && workout.status == .active && !workout.isPaused
    }

    static var configuration: HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        return configuration
    }

    #if os(watchOS)
    private var heartRateQuery: Task<Void, Never>?
    /// Collects the workout for Health while Save to Apple Health is on.
    private var builder: HKLiveWorkoutBuilder?

    /// Takes the program the iPhone sent back. Set by `WatchSync`.
    var onData: ((Data) -> Void)?
    /// Called once the session reaches the iPhone. Set by `WatchSync`.
    var onMirroring: (() -> Void)?

    private var pendingStart: UUID?

    /// Whether the session runs and reaches the iPhone.
    private(set) var isMirroring = false

    /// Starts the session for the workout on screen, or picks up the one running before the app relaunched.
    func begin() async {
        // A session the iPhone just ended, by Pause Workout or closing PowerJack, may not have said so yet.
        if let session, session.state == .ended { ended(session) }
        guard HKHealthStore.isHealthDataAvailable(), workoutIsPaused?() != true,
              session == nil, pendingStart == nil else { return }
        let startID = UUID()
        pendingStart = startID
        defer { if pendingStart == startID { pendingStart = nil } }
        do {
            try await HealthAccess.request(healthStore)
            if let recovered = try await healthStore.recoverActiveWorkoutSession() {
                guard pendingStart == startID, workoutIsPaused?() != true else {
                    if workoutIsPaused?() == true { recovered.end() }
                    return
                }
                adopt(recovered)
                // A builder that was collecting before the app relaunched carries on.
                let builder = recovered.associatedWorkoutBuilder()
                if builder.startDate != nil { self.builder = builder }
                return
            }
            guard pendingStart == startID, workoutIsPaused?() != true else { return }
            guard healthStore.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else { return }
            let session = try HKWorkoutSession(healthStore: healthStore, configuration: Self.configuration)
            adopt(session)
            session.startActivity(with: .now)
            if HealthAccess.savesWorkouts { await collect(session) }
            try await session.startMirroringToCompanionDevice()
            guard self.session === session else { return }
            isMirroring = true
            TraceLog.record(.watch, "Workout session mirrored to the iPhone")
            onMirroring?()
        } catch {
            // Health permission declined, or no iPhone to mirror to: the link still works without it.
            Logger.sync.info("Workout session not mirrored: \(error.localizedDescription)")
            TraceLog.record(.watch, "Workout session not mirrored: \(TraceLog.describe(error))")
        }
    }

    /// Ends the session. A `finished` workout is saved to Health; a skipped or paused one isn't.
    func end(finished: Bool = false) {
        pendingStart = nil
        heartRateQuery?.cancel()
        WorkoutHeartRate.shared.clear()
        session?.end()
        session = nil
        isMirroring = false
        closeBuilder(saving: finished)
    }

    /// Starts collecting heart rate and energy for Health.
    private func collect(_ session: HKWorkoutSession) async {
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: Self.configuration)
        do {
            try await builder.beginCollection(at: .now)
        } catch {
            Logger.sync.info("Workout not collected for Health: \(error.localizedDescription)")
            return
        }
        // The workout ended while collection started.
        guard self.session === session else {
            await HealthAccess.close(builder, saving: false)
            return
        }
        self.builder = builder
    }

    private func closeBuilder(saving: Bool) {
        guard let builder else { return }
        self.builder = nil
        let saves = saving && HealthAccess.savesWorkouts
        Task { await HealthAccess.close(builder, saving: saves) }
    }

    private func adopt(_ session: HKWorkoutSession) {
        session.delegate = self
        self.session = session
        isMirroring = session.state == .running
        heartRateQuery?.cancel()
        WorkoutHeartRate.shared.clear()
        let start = max(session.startDate ?? .now, Date.now.addingTimeInterval(-10))
        let predicate = HKQuery.predicateForSamples(withStart: start, end: nil, options: .strictStartDate)
        let query = HKAnchoredObjectQueryDescriptor(predicates: [
            .quantitySample(type: HKQuantityType(.heartRate), predicate: predicate)
        ], anchor: nil)
        heartRateQuery = Task {
            do {
                for try await update in query.results(for: healthStore) {
                    guard !Task.isCancelled, self.session === session else { return }
                    let unit = HKUnit.count().unitDivided(by: .minute())
                    let cutoff = Date.now.addingTimeInterval(-10)
                    let samples = update.addedSamples.filter { $0.endDate > cutoff }.map {
                        HeartRateSample(id: $0.uuid, date: $0.endDate, bpm: $0.quantity.doubleValue(for: unit))
                    }
                    guard !samples.isEmpty else { continue }
                    WorkoutHeartRate.shared.receive(samples)
                    if let data = try? JSONEncoder().encode(HeartRatePacket(heartRateSamples: samples)) {
                        _ = await send(data)
                    }
                }
            } catch {
                Logger.sync.debug("Heart rate collection stopped")
            }
        }
    }
    #else
    /// Applies the watch's changes and answers with the program. Set by `PhoneSync`.
    var onData: ((Data) -> Data?)?

    /// The system starts the iPhone app in the background when the watch mirrors a session to it,
    /// so this is set as the app launches.
    func start() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        healthStore.workoutSessionMirroringStartHandler = { session in
            Task { @MainActor in WorkoutMirroring.shared.adopt(session) }
        }
    }

    private func adopt(_ session: HKWorkoutSession) {
        session.delegate = self
        WorkoutHeartRate.shared.clear()
        self.session = session
        PhoneHeartRate.shared.watchIsMirroring(true)
        TraceLog.record(.watch, "The watch's workout session mirrored here")
        // The watch can finish mirroring after Pause Workout was tapped, or before the set that
        // resumed the workout there reaches here. Give that set time to arrive before ending it.
        guard workoutIsPaused?() == true else { return }
        Task {
            try? await Task.sleep(for: PhoneHeartRate.window)
            guard self.session === session, workoutIsPaused?() == true else { return }
            endWatchWorkout()
        }
    }

    /// Ends the watch's workout session, as when the workout finishes there: Health stops showing
    /// a workout running, and the watch lets go of its screen. Pause Workout and closing PowerJack
    /// do this. The link carries on over `DeviceLink`, and `openOnWatch` starts a new session.
    func endWatchWorkout() {
        // Every caller stops the workout here, so the iPhone's own heart rate stops too.
        PhoneHeartRate.shared.stop()
        guard let session else { return }
        TraceLog.record(.watch, "Ended the watch's workout session")
        WorkoutHeartRate.shared.clear()
        session.end()
        self.session = nil
        PhoneHeartRate.shared.watchIsMirroring(false)
    }

    /// Opens PowerJack on the watch, like starting a workout in Apple's Workout app. The watch
    /// starts its session, which mirrors back here, and opens the workout once it has it.
    func openOnWatch() {
        guard HKHealthStore.isHealthDataAvailable(), session == nil else { return }
        Task {
            do {
                try await healthStore.startWatchApp(toHandle: Self.configuration)
            } catch {
                // No watch, or no watch app: the iPhone runs the workout, and measures heart rate, on its own.
                PhoneHeartRate.shared.watchIsUnavailable()
                Logger.sync.info("Could not open the watch app: \(error.localizedDescription)")
                TraceLog.record(.watch, "Could not open the watch app: \(TraceLog.describe(error))")
            }
        }
    }
    #endif

    /// Sends `data` over the mirrored session. Returns false when there's none, so the caller uses `DeviceLink`.
    func send(_ data: Data) async -> Bool {
        guard let session else { return false }
        do {
            try await session.sendToRemoteWorkoutSession(data: data)
            return true
        } catch {
            Logger.sync.debug("Could not send over the workout session: \(error.localizedDescription)")
            TraceLog.record(.watch, "Could not send over the workout session: \(TraceLog.describe(error))")
            return false
        }
    }

    private func received(_ data: Data) async {
        #if os(watchOS)
        onData?(data)
        #else
        if let packet = try? JSONDecoder().decode(HeartRatePacket.self, from: data) {
            WorkoutHeartRate.shared.receive(packet.heartRateSamples)
            return
        }
        if let answer = onData?(data) {
            _ = await send(answer)
        }
        #endif
    }

    private func ended(_ ended: HKWorkoutSession) {
        guard ended === session else { return }
        session = nil
        WorkoutHeartRate.shared.clear()
        #if os(watchOS)
        heartRateQuery?.cancel()
        isMirroring = false
        // The iPhone paused the workout, or PowerJack closed there: nothing goes to Health.
        closeBuilder(saving: false)
        #else
        PhoneHeartRate.shared.watchIsMirroring(false)
        #endif
    }
}

extension WorkoutMirroring: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended else { return }
        Task { @MainActor in self.ended(workoutSession) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let failure = error.localizedDescription
        let traced = TraceLog.describe(error)
        Task { @MainActor in
            self.ended(workoutSession)
            Logger.sync.error("Workout session failed: \(failure)")
            TraceLog.record(.watch, "Workout session failed: \(traced)")
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        Task { @MainActor in
            guard self.session === workoutSession else { return }
            for item in data {
                await self.received(item)
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didDisconnectFromRemoteDeviceWithError error: Error?) {
        let traced = error.map(TraceLog.describe) ?? "no error"
        Task { @MainActor in
            TraceLog.record(.watch, "Mirrored workout session disconnected: \(traced)")
            #if os(watchOS)
            self.isMirroring = false
            #else
            self.ended(workoutSession)
            #endif
        }
    }
}
