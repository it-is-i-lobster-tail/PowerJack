//
//  ImportDataView.swift
//  PowerJack
//
//  The apps you can bring past sets in from. Each one opens its own import.
//

import SwiftUI

struct ImportDataView: View {
    var body: some View {
        content.traceScreen("Import Data")
    }

    @ViewBuilder
    private var content: some View {
        Form {
            Section {
                NavigationLink {
                    FitNotesImportView()
                } label: {
                    SettingsRowLabel(
                        systemImage: "doc.text",
                        title: "FitNotes",
                        detail: "A FitNotes spreadsheet file (CSV)."
                    )
                }
            } footer: {
                Text("Pick the app your past sets are in.")
            }
        }
        .navigationTitle("Import Data")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Import Data") {
    NavigationStack { ImportDataView() }
}
