//
//  LegalSettingsView.swift
//  PowerJack
//
//  The privacy policy and the terms.
//

import SwiftUI

struct LegalSettingsView: View {
    var body: some View {
        content.traceScreen("Legal")
    }

    @ViewBuilder
    private var content: some View {
        Form {
            Section {
                NavigationLink {
                    LegalDocumentView(document: .privacyPolicy)
                } label: {
                    Label(.privacyPolicy)
                }

                NavigationLink {
                    LegalDocumentView(document: .termsAndConditions)
                } label: {
                    Label(.termsAndConditions)
                }
            }
        }
        .navigationTitle("Legal")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Legal") {
    NavigationStack { LegalSettingsView() }
}
