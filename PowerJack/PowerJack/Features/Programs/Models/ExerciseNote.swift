//
//  ExerciseNote.swift
//  PowerJack
//
//  The lifter's own note on one exercise on one day of a program, like "Belt on, pause at the bottom" on
//  Day 2's back squat. It shows on that day every week while the day still has that exercise, so a
//  changed exercise hides it and changing back shows it again. A one-time substitute hides it for that
//  workout only, and a travel plan's days show none. A new program starts with no notes.
//

import Foundation
import SwiftData

@Model
final class ExerciseNote {
    // Defaults, optionals and no stored enums keep the model CloudKit-ready and readable by older versions.
    /// The day's place in its week (`Workout.order`), the same every week.
    var dayValue: Int = 0
    /// Which exercise the note is for (see `ExerciseNote.key(for:)`).
    var exerciseKeyValue: String = ""
    var textValue: String = ""
    var syncIDValue: UUID?
    var programValue: Program?

    static let maxLength = 200

    init(day: Int, exerciseKey: String, text: String) {
        self.dayValue = day
        self.exerciseKeyValue = exerciseKey
        self.textValue = text
        self.syncIDValue = UUID()
    }

    var text: String { textValue }

    /// Catalog exercises use their permanent ID. One the lifter made uses when it was made, which syncs
    /// with it and never changes, unlike its name.
    static func key(for exercise: Exercise) -> String {
        exercise.catalogID ?? "user.\(exercise.createdAtValue.timeIntervalSinceReferenceDate)"
    }
}

extension Program {
    var exerciseNotes: [ExerciseNote] { exerciseNotesValue ?? [] }
}

extension WorkoutExercise {
    /// The program that keeps this row's note: the one its day belongs to. A travel plan keeps none.
    private var noteProgram: Program? {
        guard let program = workoutValue?.programWeekValue?.programValue, !program.isTravel else { return nil }
        return program
    }

    /// The note this row's day keeps for its planned exercise.
    private var storedNote: ExerciseNote? {
        guard let program = noteProgram, let day = workoutValue?.homeOrder, let exercise else { return nil }
        let key = ExerciseNote.key(for: exercise)
        return program.exerciseNotes.first { $0.dayValue == day && $0.exerciseKeyValue == key }
    }

    /// A note can be written on a program's own lifting days, for the exercise planned there.
    var canEditNote: Bool {
        noteProgram != nil && exercise != nil && !isCardio && substitute == nil
    }

    /// The note to show above the sets. A one-time substitute is a different exercise, so it shows none.
    var note: String? {
        guard substitute == nil, let text = storedNote?.text, !text.isEmpty else { return nil }
        return text
    }

    /// Saves `text` as the note for this exercise on this day of the program. Empty text deletes it.
    func setNote(_ text: String) {
        guard canEditNote, let program = noteProgram, let day = workoutValue?.homeOrder, let exercise else { return }
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(ExerciseNote.maxLength))
        if let existing = storedNote {
            if trimmed.isEmpty {
                program.exerciseNotesValue?.removeAll { $0 === existing }
                modelContext?.delete(existing)
            } else {
                existing.textValue = trimmed
            }
        } else if !trimmed.isEmpty {
            let note = ExerciseNote(day: day, exerciseKey: ExerciseNote.key(for: exercise), text: trimmed)
            program.exerciseNotesValue = program.exerciseNotes + [note]
        }
        TraceLog.record(.workout, "\(trimmed.isEmpty ? "Removed" : "Saved") a note on \(traceDescription)")
    }
}
