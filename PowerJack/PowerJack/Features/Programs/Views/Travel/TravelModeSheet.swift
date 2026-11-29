//
//  TravelModeSheet.swift
//  PowerJack
//
//  Turns on Travel Mode, one question per page. Phase 1 has break trips only: the program waits where
//  it is until the day the lifter picks.
//

import SwiftData
import SwiftUI

struct TravelModeSheet: View {
    let program: Program

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var page = Page.intro
    @State private var endDay = Calendar.current.date(byAdding: .weekOfYear, value: 1, to: Calendar.current.startOfDay(for: .now)) ?? .now
    @State private var skipRestOfWeek = false
    @State private var saveErrorMessage: String?

    enum Page {
        case intro, endDay, comingBack, training, summary
    }

    /// "When you're back" is only asked partway through a week.
    private var pages: [Page] {
        program.canSkipRestOfPausedWeek
            ? [.intro, .endDay, .comingBack, .training, .summary]
            : [.intro, .endDay, .training, .summary]
    }
    private var index: Int { pages.firstIndex(of: page) ?? 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: LayoutMetrics.sectionSpacing) {
                    ProgressView(value: Double(index + 1), total: Double(pages.count))
                        .accessibilityLabel("Step \(index + 1) of \(pages.count)")
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(LayoutMetrics.sectionSpacing)
                .animation(.default, value: page)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaBar(edge: .bottom, spacing: 0) {
                if page != .training {
                    Button(action: next) {
                        Text(page == .summary ? "Turn On" : "Continue")
                            .font(.title3)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.glassProminent)
                    .padding(LayoutMetrics.sectionSpacing)
                }
            }
            .navigationTitle("Travel Mode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if index > 0 {
                        Button("Back", systemImage: "chevron.backward") { page = pages[index - 1] }
                    } else {
                        Button("Cancel", systemImage: "xmark", role: .cancel) { dismiss() }
                    }
                }
            }
        }
        .saveErrorAlert($saveErrorMessage)
        .traceScreen("Travel Mode")
    }

    @ViewBuilder
    private var content: some View {
        switch page {
        case .intro:
            Image(systemName: "airplane")
                .font(.largeTitle)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            heading("Traveling?")
            Text("Travel Mode pauses your program and keeps you moving until you're back. Your program picks up where you left off.")
                .fixedSize(horizontal: false, vertical: true)
        case .endDay:
            heading("When should your program start again?")
            TravelEndDayPicker(endDay: $endDay)
        case .comingBack:
            heading("When you're back")
            TravelResumeChoice(program: program, skipRestOfWeek: $skipRestOfWeek)
        case .training:
            heading("Will you train while you're away?")
            TravelChoiceRow(title: "Yes, use a short travel plan", note: "Coming soon") {}
                .disabled(true)
                .powerJackGroupedCard()
            TravelChoiceRow(title: "No, I'll take a break") { page = .summary }
                .powerJackGroupedCard()
        case .summary:
            heading("Program paused until \(endDay.travelDay).")
            Text("We'll remind you the day before.")
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.title.bold())
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private func next() {
        guard index + 1 < pages.count else {
            turnOn()
            return
        }
        page = pages[index + 1]
    }

    private func turnOn() {
        guard program.startTrip(until: endDay, skipRestOfWeek: skipRestOfWeek) != nil else {
            dismiss()
            return
        }
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            saveErrorMessage = "Travel Mode couldn't be turned on. Please try again."
            return
        }
        // The day-before and welcome-back notices need permission.
        Task {
            await WorkoutReminders.shared.requestAuthorization()
            WorkoutReminders.shared.refresh()
        }
        dismiss()
    }
}
