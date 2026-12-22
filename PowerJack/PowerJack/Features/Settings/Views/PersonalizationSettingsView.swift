//
//  PersonalizationSettingsView.swift
//  PowerJack
//
//  How PowerJack behaves for you: your lifting level, the rest timer, how long rests last, and hints.
//

import ActivityKit
import SwiftData
import SwiftUI
import UserNotifications

struct PersonalizationSettingsView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext

    /// Read so the level redraws when it's chosen here or on the watch's copy of the settings.
    @AppStorage(AppSettings.Key.liftingSince) private var liftingSince: Double?
    @AppStorage(AppSettings.Key.adjustAfterBreaks) private var adjustAfterBreaks = true

    @AppStorage(AppSettings.Key.inAppRestTimer)
    private var showsInAppRestTimer = AppSettings.Default.inAppRestTimer
    @AppStorage(AppSettings.Key.restLiveActivity)
    private var showsRestLiveActivity = AppSettings.Default.restLiveActivity
    @AppStorage(AppSettings.Key.restVoice)
    private var speaksRestEnd = AppSettings.Default.restVoice
    @AppStorage(AppSettings.Key.hints)
    private var showsHints = AppSettings.Default.hints
    @AppStorage(AppSettings.Key.weightUnit)
    private var weightUnit = WeightUnit.deviceDefault

    @AppStorage(AppSettings.Key.workoutReminders) private var workoutReminders = false
    @AppStorage(AppSettings.Key.workoutReminderEveningMinute)
    private var reminderEveningMinute = WorkoutReminderTiming.defaultEveningMinute
    @State private var notificationsBlocked = false

    @State private var liveActivitiesAllowed = ActivityAuthorizationInfo().areActivitiesEnabled

    var body: some View {
        content.traceScreen("Personalization")
    }

    @ViewBuilder
    private var content: some View {
        Form {
            Section {
                Picker(Setting.liftingLevel.title, selection: liftingLevel) {
                    ForEach(LiftingLevel.allCases) { level in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(level.title)
                            Text(level.note)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .tag(level)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text(Setting.liftingLevel.title)
            } footer: {
                Text(Setting.liftingLevel.detail)
            }

            Section {
                Toggle(isOn: $adjustAfterBreaks) {
                    SettingsRowLabel(.adjustAfterBreaks)
                }
            }

            Section {
                Toggle(isOn: $showsInAppRestTimer) {
                    SettingsRowLabel(.inAppTimer)
                }

                Toggle(isOn: $showsRestLiveActivity) {
                    SettingsRowLabel(.restLiveActivity)
                }

                if showsRestLiveActivity, !liveActivitiesAllowed {
                    LiveActivitiesOffNote(openSettings: openSystemSettings)
                }

                NavigationLink {
                    RestHapticsView()
                } label: {
                    SettingsRowLabel(.haptics)
                }

                Toggle(isOn: $speaksRestEnd) {
                    SettingsRowLabel(.voice, detail: "Says your next set when rest ends, like “\(RestPhrase.sample(in: weightUnit).text)”")
                }
                // Turning it on plays the sample, so there's no separate button to hear it.
                .onChange(of: speaksRestEnd) { _, isOn in
                    if isOn { RestVoice.shared.speak(RestPhrase.sample(in: weightUnit)) }
                }

                NavigationLink {
                    RestBetweenSetsView()
                } label: {
                    SettingsRowLabel(.restBetweenSets)
                }
            } header: {
                Text("Rest Timer")
            }

            Section {
                Toggle(isOn: $workoutReminders) {
                    SettingsRowLabel(.workoutReminders)
                }
                .onChange(of: workoutReminders) { _, enabled in
                    WorkoutReminders.shared.refresh()
                    guard enabled else { return }
                    Task {
                        await WorkoutReminders.shared.requestAuthorization()
                        await checkNotificationPermission()
                        WorkoutReminders.shared.refresh()
                    }
                }

                if workoutReminders {
                    DatePicker(Setting.eveningReminder.title, selection: eveningTime, displayedComponents: .hourAndMinute)
                        .onChange(of: reminderEveningMinute) { _, _ in WorkoutReminders.shared.refresh() }
                    if notificationsBlocked {
                        Button("Open Notification Settings") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                                openURL(url)
                            }
                        }
                    }
                }
            } header: {
                Text("Workout Reminders")
            } footer: {
                if workoutReminders {
                    Text(Setting.eveningReminder.detail)
                }
            }

            Section {
                Toggle(isOn: $showsHints) {
                    SettingsRowLabel(.hints)
                }
                .onChange(of: showsHints) { _, isOn in
                    Hints.isEnabled = isOn
                }
            }
        }
        .navigationTitle("Personalization")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase) {
            if scenePhase == .active { await checkNotificationPermission() }
        }
        .task {
            for await enabled in ActivityAuthorizationInfo().activityEnablementUpdates {
                liveActivitiesAllowed = enabled
            }
        }
    }

    private var liftingLevel: Binding<LiftingLevel> {
        Binding {
            _ = liftingSince
            return LiftingLevel.current(in: modelContext)
        } set: { level in
            LiftingLevel.choose(level)
        }
    }

    private var eveningTime: Binding<Date> {
        Binding {
            let calendar = Calendar.current
            return WorkoutReminderTiming.time(on: .now, minute: reminderEveningMinute, calendar: calendar) ?? .now
        } set: { date in
            let calendar = Calendar.current
            reminderEveningMinute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        }
    }

    private func checkNotificationPermission() async {
        notificationsBlocked = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

private struct LiveActivitiesOffNote: View {
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutMetrics.compactSpacing) {
            Label("Live Activities are turned off for PowerJack in iOS Settings.", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
            Button("Open iOS Settings", action: openSettings)
                .font(.caption)
        }
    }
}

#Preview("Personalization") {
    NavigationStack { PersonalizationSettingsView() }
}
