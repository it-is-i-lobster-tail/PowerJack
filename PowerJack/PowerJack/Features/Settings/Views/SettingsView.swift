//
//  SettingsView.swift
//  PowerJack
//
//  The top of Settings: one row per group, each opening its own page.
//

import SwiftUI

struct SettingsView: View {
    @State private var query = ""
    @State private var found: Found?

    /// A search's matching settings, and its FAQ questions once that slower search is done.
    private struct Found {
        let query: String
        let settings: [Setting]
        var questions: [String]?
    }

    private var searchText: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            if searchText.isEmpty {
                groups
            } else if let found {
                results(found)
            }
        }
        .overlay {
            if let found, found.query == searchText, found.settings.isEmpty, found.questions?.isEmpty == true {
                ContentUnavailableView.search(text: searchText)
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Settings and FAQ")
        .searchAutocorrects()
        .task(id: searchText) {
            let text = searchText
            guard !text.isEmpty else { found = nil; return }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            let settings = await FAQSearch.shared.settings(for: text)
            guard !Task.isCancelled else { return }
            found = Found(query: text, settings: settings)
            let questions = await FAQSearch.shared.questions(for: text)
            guard !Task.isCancelled else { return }
            found?.questions = questions
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: SettingsPage.self) { page in
            switch page {
            case .appearance: AppearanceSettingsView()
            case .myGym: MyGymSettingsView()
            case .personalization: PersonalizationSettingsView()
            case .yourData: YourDataSettingsView()
            case .faq: FAQView()
            case .legal: LegalSettingsView()
            case .developerTools: DeveloperToolView()
            case .equipment: EquipmentList()
            case .customExercises: CustomExerciseList()
            case .archivedExercises: ArchivedExerciseList()
            case .haptics: RestHapticsView()
            case .restBetweenSets: RestBetweenSetsView()
            case .importData: ImportDataView()
            case .importedData: ImportedDataView()
            case .fitNotes: FitNotesImportView()
            case .privacyPolicy: LegalDocumentView(document: .privacyPolicy)
            case .termsAndConditions: LegalDocumentView(document: .termsAndConditions)
            }
        }
        .navigationDestination(for: FAQ.Entry.self) { entry in
            FAQView(opening: entry.question)
        }
    }

    @ViewBuilder
    private var groups: some View {
        Section {
            NavigationLink(value: SettingsPage.appearance) {
                SettingsGroupLabel(title: "Appearance", systemImage: "circle.lefthalf.filled")
            }

            NavigationLink(value: SettingsPage.myGym) {
                SettingsGroupLabel(title: "My Gym", systemImage: "dumbbell")
            }

            NavigationLink(value: SettingsPage.personalization) {
                SettingsGroupLabel(title: "Personalization", systemImage: "slider.horizontal.3")
            }

            NavigationLink(value: SettingsPage.yourData) {
                SettingsGroupLabel(title: "Your Data", systemImage: "externaldrive")
            }
        }

        Section {
            NavigationLink(value: SettingsPage.faq) {
                SettingsGroupLabel(title: "FAQ", systemImage: "questionmark.circle")
            }

            NavigationLink(value: SettingsPage.legal) {
                SettingsGroupLabel(title: "Legal", systemImage: "doc.text")
            }
        }

        Section {
            NavigationLink(value: SettingsPage.developerTools) {
                SettingsGroupLabel(title: "Developer Tools", systemImage: "ladybug")
            }
        }

        Section("About") {
            LabeledContent("Version", value: AppVersion.current)
        }
    }

    /// Settings first, each under the pages it's on, then the FAQ questions that answer the search.
    @ViewBuilder
    private func results(_ found: Found) -> some View {
        if !found.settings.isEmpty {
            Section("Settings") {
                ForEach(found.settings, id: \.self) { setting in
                    NavigationLink(value: setting.destination) {
                        Label {
                            Text(setting.title)
                            Text(setting.page.path)
                        } icon: {
                            Image(systemName: setting.systemImage)
                                .foregroundStyle(.blue)
                        }
                    }
                }
            }
        }

        if found.questions?.isEmpty != true {
            Section("FAQ") {
                if let questions = found.questions {
                    ForEach(FAQ.entries(for: questions), id: \.question) { entry in
                        NavigationLink(value: entry) {
                            Label(entry.question, systemImage: "questionmark.circle")
                        }
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

/// A row on the top Settings page: just the group's name, so the list reads at a glance.
private struct SettingsGroupLabel: View {
    let title: LocalizedStringKey
    let systemImage: String

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(.blue)
        }
    }
}

/// A setting with a short line underneath saying what it does, both from `Setting`.
/// `detail` replaces the line when it changes as the setting is used.
struct SettingsRowLabel: View {
    let setting: Setting
    var detail: String?

    init(_ setting: Setting, detail: String? = nil) {
        self.setting = setting
        self.detail = detail
    }

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(setting.title)
                Text(detail ?? setting.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: setting.systemImage)
                .foregroundStyle(.blue)
        }
    }
}

extension Label where Title == Text, Icon == Image {
    /// A setting's name and icon, from `Setting`.
    init(_ setting: Setting) {
        self.init(setting.title, systemImage: setting.systemImage)
    }
}

#Preview("Settings") {
    NavigationStack { SettingsView() }
        .environment(PowerJackStore(inMemory: true))
}
