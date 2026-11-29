//
//  BuildForMeReview.swift
//  PowerJack
//
//  The built template in the usual template builder, unsaved. Every edit works as it does anywhere
//  else, and nothing is stored until Save Template. Going back asks first only after an edit.
//  Fill the Rest shows the lifter's whole template; Save keeps the built days and any edit the
//  lifter made here, to their own days too.
//

import SwiftUI

struct BuildForMeReview: View {
    @Environment(\.dismiss) private var dismiss

    /// Stores the reviewed template.
    let save: (TemplateProgramDraft) throws -> Void
    private let discardTitle: LocalizedStringKey
    private let firstDay: Int
    /// A short line on what the lifter's note ruled out, shown above Save.
    private let noteLine: String?

    @State private var draft: TemplateProgramDraft
    @State private var isConfirmingDiscard = false
    @State private var saveErrorMessage: String?
    private let built: Layout

    /// - Parameter firstDay: The day it opens on, by index.
    init(draft: TemplateProgramDraft, discardTitle: LocalizedStringKey = "Discard This Template?", firstDay: Int = 0,
         noteLine: String? = nil, save: @escaping (TemplateProgramDraft) throws -> Void) {
        self.noteLine = noteLine
        self.save = save
        self.discardTitle = discardTitle
        self.firstDay = firstDay
        _draft = State(initialValue: draft)
        built = Layout(draft)
    }

    var body: some View {
        content.traceScreen("Build for Me Review")
    }

    private var content: some View {
        VStack(spacing: LayoutMetrics.sectionSpacing) {
            TemplateBuilder(draft: $draft, firstDay: firstDay)
            if let noteLine {
                Label(noteLine, systemImage: "text.bubble")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, LayoutMetrics.sectionSpacing)
            }
            FormSubmitButton(title: "Save Template", isEnabled: true, action: saveTemplate)
                .padding(.horizontal, LayoutMetrics.sectionSpacing)
        }
        .padding(.bottom, LayoutMetrics.sectionSpacing)
        // A plain title: a renamable one crowds the builder's buttons into a More menu. Rename after saving.
        .navigationTitle(draft.templateName)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isEdited)
        .toolbar {
            if isEdited {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isConfirmingDiscard = true
                    } label: {
                        Image(systemName: "chevron.backward")
                    }
                    .accessibilityLabel("Back")
                }
            }
        }
        .alert(discardTitle, isPresented: $isConfirmingDiscard) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("Your changes haven't been saved.")
        }
        .saveErrorAlert($saveErrorMessage)
    }

    private var isEdited: Bool { Layout(draft) != built }

    private func saveTemplate() {
        do {
            try save(draft)
        } catch {
            saveErrorMessage = error.localizedDescription
        }
    }

    /// What an edit can change: each day's exercises, order and supersets.
    private struct Layout: Equatable {
        let days: [[String]]

        init(_ draft: TemplateProgramDraft) {
            days = draft.templateWorkoutDrafts.map { day in
                day.templateExerciseDrafts.map { "\($0.id) \($0.supersetID?.uuidString ?? "")" }
            }
        }
    }
}
