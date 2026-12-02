//
//  ExerciseSheet.swift
//  PowerJack
//
//  Opened by tapping the exercise name at the top of a workout: everything about the exercise itself.
//  The lifter's note for it on this day of the program, and its settings. What changes the workout
//  (swaps, supersets, skips) stays in the ••• menu.
//

import SwiftData
import SwiftUI
import TipKit

struct ExerciseSheet: View {
    let workoutExercise: WorkoutExercise

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var note: String

    init(workoutExercise: WorkoutExercise) {
        self.workoutExercise = workoutExercise
        _note = State(initialValue: workoutExercise.note ?? "")
    }

    private var exercise: Exercise? { workoutExercise.shownExercise }

    /// "Shows on Day 2 every week."
    private var noteFooter: String {
        "Shows on Day \((workoutExercise.workoutValue?.order ?? 0) + 1) every week."
    }

    var body: some View {
        NavigationStack {
            Form {
                noteSection

                if let exercise {
                    Section {
                        NavigationLink {
                            ExerciseDetailView(exercise: exercise)
                        } label: {
                            Label("Edit Exercise", systemImage: "pencil")
                        }
                    } footer: {
                        Text("Rep range, rest and more.")
                    }
                }
            }
            .navigationTitle(exercise?.exerciseName ?? "Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark", role: .confirm) { dismiss() }
                }
            }
        }
        // Closing the sheet any way keeps what was typed.
        .onDisappear(perform: saveNote)
        .onAppear { ExerciseSheetHint().invalidate(reason: .actionPerformed) }
        .traceScreen("Exercise Sheet")
    }

    @ViewBuilder
    private var noteSection: some View {
        if workoutExercise.canEditNote {
            Section {
                TextField("Cues, setup, anything to remember", text: $note, axis: .vertical)
                    .lineLimit(2...8)
                    .onChange(of: note) { _, newNote in
                        if newNote.count > ExerciseNote.maxLength {
                            note = String(newNote.prefix(ExerciseNote.maxLength))
                        }
                    }
            } header: {
                Text("Note")
            } footer: {
                Text(noteFooter)
            }
        } else if workoutExercise.substitute != nil {
            Section("Note") {
                Text("Notes stay with the planned exercise and are back next week.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func saveNote() {
        guard workoutExercise.canEditNote,
              note.trimmingCharacters(in: .whitespacesAndNewlines) != (workoutExercise.note ?? "") else { return }
        workoutExercise.setNote(note)
        modelContext.saveTraced("exercise note saved")
    }
}
