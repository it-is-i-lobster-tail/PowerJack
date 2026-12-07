//
//  ExerciseNoteSheet.swift
//  PowerJack
//
//  Writes the lifter's note for an exercise on this day of the program (see `ExerciseNote`).
//

import SwiftData
import SwiftUI

struct ExerciseNoteSheet: View {
    let workoutExercise: WorkoutExercise

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var text: String
    @State private var saveErrorMessage: String?
    @FocusState private var isFocused: Bool

    init(workoutExercise: WorkoutExercise) {
        self.workoutExercise = workoutExercise
        _text = State(initialValue: workoutExercise.note ?? "")
    }

    private var hasNote: Bool { workoutExercise.note != nil }

    private var hasChanges: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines) != (workoutExercise.note ?? "")
    }

    /// "Shows on Day 2 every week."
    private var footer: String {
        let day = (workoutExercise.workoutValue?.homeOrder ?? 0) + 1
        return "Shows on Day \(day) every week."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Cues, setup, anything to remember", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($isFocused)
                        .onChange(of: text) { _, newText in
                            if newText.count > ExerciseNote.maxLength {
                                text = String(newText.prefix(ExerciseNote.maxLength))
                            }
                        }
                } footer: {
                    Text(footer)
                }

                if hasNote {
                    Section {
                        Button("Delete Note", role: .destructive) { save("") }
                    }
                }
            }
            .navigationTitle(workoutExercise.exercise?.exerciseName ?? "Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark", role: .confirm) { save(text) }
                        .disabled(!hasChanges)
                }
            }
        }
        // One height, so the keyboard coming up doesn't resize the sheet and eat the first tap on Cancel or Save.
        .presentationDetents([.large])
        .onAppear { isFocused = true }
        .saveErrorAlert($saveErrorMessage)
        .traceScreen("Exercise Note")
    }

    private func save(_ newText: String) {
        workoutExercise.setNote(newText)
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            saveErrorMessage = "Your note couldn't be saved. Please try again."
            return
        }
        dismiss()
    }
}
