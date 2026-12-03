//
//  TravelEndDayPicker.swift
//  PowerJack
//
//  The day the program starts again, and what happens to a paused week that's partway done.
//  Shared by Travel Mode and Edit Travel.
//

import SwiftUI

struct TravelEndDayPicker: View {
    @Binding var endDay: Date

    /// Tomorrow at the earliest, eight weeks out at the latest.
    static func range(from date: Date = .now, calendar: Calendar = .current) -> ClosedRange<Date> {
        let today = calendar.startOfDay(for: date)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let latest = calendar.date(byAdding: .weekOfYear, value: 8, to: today) ?? tomorrow
        return tomorrow...latest
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutMetrics.compactSpacing) {
            DatePicker("Back on", selection: $endDay, in: Self.range(), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
            Text("Pick the day you want to be back on your normal program, not the day you get home.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// When the paused week is partway done: pick it up where it stopped, or skip the rest of it.
/// Shows nothing when there's nothing to skip (see `Program.canSkipRestOfPausedWeek`).
struct TravelResumeChoice: View {
    let program: Program
    @Binding var skipRestOfWeek: Bool

    var body: some View {
        if program.canSkipRestOfPausedWeek, let workout = program.resumeWorkout,
           let week = program.weekNumber(containing: workout) {
            VStack(spacing: 0) {
                TravelChoiceRow(title: "Pick up at Week \(week) · Day \(workout.order + 1)", isSelected: !skipRestOfWeek) {
                    skipRestOfWeek = false
                }
                Divider()
                    .padding(.leading)
                TravelChoiceRow(title: "Skip the rest of Week \(week)", isSelected: skipRestOfWeek) {
                    skipRestOfWeek = true
                }
            }
            .powerJackGroupedCard()
        }
    }
}

/// One answer to a Travel Mode question: a row that shows a checkmark when it's picked.
/// Callers put it on a grouped card.
struct TravelChoiceRow: View {
    @Environment(\.isEnabled) private var isEnabled

    let title: String
    var note: String? = nil
    var isSelected = false
    /// Shows a chevron, for a row that opens another screen.
    var opens = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(isEnabled ? .primary : .secondary)
                    if let note {
                        Text(note)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                }
                if opens {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension Date {
    /// "Tue, Dec 16"
    var travelDay: String { formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
    /// "Dec 16"
    var travelShortDay: String { formatted(.dateTime.month(.abbreviated).day()) }
}
