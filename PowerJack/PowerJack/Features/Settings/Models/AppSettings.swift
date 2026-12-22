//
//  AppSettings.swift
//  PowerJack
//
//  UserDefaults keys and defaults behind the Settings screen.
//  Read them with `@AppStorage(AppSettings.Key.x) var x = AppSettings.Default.x`.
//

enum AppSettings {
    enum Key {
        static let adjustAfterBreaks = "settings.adjustAfterBreaks"
        static let inAppRestTimer = "settings.restTimer.inApp"
        static let restLiveActivity = "settings.restTimer.liveActivity"
        static let restVoice = "settings.restTimer.voice"
        static let hapticsOnPhone = "settings.restTimer.hapticsOnPhone"
        static let hapticsOnWatch = "settings.restTimer.hapticsOnWatch"
        static let headsUp = "settings.restTimer.headsUp"
        static let headsUpLead = "settings.restTimer.headsUpLead"
        static let headsUpPattern = "settings.restTimer.headsUpPattern"
        static let liftPattern = "settings.restTimer.liftPattern"
        static let iCloudBackup = "settings.iCloudBackup"
        static let saveToHealth = "settings.saveToHealth"
        static let hints = "settings.hints"
        static let workoutReminders = "settings.workoutReminders.enabled"
        static let workoutReminderEveningMinute = "settings.workoutReminders.eveningMinute"
        static let weightUnit = "settings.weightUnit"
        static let appearance = "settings.appearance"
        static let fadeIdleControls = "settings.fadeIdleControls"
        static let keepScreenOn = "settings.keepScreenOn"
        /// When lifting started, chosen as a `LiftingLevel` (seconds since 1970).
        static let liftingSince = "settings.liftingSince"
        /// The earliest strength workout found in Apple Health (seconds since 1970).
        static let healthStrengthSince = "settings.healthStrengthSince"
        static let developerTools = "developer.toolsEnabled"
        /// Set by Reset Hints; the next launch shows every hint again (see `Hints.configure`).
        static let resetHintsOnLaunch = "developer.resetHintsOnLaunch"
    }

    enum Default {
        static let inAppRestTimer = true
        static let restLiveActivity = true
        static let restVoice = false
        static let hapticsOnPhone = true
        static let hapticsOnWatch = true
        static let headsUp = true
        /// Seconds before the rest ends.
        static let headsUpLead = 15
        static let headsUpPattern = HapticPattern.oneShort
        static let liftPattern = HapticPattern.shortShortLong
        static let iCloudBackup = true
        static let saveToHealth = true
        static let hints = true
        static let fadeIdleControls = false
        static let keepScreenOn = false
        static let developerTools = false
    }
}
