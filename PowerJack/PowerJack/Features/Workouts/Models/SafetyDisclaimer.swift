//
//  SafetyDisclaimer.swift
//  PowerJack
//
//  The safety notice the lifter acknowledges once, over the first workout they start on this
//  iPhone. The answer is kept on this device only and never touches the training data.
//

import Foundation
import OSLog
import SwiftUI

@Observable
final class SafetyDisclaimer {
    /// Device-only: outside `SettingsSync.keyPrefix`, so it never goes to the watch.
    static let acknowledgedKey = "safety.acknowledged"
    static let acknowledgedDateKey = "safety.acknowledgedDate"

    private(set) var isAcknowledged: Bool
    /// Nil when the answer is fixed for this launch, so nothing is remembered.
    @ObservationIgnored private let defaults: UserDefaults?

    init(defaults: UserDefaults?, isAcknowledged: Bool? = nil) {
        self.defaults = defaults
        self.isAcknowledged = isAcknowledged ?? defaults?.bool(forKey: Self.acknowledgedKey) ?? false
    }

    /// Shown over a live workout only, never over a finished one opened from history.
    func shouldShow(for workout: Workout, isReadOnly: Bool) -> Bool {
        !isAcknowledged && !isReadOnly && workout.status == .active
    }

    func acknowledge(at date: Date = .now) {
        isAcknowledged = true
        defaults?.set(true, forKey: Self.acknowledgedKey)
        defaults?.set(date, forKey: Self.acknowledgedDateKey)
        Logger.ui.info("Safety disclaimer acknowledged")
    }
}

extension SafetyDisclaimer {
    /// Remembered on this device. Previews and unit tests skip it; in Debug builds
    /// `-safetyDisclaimer show|skip` shows it on every workout start or never, for screenshots and drivers.
    static let shared: SafetyDisclaimer = {
        let process = ProcessInfo.processInfo
        #if DEBUG
        let arguments = process.arguments
        if let flag = arguments.firstIndex(of: "-safetyDisclaimer"), flag + 1 < arguments.count {
            switch arguments[flag + 1] {
            case "show": return SafetyDisclaimer(defaults: nil, isAcknowledged: false)
            case "skip": return SafetyDisclaimer(defaults: nil, isAcknowledged: true)
            default: break
            }
        }
        #endif
        let environment = process.environment
        if environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" || environment["XCTestConfigurationFilePath"] != nil {
            return SafetyDisclaimer(defaults: nil, isAcknowledged: true)
        }
        return SafetyDisclaimer(defaults: .standard)
    }()
}

extension EnvironmentValues {
    @Entry var safetyDisclaimer = SafetyDisclaimer.shared
}
