//
//  Setting.swift
//  PowerJack
//
//  Every setting, written once: its name, what it does, its icon and the page it's on.
//  Settings rows take their words from here, so a new setting is in Settings search as soon as it's on screen.
//

import Foundation

/// A page under Settings, and the page it's opened from.
enum SettingsPage: String {
    case appearance, myGym, personalization, yourData, faq, legal, developerTools
    case equipment, customExercises, archivedExercises
    case haptics, restBetweenSets
    case importData, importedData, fitNotes
    case privacyPolicy, termsAndConditions

    var title: String {
        switch self {
        case .appearance: "Appearance"
        case .myGym: "My Gym"
        case .personalization: "Personalization"
        case .yourData: "Your Data"
        case .faq: "FAQ"
        case .legal: "Legal"
        case .developerTools: "Developer Tools"
        case .equipment: "Equipment"
        case .customExercises: "My Custom Exercises"
        case .archivedExercises: "Archived Exercises"
        case .haptics: "Haptics"
        case .restBetweenSets: "Rest Between Sets"
        case .importData: "Import Data"
        case .importedData: "View Imported Data"
        case .fitNotes: "FitNotes"
        case .privacyPolicy: "Privacy Policy"
        case .termsAndConditions: "Terms and Conditions"
        }
    }

    /// The page this one is opened from, or nil for a group on the top Settings page.
    var parent: SettingsPage? {
        switch self {
        case .appearance, .myGym, .personalization, .yourData, .faq, .legal, .developerTools: nil
        case .equipment, .customExercises, .archivedExercises: .myGym
        case .haptics, .restBetweenSets: .personalization
        case .importData, .importedData: .yourData
        case .fitNotes: .importData
        case .privacyPolicy, .termsAndConditions: .legal
        }
    }

    /// The pages from the top of Settings down to this one, like "Personalization › Haptics".
    var path: String {
        [parent?.path, title].compactMap(\.self).joined(separator: " › ")
    }
}

enum Setting: String, CaseIterable {
    case appearance, fadeIdleControls, keepScreenOn
    case weightUnit, equipment, customExercises, archivedExercises
    case liftingLevel, adjustAfterBreaks
    case inAppTimer, restLiveActivity, haptics, voice, restBetweenSets
    case workoutReminders, eveningReminder, hints
    case hapticsOnPhone, hapticsOnWatch, headsUp, liftPattern
    case iCloudBackup, saveToHealth, exportHistory, importData, importedData, clearLocalCache
    case fitNotes
    case privacyPolicy, termsAndConditions
    case developerTools, sendReminder, traceLogging

    private var info: (title: String, detail: String, systemImage: String, page: SettingsPage) {
        switch self {
        case .appearance:
            ("Appearance", "System switches between light and dark with your iPhone.", "circle.lefthalf.filled", .appearance)
        case .fadeIdleControls:
            ("Fade Controls When Idle", "During a workout, the top and bottom bars fade after a few seconds so your sets have the screen. Tap anywhere to bring them back.", "eye.slash", .appearance)
        case .keepScreenOn:
            ("Keep Screen On", "Your iPhone stays lit during a workout.", "sun.max", .appearance)

        case .weightUnit:
            ("Weight Unit", "Weights show and are typed in this unit. Logged weights convert.", "scalemass", .myGym)
        case .equipment:
            ("Equipment", "Add equipment and set its load steps.", "dumbbell", .myGym)
        case .customExercises:
            ("My Custom Exercises", "See and edit the exercises you added or imported.", "figure.strengthtraining.traditional", .myGym)
        case .archivedExercises:
            ("Archived Exercises", "Hidden from search. Their history stays.", "archivebox", .myGym)

        case .liftingLevel:
            ("Lifting Level", "Sets how fast your strength lifts get heavier. Until you pick one, it comes from your lifting history.", "chart.line.uptrend.xyaxis", .personalization)
        case .adjustAfterBreaks:
            ("Adjust After Breaks", "After 3 weeks away from an exercise, make the next sets lighter if your first set falls short.", "calendar.badge.clock", .personalization)

        case .inAppTimer:
            ("In-App Timer", "An island-style countdown at the top of the screen while PowerJack is open.", "timer", .personalization)
        case .restLiveActivity:
            ("Dynamic Island & Lock Screen", "Shows your current set and rest countdown when you leave PowerJack. Tap it to jump back to your exercise.", "iphone.gen3", .personalization)
        case .haptics:
            ("Haptics", "A heads-up buzz before your rest ends, and another when it's time to lift.", "iphone.radiowaves.left.and.right", .personalization)
        case .voice:
            ("Voice", "Says your next set out loud when rest ends.", "speaker.wave.2", .personalization)
        case .restBetweenSets:
            ("Rest Between Sets", "How long the timer counts down after each set, based on the exercise's fatigue level.", "hourglass", .personalization)
        case .workoutReminders:
            ("Preview Reminders", "Get a preview when PowerJack learns when you usually lift.", "bell", .personalization)
        case .eveningReminder:
            ("Evening Reminder", "For lifts before 9 a.m., send the preview the evening before.", "moon", .personalization)
        case .hints:
            ("Hints", "Short tips during your first workouts.", "lightbulb", .personalization)

        case .hapticsOnPhone:
            ("iPhone", "Buzz on iPhone while PowerJack is open.", "iphone", .haptics)
        case .hapticsOnWatch:
            ("Apple Watch", "Buzz on Apple Watch, with a tap when your wrist is down.", "applewatch", .haptics)
        case .headsUp:
            ("Heads-Up", "A buzz shortly before your rest ends, so you can get set.", "bell.badge", .haptics)
        case .liftPattern:
            ("Time to Lift", "The buzz pattern when rest ends.", "waveform", .haptics)

        case .iCloudBackup:
            ("iCloud Backup", "Keeps your programs, templates and workout history in your private iCloud, so a new iPhone or a reinstall picks up where you left off. Only you can see it.", "icloud", .yourData)
        case .saveToHealth:
            ("Save to Apple Health", "Each finished workout goes to Health with its time, heart rate and calories, so it shows in Fitness. Your sets and weights stay in PowerJack.", "heart", .yourData)
        case .exportHistory:
            ("Export Workout History", "Every set you've logged, as a spreadsheet file (CSV).", "square.and.arrow.up", .yourData)
        case .importData:
            ("Import Data", "Bring in your past sets from another app.", "square.and.arrow.down", .yourData)
        case .importedData:
            ("View Imported Data", "Sets you've brought in from another app. Search them, or delete the ones you don't want.", "tray.full", .yourData)
        case .clearLocalCache:
            ("Clear Local Cache", "Data keeps its charts on this iPhone so they open fast. Your workouts aren't touched.", "arrow.clockwise", .yourData)

        case .fitNotes:
            ("FitNotes", "A FitNotes spreadsheet file (CSV).", "doc.text", .importData)

        case .privacyPolicy:
            ("Privacy Policy", "How PowerJack keeps your data private.", "hand.raised", .legal)
        case .termsAndConditions:
            ("Terms and Conditions", "The terms for using PowerJack.", "doc.text", .legal)

        case .developerTools:
            ("Enable Developer Tools", "Unlock additional settings and menu options for development work and testing.", "ladybug", .developerTools)
        case .sendReminder:
            ("Send Workout Reminder Now", "Sends the reminder for your next workout in a moment.", "bell.and.waves.left.and.right", .developerTools)
        case .traceLogging:
            ("Trace Logging", "Records every tap and screen in files that stay on this iPhone until you share them.", "doc.text.magnifyingglass", .developerTools)
        }
    }

    var title: String { info.title }
    /// Everyday words people search with that aren't in the title, such as "kg" for Weight Unit.
    /// They count like title words, but are never shown.
    var searchWords: String {
        switch self {
        case .weightUnit: "kg kgs kilo kilos kilograms lb lbs pound pounds units metric imperial"
        case .keepScreenOn: "awake sleep lock dim display"
        case .inAppTimer, .restLiveActivity: "rest countdown"
        case .haptics, .headsUp, .liftPattern: "rest vibrate vibration buzz"
        case .voice: "rest speak spoken callout"
        case .restBetweenSets: "timer"
        case .liftingLevel: "experience beginner intermediate advanced novice years max progression"
        case .adjustAfterBreaks: "time off gap returning detraining"
        default: ""
        }
    }
    /// What it does, in a line. Shown under the setting's name, and searched.
    var detail: String { info.detail }
    var systemImage: String { info.systemImage }
    /// The page the setting is on.
    var page: SettingsPage { info.page }

    /// The page a search result opens. A setting named like a page is the link to it, so it opens that page.
    var destination: SettingsPage { SettingsPage(rawValue: rawValue) ?? page }
}
