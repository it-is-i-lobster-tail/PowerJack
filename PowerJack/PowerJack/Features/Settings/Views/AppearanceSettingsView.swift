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
                Picker(Setting.appearance.title, selection: $appearance) {
                    ForEach(Appearance.allCases) { appearance in
                        Text(appearance.name).tag(appearance)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } footer: {
                Text(Setting.appearance.detail)
            }

            Section {
                Toggle(isOn: $fadesIdleControls) {
                    SettingsRowLabel(.fadeIdleControls)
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
