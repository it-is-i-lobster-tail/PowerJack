//
//  AgeGate.swift
//  PowerJack
//
//  PowerJack is for adults. Where the law requires it, iOS's Declared Age Range says whether the
//  lifter is 18 or older, and the screens stay covered until it says yes. A yes is kept on this
//  device only, so the question is asked once. The gate never touches the training data or iCloud
//  sync, which load as usual.
//

import DeclaredAgeRange
import Foundation
import OSLog
import Synchronization

/// What iOS said about the lifter's age when asked.
enum AgeCheck: Equatable {
    case adult
    case minor
    case declined
    /// No answer, for example with no Apple Account signed in or after a request error.
    case unavailable
}

/// Whether the law where the lifter is requires asking their age.
nonisolated enum AgeRequirement: Equatable, Sendable {
    /// A check threw or took too long. Treated as not required, and checked again next launch.
    case unknown
    case notEligible
    case eligible(requiresAgeRange: Bool)
}

/// Asks iOS. Tests answer with a fake instead.
protocol AgeChecking {
    func requirement() async -> AgeRequirement
    func ask(minimumAge: Int) async -> AgeCheck
}

enum AgeGateState: Equatable {
    case allowed
    case blocked(AgeBlockReason)
}

enum AgeBlockReason: Equatable {
    case underage
    case declined
    case unavailable

    /// Asking again can only change a missing answer.
    var canTryAgain: Bool { self != .underage }
}

/// The rules, kept apart from the system so they can be tested.
enum AgeGateDecision {
    static let minimumAge = 18

    /// Whether PowerJack stays covered when the law requires an answer and iOS can't give one.
    static let blocksWhenUnavailable = true

    static func mustAsk(_ requirement: AgeRequirement) -> Bool {
        switch requirement {
        case .unknown, .notEligible: false
        case .eligible(let requiresAgeRange): requiresAgeRange
        }
    }

    static func state(for check: AgeCheck) -> AgeGateState {
        switch check {
        case .adult: .allowed
        case .minor: .blocked(.underage)
        case .declined: .blocked(.declined)
        case .unavailable: blocksWhenUnavailable ? .blocked(.unavailable) : .allowed
        }
    }
}

@Observable
final class AgeGate {
    /// Device-only: outside `SettingsSync.keyPrefix`, so it never goes to the watch.
    static let passedKey = "ageGate.passed"

    /// The app shows while the requirement is checked; only an answer that must block covers it.
    private(set) var state = AgeGateState.allowed
    /// Nil when the answer is fixed for this launch, so nothing is remembered.
    @ObservationIgnored private let defaults: UserDefaults?

    init(defaults: UserDefaults?) {
        self.defaults = defaults
    }

    /// Someone who already passed is never asked again, so a later error can't lock them out.
    func check(with checker: AgeChecking) async {
        guard defaults?.bool(forKey: Self.passedKey) != true else { return }
        // Try Again skips this: the lifter is only blocked where the law requires asking.
        if state == .allowed {
            let requirement = await checker.requirement()
            Logger.ui.info("Age requirement: \(String(describing: requirement), privacy: .public)")
            guard AgeGateDecision.mustAsk(requirement) else { return }
        }
        let answer = await checker.ask(minimumAge: AgeGateDecision.minimumAge)
        state = AgeGateDecision.state(for: answer)
        if answer == .adult { defaults?.set(true, forKey: Self.passedKey) }
        Logger.ui.info("Age check: \(String(describing: answer), privacy: .public)")
    }
}

extension AgeRequirement {
    /// Reads the requirement off the main actor. A check that throws or takes longer than `timeout`
    /// gives `.unknown`, which never blocks.
    @concurrent
    static func read(
        timeout: Duration = .seconds(5),
        eligible: @escaping @Sendable () async throws -> Bool,
        requiredFeatures: @escaping @Sendable () async throws -> Set<AgeRangeService.RegulatoryFeature>
    ) async -> AgeRequirement {
        await firstOf(timeout: timeout, fallback: .unknown) {
            do {
                guard try await eligible() else { return .notEligible }
                let features = try await requiredFeatures()
                return .eligible(requiresAgeRange: features.contains(.declaredAgeRangeRequired))
            } catch {
                return .unknown
            }
        }
    }
}

/// The result of `work`, or `fallback` once `timeout` passes first. A hung `work` is left behind.
nonisolated func firstOf<T: Sendable>(
    timeout: Duration, fallback: T, _ work: @escaping @Sendable () async -> T
) async -> T {
    await withCheckedContinuation { continuation in
        let once = ResumeOnce(continuation)
        Task { once.resume(await work()) }
        Task {
            try? await Task.sleep(for: timeout)
            once.resume(fallback)
        }
    }
}

private nonisolated final class ResumeOnce<T: Sendable>: Sendable {
    private let continuation: Mutex<CheckedContinuation<T, Never>?>

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = Mutex(continuation)
    }

    func resume(_ value: T) {
        continuation.withLock { $0.take() }?.resume(returning: value)
    }
}

/// Asks iOS, which shows its own sheet the first time.
struct SystemAgeCheck: AgeChecking {
    let request: DeclaredAgeRangeAction

    func requirement() async -> AgeRequirement {
        await AgeRequirement.read(
            eligible: { try await AgeRangeService.shared.isEligibleForAgeFeatures },
            requiredFeatures: { try await AgeRangeService.shared.requiredRegulatoryFeatures }
        )
    }

    func ask(minimumAge: Int) async -> AgeCheck {
        do {
            switch try await request(ageGates: minimumAge) {
            case .sharing(let range): return (range.lowerBound ?? 0) >= minimumAge ? .adult : .minor
            case .declinedSharing: return .declined
            }
        } catch {
            Logger.ui.error("Age check failed: \(error.localizedDescription, privacy: .public)")
            return .unavailable
        }
    }
}

/// Always gives the same answer, as if the law required asking.
struct FixedAgeCheck: AgeChecking {
    let answer: AgeCheck

    func requirement() async -> AgeRequirement { .eligible(requiresAgeRange: true) }
    func ask(minimumAge: Int) async -> AgeCheck { answer }
}

extension AgeGate {
    /// The answer for this launch when iOS isn't asked: always yes in previews and unit tests, and
    /// `-ageGateState allowed|blocked|declined|unavailable` in Debug builds for screenshots and drivers.
    static let fixedAnswer: AgeCheck? = {
        let process = ProcessInfo.processInfo
        #if DEBUG
        let arguments = process.arguments
        if let flag = arguments.firstIndex(of: "-ageGateState"), flag + 1 < arguments.count {
            switch arguments[flag + 1] {
            case "allowed": return .adult
            case "blocked": return .minor
            case "declined": return .declined
            case "unavailable": return .unavailable
            default: break
            }
        }
        #endif
        let environment = process.environment
        if environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" || environment["XCTestConfigurationFilePath"] != nil {
            return .adult
        }
        return nil
    }()
}
