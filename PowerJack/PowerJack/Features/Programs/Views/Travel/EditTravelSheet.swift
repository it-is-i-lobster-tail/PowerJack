//
//  EditTravelSheet.swift
//  PowerJack
//
//  Changes the current trip's end day, or ends it now so the program picks up today.
//

import SwiftData
import SwiftUI

struct EditTravelSheet: View {
    let program: Program
    let trip: Trip

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var endDay: Date
    @State private var skipRestOfWeek: Bool
    @State private var isConfirmingEnd = false
    @State private var saveErrorMessage: String?

    init(program: Program, trip: Trip) {
        self.program = program
        self.trip = trip
        _endDay = State(initialValue: trip.end)
        _skipRestOfWeek = State(initialValue: trip.skipsRestOfWeek)
    }

    private var hasChanges: Bool {
        !Calendar.current.isDate(endDay, inSameDayAs: trip.end) || skipRestOfWeek != trip.skipsRestOfWeek
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: LayoutMetrics.sectionSpacing) {
                    Text("Change End Day")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    TravelEndDayPicker(endDay: $endDay)
                    if program.canSkipRestOfPausedWeek {
                        Text("When you're back")
                            .font(.headline)
                        TravelResumeChoice(program: program, skipRestOfWeek: $skipRestOfWeek)
                    }

                    Button("End Travel Now", role: .destructive) { isConfirmingEnd = true }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .powerJackGroupedCard()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(LayoutMetrics.sectionSpacing)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle("Edit Travel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark", role: .confirm) {
                        save { trip.change(end: Calendar.current.startOfDay(for: endDay), skipRestOfWeek: skipRestOfWeek) }
                    }
                    .disabled(!hasChanges)
                }
            }
            .confirmationDialog("End travel now?", isPresented: $isConfirmingEnd, titleVisibility: .visible) {
                Button("End Travel Now", role: .destructive) {
                    save { program.endTripNow(trip) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your program picks up today.")
            }
        }
        .saveErrorAlert($saveErrorMessage)
        .traceScreen("Edit Travel")
    }

    private func save(_ change: () -> Void) {
        change()
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            saveErrorMessage = "Your travel couldn't be changed. Please try again."
            return
        }
        dismiss()
    }
}
