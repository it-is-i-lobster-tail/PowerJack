//
//  AppearanceSettingsView.swift
//  PowerJack
//
//  Light, dark, or following the iPhone, and whether a workout's controls fade when idle.
//

import SwiftUI

struct AppearanceSettingsView: View {
    @AppStorage(AppSettings.Key.appearance)
    private var appearance = AppSettings.Default.appearance
    @AppStorage(AppSettings.Key.fadeIdleControls)
    private var fadesIdleControls = AppSettings.Default.fadeIdleControls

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
                Toggle(isOn: $fadesIdleControls) {
                    SettingsRowLabel(
                        systemImage: "eye.slash",
                        title: "Fade Controls When Idle",
                        detail: "During a workout, the top and bottom bars fade after a few seconds so your sets have the screen. Tap anywhere to bring them back."
                    )
                }
            }
        }
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Appearance") {
    NavigationStack { AppearanceSettingsView() }
}
