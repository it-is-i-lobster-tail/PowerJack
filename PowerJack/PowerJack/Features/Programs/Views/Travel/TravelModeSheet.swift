//
//  TravelModeSheet.swift
//  PowerJack
//
//  Turns on Travel Mode, one question per page. A break pauses the program until the day the lifter
//  picks. A travel plan also asks for the equipment, time and days, then shows the days built for them
//  to review before turning it on. The days can be changed by hand in the template editor.
//

import SwiftData
import SwiftUI

struct TravelModeSheet: View {
    let program: Program
    /// "Add a run?" is offered only with Wind Run on this iPhone.
    let windRunInstalled: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var exercises: [Exercise]
    @AppStorage(EquipmentChoice.storageKey) private var storedGym = ""
    @AppStorage(AppSettings.Key.weightUnit) private var weightUnit = WeightUnit.deviceDefault
    @State private var page = Page.intro
    @State private var endDay = Calendar.current.date(byAdding: .weekOfYear, value: 1, to: Calendar.current.startOfDay(for: .now)) ?? .now
    @State private var skipRestOfWeek = false
    @State private var trains = false
    /// Nil until the lifter picks, so no row shows a checkmark before they do.
    @State private var equipment: TravelEquipment?
    @State private var minutes = 30
    @State private var daysPerWeek = 3
    @State private var addsRun = false
    /// The built days, nil when the equipment can't fill one.
    @State private var plan: TravelPlan?
    /// The plan's days in the template editor's draft, with any change made by hand. Rebuild starts it over.
    @State private var days: TemplateProgramDraft?
    /// The day open in the template editor, by index.
    @State private var editedDay: Int?
    /// How many times Rebuild was tapped.
    @State private var turn = 0
    @State private var saveErrorMessage: String?
    /// Read once, so the warning doesn't vanish if the watch logs a set while the sheet is open.
    @State private var hasWorkoutUnderway: Bool

    init(program: Program, windRunInstalled: Bool = PowerJackRunBridge.isWindRunInstalled) {
        self.program = program
        self.windRunInstalled = windRunInstalled
        _hasWorkoutUnderway = State(initialValue: program.workoutUnderway != nil)
    }

    enum Page {
        case intro, endDay, comingBack, training, equipment, schedule, review, summary
    }

    /// The most days a week this trip can train (see `TravelPlanBuilder.mostDaysPerWeek`).
    private var mostDays: Int {
        TravelPlanBuilder.mostDaysPerWeek(workoutsPerWeek: program.workoutsPerWeek, from: .now, to: endDay)
    }

    /// One day a week up to the most this trip can train.
    private var dayOptions: [Int] { mostDays > 0 ? Array(1...mostDays) : [] }

    /// "When you're back" is only asked partway through a week. A travel plan asks three more pages.
    private var pages: [Page] {
        let start: [Page] = program.canSkipRestOfPausedWeek ? [.intro, .endDay, .comingBack, .training] : [.intro, .endDay, .training]
        return start + (trains ? [.equipment, .schedule, .review] : [.summary])
    }
    private var index: Int { pages.firstIndex(of: page) ?? 0 }

    /// Tapping a row answers these pages, so they have no Continue.
    private var answersByTap: Bool { page == .training || page == .equipment }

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
                if !answersByTap {
                    Button(action: next) {
                        Text(page == .summary || page == .review ? "Turn On" : "Continue")
                            .font(.title3)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(page == .review && plan == nil)
                    .padding(LayoutMetrics.sectionSpacing)
                }
            }
            .navigationTitle("Travel Mode")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $editedDay) { day in
                if let days = Binding($days) {
                    // The same editor as a template's days. A day keeps at least one exercise.
                    TemplateBuilder(draft: days, keepsOneExercisePerDay: true, firstDay: day)
                }
            }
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
            skipWarning
        case .endDay:
            heading("When should your program start again?")
            TravelEndDayPicker(endDay: $endDay)
        case .comingBack:
            heading("When you're back")
            TravelResumeChoice(program: program, skipRestOfWeek: $skipRestOfWeek)
        case .training:
            heading("Will you train while you're away?")
            TravelChoiceRow(title: "Yes, use a short travel plan", note: mostDays > 0 ? nil : "Not enough days away") {
                trains = true
                daysPerWeek = min(daysPerWeek, mostDays)
                page = .equipment
            }
            .disabled(mostDays == 0)
            .powerJackGroupedCard()
            TravelChoiceRow(title: "No, I'll take a break") {
                trains = false
                page = .summary
            }
            .powerJackGroupedCard()
        case .equipment:
            heading("What equipment will you have?")
            VStack(spacing: 0) {
                ForEach(TravelEquipment.allCases) { option in
                    if option != TravelEquipment.allCases.first {
                        Divider()
                            .padding(.leading)
                    }
                    TravelChoiceRow(title: option.title, note: option.hint, isSelected: option == equipment) {
                        equipment = option
                        page = .schedule
                    }
                }
            }
            .powerJackGroupedCard()
        case .schedule:
            heading("How long can you train?")
            Picker("How long can you train?", selection: $minutes) {
                ForEach(TemplateRequest.travelSessionLengths, id: \.self) { Text("\($0) min").tag($0) }
            }
            .pickerStyle(.segmented)
            heading("Days per week?")
                .padding(.top, LayoutMetrics.compactSpacing)
            Picker("Days per week?", selection: $daysPerWeek) {
                ForEach(dayOptions, id: \.self) { Text("\($0)").tag($0) }
            }
            .pickerStyle(.segmented)
            if offersRun {
                Toggle(isOn: $addsRun) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Add a run?")
                        Text(runNote)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 10)
                .powerJackGroupedCard()
                .padding(.top, LayoutMetrics.compactSpacing)
            }
        case .review:
            review
        case .summary:
            heading("Program paused until \(endDay.travelDay).")
            Text("We'll remind you the day before.")
                .fixedSize(horizontal: false, vertical: true)
            skipWarning
        }
    }

    /// Turning on Travel Mode skips what's left of a workout underway, so the lifter hears it first.
    @ViewBuilder
    private var skipWarning: some View {
        if hasWorkoutUnderway {
            Label(Self.skipWarningText, systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    static let skipWarningText = "Anything left in your current workout will be skipped."

    /// The built days, like Build for Me's: each day's exercises and sets, with Edit and Rebuild.
    /// Tapping a day opens it in the template editor.
    @ViewBuilder
    private var review: some View {
        let weeks = Trip.weeks(from: .now, to: endDay)
        heading("Your travel plan")
        Text("\(weeks == 1 ? "1 week" : "\(weeks) weeks") · \(daysPerWeek == 1 ? "1 day" : "\(daysPerWeek) days") a week · \(minutes) min")
            .foregroundStyle(.secondary)
        if let days {
            ForEach(Array(days.templateWorkoutDrafts.enumerated()), id: \.offset) { index, day in
                Button {
                    editedDay = index
                } label: {
                    dayCard(day, number: index + 1)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the day to change its exercises.")
            }
            HStack {
                Button("Edit", systemImage: "square.and.pencil") { editedDay = 0 }
                Button("Rebuild", systemImage: "arrow.clockwise", action: rebuild)
            }
            .buttonStyle(.bordered)
            .frame(maxWidth: .infinity)
            skipWarning
        } else {
            Label("There isn't enough to fill a day with this equipment. Go back and pick more.", systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
    }

    /// A day's exercises with their sets, and its run.
    private func dayCard(_ day: TemplateWorkoutDraft, number: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Day \(number)")
                    .font(.headline)
                Spacer()
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            ForEach(day.templateExerciseDrafts) { entry in
                HStack {
                    if let run = entry.cardio {
                        Label("Run", systemImage: "figure.run")
                        Spacer()
                        Text(run.minutes.map { "\($0) min" } ?? run.title(unit: weightUnit))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    } else {
                        Text(entry.exercise.exerciseName)
                        Spacer()
                        Text("\(WorkoutExercise.initialSets) sets")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .font(.subheadline)
            }
        }
        .padding(LayoutMetrics.sectionSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .powerJackGroupedCard()
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.title.bold())
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var builder: TravelPlanBuilder {
        TravelPlanBuilder(program: program, equipment: equipment ?? .hotel, minutes: minutes, daysPerWeek: daysPerWeek,
                          exercises: exercises, gym: EquipmentChoice(stored: storedGym), addsRun: offersRun && addsRun)
    }

    /// A run needs Wind Run and 30 minutes or more.
    private var offersRun: Bool {
        windRunInstalled && minutes >= TravelPlanBuilder.shortestWithRun
    }

    /// "15 min in Wind Run at the end of 2 days"
    private var runNote: String {
        let days = TravelPlanBuilder.runDays(forDaysPerWeek: daysPerWeek).count
        let minutes = TravelPlanBuilder.runMinutes(forSession: minutes)
        return "\(minutes) min in Wind Run at the end of \(days == 1 ? "1 day" : "\(days) days") a week"
    }

    private func next() {
        guard index + 1 < pages.count else {
            turnOn()
            return
        }
        if page == .schedule {
            turn = 0
            plan = builder.build()
            days = plan?.draft(in: modelContext)
        }
        page = pages[index + 1]
    }

    /// The next stand-ins and new extras, keeping the lifter's own lifts.
    private func rebuild() {
        turn += 1
        withAnimation {
            plan = builder.build(turn: turn, after: plan)
            days = plan?.draft(in: modelContext)
        }
    }

    private func turnOn() {
        let skipsWorkout = program.workoutUnderway != nil
        let started: Trip? = if trains, let plan, let equipment {
            program.startTrainingTrip(until: endDay, skipRestOfWeek: skipRestOfWeek, plan: plan, days: days,
                                      equipment: equipment, minutes: minutes)
        } else {
            program.startTrip(until: endDay, skipRestOfWeek: skipRestOfWeek)
        }
        guard started != nil else {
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
        // The skipped workout is over, as when it's paused: the watch lets go of it too.
        // The Live Activity follows the workout on its own.
        if skipsWorkout {
            WorkoutMirroring.shared.endWatchWorkout()
        }
        // The two travel notices need permission, and so do reminders for travel workouts.
        Task {
            await WorkoutReminders.shared.requestAuthorization()
            WorkoutReminders.shared.refresh()
        }
        dismiss()
    }
}
