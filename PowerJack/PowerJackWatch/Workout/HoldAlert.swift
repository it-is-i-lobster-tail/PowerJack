//
//  HoldAlert.swift
//  PowerJackWatch
//
//  Taps the wrist through a hold: each of 3, 2, 1, GO, 10 seconds left and the end. With the wrist
//  down a notification stands in for each tap, the way rest alerts do. At the end the set logs itself.
//

import OSLog
import UserNotifications
import WatchKit

enum HoldAlert {
    private static let identifiers = ["hold.go", "hold.warning", "hold.done"]

    /// Replaces any pending hold alerts with ones for `clock`, then taps each cue on screen.
    /// Cancelled when the hold changes, so only the running hold ever taps.
    static func run(_ clock: HoldClock?, finish: @MainActor () -> Void) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        guard let clock else { return }

        do {
            if try await center.requestAuthorization(options: [.alert, .sound]) {
                for (cue, date) in clock.cues where date.timeIntervalSinceNow >= 1 {
                    guard let identifier = identifier(for: cue) else { continue }
                    let content = UNMutableNotificationContent()
                    content.title = title(for: cue)
                    content.sound = .default
                    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: date.timeIntervalSinceNow, repeats: false)
                    try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
                }
            }
        } catch {
            Logger.ui.error("Could not schedule the hold alerts: \(error.localizedDescription)")
        }

        // On screen the notifications aren't shown, so tap here instead.
        for (cue, date) in clock.cues where cue == .done || date > .now.addingTimeInterval(-0.1) {
            let wait = date.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            WKInterfaceDevice.current().play(haptic(for: cue))
            if cue == .done { finish() }
        }
    }

    private static func identifier(for cue: HoldCue) -> String? {
        switch cue {
        case .count: nil
        case .go: "hold.go"
        case .warning: "hold.warning"
        case .done: "hold.done"
        }
    }

    private static func title(for cue: HoldCue) -> String {
        switch cue {
        case .count, .go: "Go"
        case .warning: "10 seconds left"
        case .done: "Hold done"
        }
    }

    private static func haptic(for cue: HoldCue) -> WKHapticType {
        switch cue {
        case .count: .click
        case .go: .start
        case .warning: .notification
        case .done: .success
        }
    }
}
