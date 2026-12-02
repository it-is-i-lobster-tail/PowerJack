//
//  AppearanceSettingsView.swift
//  PowerJack
//
//  Light, dark, or following the iPhone, and whether the screen stays on during a workout.
//

import SwiftUI

struct AppearanceSettingsView: View {
    @AppStorage(AppSettings.Key.appearance)
    private var appearance = AppSettings.Default.appearance
    @AppStorage(AppSettings.Key.keepScreenOn)
    private var keepScreenOn = AppSettings.Default.keepScreenOn

    var body: some View {
        content.traceScreen("Appearance")
    }

    @ViewBuilder
    private var content: some View {
        Form {
            Section {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { appearance in
                        Text(appearance.name).tag(appearance)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } footer: {
                Text("System switches between light and dark with your iPhone.")
            }

            Section {
                Toggle("Keep Screen On", isOn: $keepScreenOn)
            } footer: {
                Text("During a workout, your iPhone stays lit until you pause, finish, or leave PowerJack. Apple Watch can't stay lit: it dims when you lower your wrist and shows your workout again when you raise it.")
            }
        }
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Appearance") {
    NavigationStack { AppearanceSettingsView() }
}
