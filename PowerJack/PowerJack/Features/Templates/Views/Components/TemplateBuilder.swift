//
//  TemplateBuilder.swift
//  PowerJack
//
//  Created by trogdor on 7/21/26.
//

import SwiftData
import SwiftUI
import TipKit

struct TemplateBuilder: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    
    @Binding private var draft: TemplateProgramDraft
    /// Days that can't be edited, with why. Used by a running program in its last week.
    private let lockedDays: [Int: LockedDay]
    /// A line shown above a day's exercises, like why a running program's edit starts next week.
    private let dayNotes: [Int: String]
    /// Exercises with sets logged in a workout in progress. They show a check and can't be removed.
    private let loggedExercises: Set<UUID>
    /// A running program's days each keep at least one exercise, since a workout can't run empty.
    private let keepsOneExercisePerDay: Bool
    /// Days that can't be swapped, with why, like a running program's day with logged sets.
    private let unswappableDays: [Int: String]
    @State private var options: [BrowserOption]
    @State private var selection: BrowserOption
    @State private var isShowingWorkoutExerciseSheet = false
    @State private var exerciseToEdit: Exercise?
    /// Learned from logged sets once the builder appears; the defaults until then.
    @State private var pace = SetPace.defaults
    // One at a time: the superset hint waits for the first to go.
    @State private var hints = TipGroup(.ordered) {
        TemplateBuilderHint()
        SupersetHint()
    }

    init(
        draft: Binding<TemplateProgramDraft>,
        lockedDays: [Int: LockedDay] = [:],
        dayNotes: [Int: String] = [:],
        loggedExercises: Set<UUID> = [],
        keepsOneExercisePerDay: Bool = false,
        unswappableDays: [Int: String] = [:],
        firstDay: Int = 0
    ) {
        let dayCount = draft.wrappedValue.workoutsPerWeek ?? 3
        let initialOptions = (1...dayCount).map { day in
            BrowserOption(
                id: UUID(),
                name: "Day \(day)",
                index: day - 1
            )
        }

        _draft = draft
        self.lockedDays = lockedDays
        self.dayNotes = dayNotes
        self.loggedExercises = loggedExercises
        self.keepsOneExercisePerDay = keepsOneExercisePerDay
        self.unswappableDays = unswappableDays
        _options = State(initialValue: initialOptions)
        // The day it opens on, like the first one Fill the Rest built.
        _selection = State(initialValue: initialOptions.indices.contains(firstDay) ? initialOptions[firstDay] : initialOptions[0])
    }
    
    private var selectedIndex: Int? {
        options.firstIndex { option in
            option.id == selection.id
        }
    }
    
    /// The superset hint needs two exercises on the day to stack.
    private var hint: (any Hint)? {
        guard let hint = hints.currentTip as? any Hint else { return nil }
        guard hint is SupersetHint else { return hint }
        return draft.templateWorkoutDraftsValue[selection.index].templateExerciseDrafts.count > 1 ? hint : nil
    }

    private func handleShowEditExerciseSheet(exercise: Exercise) {
        TemplateBuilderHint().invalidate(reason: .actionPerformed)
        exerciseToEdit = exercise
    }

    var body: some View {
        ZStack {
            VStack {
                Picker("Workout day", selection: $selection) {
                    ForEach(options) { day in
                        Text(day.name).tag(day)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                
                Divider()
                    .padding(.horizontal, LayoutMetrics.sectionSpacing)

                if lockedDays[selection.index] == nil,
                   let seconds = draft.templateWorkoutDraftsValue[selection.index].estimatedDuration(pace: pace) {
                    Label("About \(Workout.durationText(seconds))", systemImage: "clock")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, LayoutMetrics.sectionSpacing)
                }

                if let hint {
                    HintView(hint)
                        .padding(.horizontal)
                }

                if let note = dayNotes[selection.index] {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, LayoutMetrics.sectionSpacing)
                }

                if let lockedDay = lockedDays[selection.index] {
                    ContentUnavailableView {
                        Label(lockedDay.title, systemImage: "lock")
                    } description: {
                        if let detail = lockedDay.detail {
                            Text(detail)
                        }
                    }
                    .powerJackGlassCard()
                } else {
                    // The picker changes days, leaving horizontal swipes on exercise rows for editing.
                    TemplateWorkoutBuilder(
                        templateWorkoutDraft: $draft.templateWorkoutDraftsValue[selection.index],
                        loggedExercises: loggedExercises,
                        keepsOneExercise: keepsOneExercisePerDay,
                        handleEdit: handleShowEditExerciseSheet
                    )
                    .id(selection.id)
                }
                Spacer()
            }
        }
        .sheet(isPresented: $isShowingWorkoutExerciseSheet) {
            if let index = selectedIndex {
                ExerciseSelectionView(
                    navigationTitle: "Add Exercise",
                    onSelect: { exercise in
                        _ = draft.templateWorkoutDraftsValue[index]
                            .addTemplateExerciseDraft(exercise: exercise)
                    },
                    // A run in Wind Run, offered only when Wind Run is on this iPhone.
                    onCardio: PowerJackRunBridge.isWindRunInstalled ? { plan in
                        _ = draft.templateWorkoutDraftsValue[index]
                            .addTemplateExerciseDraft(exercise: ExerciseCatalog.cardio(in: modelContext), cardio: plan)
                    } : nil
                )
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
        }
        .sheet(item: $exerciseToEdit) { exercise in
            // Its own stack, so the form's rows (Moves Like, Advanced Data) can push.
            NavigationStack {
                ExerciseDetailView(exercise: exercise)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                SwapDayMenu(
                    options: options.filter { lockedDays[$0.index] == nil },
                    selection: $selection,
                    draft: $draft,
                    fixedDays: unswappableDays
                )
            }

            ToolbarSpacer(.fixed, placement: .topBarTrailing)

            ToolbarItem(placement: .topBarTrailing) {
                CopyDayMenu(
                    options: options.filter { lockedDays[$0.index] == nil },
                    selection: $selection,
                    draft: $draft
                )
            }

            ToolbarSpacer(.fixed, placement: .topBarTrailing)

            let addExercise = ToolbarItem(placement: .topBarTrailing) {
                Button {
                    TemplateBuilderHint().invalidate(reason: .actionPerformed)
                    isShowingWorkoutExerciseSheet = true
                } label: {
                    HStack {
                        Image(systemName: "plus")
                        Text("Exercise")
                    }
                }
                .accessibilityLabel("Add")
                .disabled(lockedDays[selection.index] != nil)
            }
            #if compiler(>=6.4)
            if #available(iOS 27.0, *) {
                addExercise.visibilityPriority(.high)
            } else {
                addExercise
            }
            #else
            addExercise
            #endif
        }
        .task { pace = SetPace(learningFrom: modelContext) }
    }
}

private struct TemplateBuilderPreviewContent: View {
    @State private var draft = TemplateProgramDraft()

    var body: some View {
        TemplateBuilder(draft: $draft)
    }
}

#Preview("TemplateBuilder") {
    let scenario = PowerJackSeed.exercises()

    NavigationPreviewHost(modelContainer: scenario.container) {
        TemplateBuilderPreviewContent()
    }
}
