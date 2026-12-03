//
//  TemplateWorkoutBuilder.swift
//  PowerJack
//

import SwiftData
import SwiftUI
import TipKit

struct TemplateWorkoutBuilder: View {
    
    @Binding var templateWorkoutDraft: TemplateWorkoutDraft
    var loggedExercises: Set<UUID> = []
    /// The day's last exercise stays, with a note saying why.
    var keepsOneExercise = false
    
    let handleEdit: (Exercise) -> Void

    @State private var isExplainingLastExercise = false

    /// The exercise waiting to be added to a superset, once the day has one to choose from.
    @State private var exerciseToSuperset: TemplateExerciseBlock?
    /// The superset open in its own list, to reorder or take one out.
    @State private var supersetToEdit: UUID?
    /// The exercise being swapped for another, in the same spot.
    @State private var exerciseToChange: TemplateExerciseDraft?
    /// The cardio step whose run is being changed.
    @State private var cardioToEdit: TemplateExerciseDraft?
    
    var body: some View {
        // No NavigationStack of its own: Edit Days shows this inside the Programs stack, whose typed
        // path a nested stack breaks (a crash from a link, or a pop to the list from the router).
        List {
            ForEach(templateWorkoutDraft.blocks) { block in
                blockRow(block)
                    .padding(.horizontal, 15)
                    .listRowSeparator(.hidden, edges: .all)
                    .listRowBackground(Color.clear)
                    .listRowInsets(
                        EdgeInsets(
                            top: 4,
                            leading: 0,
                            bottom: 4,
                            trailing: 0
                        )
                    )
            }
            .onMove { source, destination in
                templateWorkoutDraft.moveBlocks(
                    from: source,
                    to: destination
                )
            }
        }
        .padding(.vertical, 8)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .animation(.default, value: templateWorkoutDraft.templateExerciseDrafts)
        // Not interactive: interactive glass under a List takes the taps meant for revealed swipe buttons.
        .powerJackGlassCard()
        .alert("A Day Needs an Exercise", isPresented: $isExplainingLastExercise) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Add another exercise before you remove this one. To take the day off, skip its workout instead.")
        }
        .sheet(
            isPresented: Binding(
                get: { supersetToEdit != nil },
                set: { if !$0 { supersetToEdit = nil } }
            )
        ) {
            if let supersetToEdit {
                SupersetEditor(
                    templateWorkoutDraft: $templateWorkoutDraft,
                    supersetID: supersetToEdit,
                    loggedExercises: loggedExercises
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
        .sheet(item: $exerciseToChange) { changing in
            ChangeExercisePicker(current: changing.exercise) { exercise in
                templateWorkoutDraft.changeExercise(changing.id, to: exercise)
            }
        }
        .sheet(item: $cardioToEdit) { editing in
            NavigationStack {
                CardioPlanForm(plan: editing.cardio, saveTitle: "Save") { plan in
                    templateWorkoutDraft.setCardio(editing.id, to: plan)
                    cardioToEdit = nil
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { cardioToEdit = nil }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    @ViewBuilder
    private func blockRow(_ block: TemplateExerciseBlock) -> some View {
        if block.isSuperset {
            // Tap to open the superset's own list. Swipe either way to unstack it,
            // so a swipe right on a superset never goes back a screen.
            Button {
                supersetToEdit = block.exercises[0].supersetID
            } label: {
                SupersetBuilder(
                    letter: templateWorkoutDraft.supersetLetter(for: block),
                    color: SupersetStyle.color(at: templateWorkoutDraft.supersetIndex(for: block)),
                    exercises: block.exercises.map(\.exercise),
                    logged: block.exercises.map { loggedExercises.contains($0.id) }
                )
                .contentShape(.rect)
            }
                .buttonStyle(.plain)
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                    unstackButton(block)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    unstackButton(block)
                }
        } else if block.exercises[0].exercise.isCardio {
            // A run in Wind Run: tap to change it. It can't join a superset or be swapped for a lift.
            let templateExerciseDraft = block.exercises[0]
            let isLogged = loggedExercises.contains(templateExerciseDraft.id)
            Button {
                cardioToEdit = templateExerciseDraft
            } label: {
                CardioTemplateLabel(plan: templateExerciseDraft.cardio, isLogged: isLogged)
                    .powerJackGlassPanel()
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(isLogged)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if !isLogged { trashButton(templateExerciseDraft) }
            }
        } else {
            let templateExerciseDraft = block.exercises[0]
            let isLogged = loggedExercises.contains(templateExerciseDraft.id)
            TemplateExerciseBuilder(exercise: templateExerciseDraft.exercise, isLogged: isLogged)
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    rowActions(block, isLogged: isLogged, edge: .leading)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    rowActions(block, isLogged: isLogged, edge: .trailing)
                }
                // On the row, so the popup points at the exercise that was swiped.
                .confirmationDialog(
                    "Add to Superset",
                    isPresented: Binding(
                        get: { exerciseToSuperset?.id == block.id },
                        set: { if !$0 { exerciseToSuperset = nil } }
                    ),
                    titleVisibility: .visible
                ) {
                    supersetChoices(for: block)
                } message: {
                    if !templateWorkoutDraft.canStartSuperset {
                        Text(SupersetStyle.limitNote)
                    }
                }
        }
    }

    private func rowActions(_ block: TemplateExerciseBlock, isLogged: Bool, edge: HorizontalEdge) -> some View {
        let templateExerciseDraft = block.exercises[0]
        return ForEach(ExerciseRowAction.actions(isLogged: isLogged, from: edge), id: \.self) { action in
            switch action {
            case .superset: supersetButton(block)
            case .edit: editButton(templateExerciseDraft)
            case .change: changeButton(templateExerciseDraft)
            case .trash: trashButton(templateExerciseDraft)
            }
        }
    }

    private func supersetButton(_ block: TemplateExerciseBlock) -> some View {
        Button {
            superset(block)
        } label: {
            SwipeActionLabel("Superset", systemImage: "link")
        }
        .tint(.indigo)
    }

    private func editButton(_ templateExerciseDraft: TemplateExerciseDraft) -> some View {
        Button {
            handleEdit(templateExerciseDraft.exercise)
        } label: {
            SwipeActionLabel("Edit", systemImage: "pencil")
        }
        .tint(.blue)
    }

    private func changeButton(_ templateExerciseDraft: TemplateExerciseDraft) -> some View {
        Button {
            exerciseToChange = templateExerciseDraft
        } label: {
            SwipeActionLabel("Change", systemImage: "slider.horizontal.3")
        }
        .tint(.orange)
    }

    private func trashButton(_ templateExerciseDraft: TemplateExerciseDraft) -> some View {
        Button {
            if keepsOneExercise && templateWorkoutDraft.templateExerciseDrafts.count == 1 {
                isExplainingLastExercise = true
            } else {
                templateWorkoutDraft.removeTemplateExercises(at: IndexSet(integer: templateExerciseDraft.order))
            }
        } label: {
            SwipeActionLabel("Trash", systemImage: "trash")
        }
        .tint(.red)
    }

    /// The first superset starts straight away. After that, the lifter picks one to join or starts another.
    private func superset(_ block: TemplateExerciseBlock) {
        SupersetHint().invalidate(reason: .actionPerformed)
        if templateWorkoutDraft.supersets.isEmpty {
            templateWorkoutDraft.startSuperset(with: block)
        } else {
            exerciseToSuperset = block
        }
    }

    @ViewBuilder
    private func supersetChoices(for block: TemplateExerciseBlock) -> some View {
        ForEach(templateWorkoutDraft.supersets) { superset in
            Button("Add to \(templateWorkoutDraft.supersetLetter(for: superset))") {
                templateWorkoutDraft.add(block, to: superset)
            }
        }
        if templateWorkoutDraft.canStartSuperset {
            Button("New Superset") {
                templateWorkoutDraft.startSuperset(with: block)
            }
        }
    }
}

extension TemplateWorkoutBuilder {
    private func unstackButton(_ block: TemplateExerciseBlock) -> some View {
        Button {
            templateWorkoutDraft.unstack(block)
        } label: {
            SwipeActionLabel("Unstack", systemImage: "square.split.1x2")
        }
        .tint(.gray)
    }
}
