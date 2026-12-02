//
//  TemplateProgramNew.swift
//  PowerJack
//
//  Created by trogdor on 7/19/26.
//

import SwiftData
import SwiftUI

struct TemplateForm: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    
    let editExistingExercise: Bool
    @Binding var draft: TemplateProgramDraft
    /// The next workout of a program running this template, for the time estimate.
    var nextWorkout: Workout? = nil
    
    private let boxHeight: CGFloat = 85
    private let workoutsPerWeekOptions = Array(
        TemplateProgramDraft.minimumWorkoutsPerWeek...TemplateProgramDraft.maximumWorkoutsPerWeek
    )
    
    @FocusState private var nameIsFocused: Bool
    @State private var isFilling = false
    // The Templates list follows the template's type, so it's there on the way back.
    @AppStorage(TemplateType.selectionKey) private var listedType: TemplateType = .hypertrophy
    
    var body: some View {
        GlassFormScaffold(
            navigationTitle: editExistingExercise ? "Edit Template" : "New Template",
            headerSystemImage: "square.3.layers.3d.top.filled",
            headerTitle: "Build a reusable workout template"
        ) {
            ValidatedNameField(
                title: "Name",
                prompt: "Template name",
                maximumLength: TemplateProgramDraft.maximumNameLength,
                height: boxHeight,
                text: $draft.templateName,
                isFocused: $nameIsFocused
            )

            GlassPickerField(
                selection: typeSelection,
                options: TemplateType.allCases,
                height: boxHeight
            ) {
                FormFieldLabel(
                    systemImage: "chart.line.uptrend.xyaxis",
                    title: "Type",
                    detail: "Sets how programs from it progress"
                )
            } optionLabel: { type in
                Text(type.name)
            }
            
            TemplateFocusSelectionLink(
                boxHeight: boxHeight,
                selectedMuscles: $draft.templateMuscleFocusValue
            )
            
            GlassPickerField(
                selection: $draft.workoutsPerWeek,
                options: workoutsPerWeekOptions,
                height: boxHeight
            ) {
                FormFieldLabel(
                    systemImage: "calendar.badge.clock",
                    title: "Workouts per Week",
                    detail: "Choose two to six workout days"
                )
            } optionLabel: { count in
                Text(count, format: .number)
            }
            
            BuildTemplate(
                boxHeight: boxHeight,
                draft: $draft
            )

            TemplateEstimateCard(draft: draft, nextWorkout: nextWorkout, boxHeight: boxHeight)

            if FillTheRest.isOffered(for: draft) {
                Button {
                    isFilling = true
                } label: {
                    FormFieldLabel(
                        systemImage: "wand.and.sparkles",
                        title: "Fill the Rest",
                        detail: "Build the empty days around yours"
                    )
                }
                .padding(.horizontal, LayoutMetrics.sectionSpacing)
                .frame(maxWidth: .infinity, minHeight: boxHeight, maxHeight: boxHeight)
                .powerJackGlassCard(interactive: true)
            }
            
            FormInfoNote(draft.isDraft
                         ? "Saves as a draft until every field and workout is filled in."
                         : "You can edit these details at any time.")
            
        } footer: {
            EmptyView()
        }
        .navigationDestination(isPresented: $isFilling) {
            // Saving hands back the reviewed template, which saves like any edit.
            BuildForMeView(filling: FillTheRest(template: draft)) { filled in
                draft = filled
                isFilling = false
            }
        }
    }

    /// The picker needs an optional; a template always has a type.
    private var typeSelection: Binding<TemplateType?> {
        Binding {
            draft.templateType
        } set: { newValue in
            guard let newValue else { return }
            draft.templateType = newValue
            listedType = newValue
        }
    }
}

struct TemplateFocusSelectionLink: View {
    let boxHeight: CGFloat
    var detail: LocalizedStringKey = "Choose one to four muscles"

    @Binding var selectedMuscles: [Muscle]

    var body: some View {
        NavigationLink {
            LimitedMuscleSelectionView(
                navigationTitle: "Focus Muscles",
                guidance: "Choose up to \(TemplateProgramDraft.maximumFocusMuscles)",
                maximumSelection: TemplateProgramDraft.maximumFocusMuscles,
                selectedMuscles: $selectedMuscles
            )
        } label: {
            HStack(spacing: 12) {
                FormFieldLabel(
                    systemImage: "target",
                    title: "Focus Muscles",
                    detail: detail
                )

                VStack {
                    ForEach(selectedMuscles) { muscle in
                        Text(muscle.rawValue.localizedCapitalized)
                            .font(.caption2)
                    }
                }
            }
            .padding(.horizontal, LayoutMetrics.sectionSpacing)
        }
        .frame(maxWidth: .infinity, minHeight: boxHeight, maxHeight: boxHeight)
        .powerJackGlassCard(interactive: true)
    }
}

private struct BuildTemplate: View {
    let boxHeight: CGFloat
    @Binding var draft: TemplateProgramDraft
    
    var body: some View {
        NavigationLink {
            TemplateBuilder(
                draft: $draft
            )
        } label: {
            FormFieldLabel(
                systemImage: "target",
                title: "Build Workouts",
                detail: "Set exercises for each workout"
            )
        }
        .padding(.horizontal, LayoutMetrics.sectionSpacing)
        .frame(maxWidth: .infinity, minHeight: boxHeight, maxHeight: boxHeight)
        .powerJackGlassCard(interactive: true)
    }
}
