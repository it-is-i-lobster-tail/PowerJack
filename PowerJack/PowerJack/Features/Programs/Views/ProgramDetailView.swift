//
//  ProgramDetailView.swift
//  PowerJack
//
//  Created on 6/28/26.
//

import SwiftUI
import SwiftData

struct ProgramDetailView: View {
    @Bindable var program: Program

    @Environment(ProgramsRouter.self) private var router
    @Environment(\.modelContext) private var modelContext
    @Query(filter: Program.ownRows) private var programs: [Program]
    @AppStorage(AppSettings.Key.developerTools) private var developerToolsEnabled = AppSettings.Default.developerTools
    @State private var isConfirmingProgressionUpdate = false
    @State private var isConfirmingResume = false
    @State private var saveErrorMessage: String?
    @State private var isShowingTravelMode = false
    @State private var editedTrip: Trip?

    /// Each early workout gets its own hint on Start Workout, shown until it starts.
    private var startWorkoutHint: (any Hint)? {
        guard let workout = program.nextWorkout, workout.status == .planned,
              let occasion = HintOccasion(weekNumber: program.weekNumber(containing: workout), workout: workout)
        else {
            return nil
        }
        switch occasion {
        case .weekOneDayOne, .weekOneDayTwo:
            return BaselineHint(occasion: occasion, ratesRepsInReserve: program.templateType.ratesRepsInReserve)
        case .weekTwoDayOne: return SwapExerciseHint()
        case .weekTwoDayTwo: return RestSettingsHint()
        case .weekThreeDayOne: return EditExercisesHint()
        }
    }

    /// "Week 5 of 8 · 50%" while the program runs, "Travel until Dec 16" on a trip, otherwise its status.
    private var subtitle: String {
        if let trip = program.currentTrip() {
            return "Travel until \(trip.end.travelShortDay)"
        }
        if let workout = program.nextWorkout, let week = program.weekNumber(containing: workout) {
            return "Week \(week) of \(program.programLengthWeeks) · \(program.percentFinished)%"
        }
        return "\(program.status.rawValue.localizedCapitalized) · \(program.percentFinished)%"
    }

    /// Developer Tools can run a stopped program again, to test its progression after training elsewhere.
    private var canResume: Bool { developerToolsEnabled && program.canResume }

    /// The program that stops when this one resumes.
    private var runningProgram: Program? {
        programs.active.flatMap { $0 === program ? nil : $0 }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: LayoutMetrics.sectionSpacing) {
                // On a training trip, Up Next is the travel plan's workout.
                if let nextWorkout = program.workoutToStart() {
                    ProgramUpNext(program: program, workout: nextWorkout, startHint: startWorkoutHint)
                } else if let trip = program.currentTrip() {
                    TravelBreakCard(trip: trip)
                } else {
                    EmptyStateView(
                        title: program.status == .complete ? "Program complete" : "No upcoming workouts",
                        systemImage: "checkmark.circle"
                    )
                }

                ProgramProgressGrid(program: program)
            }
            .padding(.horizontal, LayoutMetrics.sectionSpacing)
            .padding(.bottom, LayoutMetrics.sectionSpacing)
        }
        .navigationTitle(program.templateName)
        .navigationSubtitle(subtitle)
        // Set here, not inherited, so a rebuild that opens straight onto this page keeps it.
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // A finished program has no days ahead to edit.
            if program.nextWorkout != nil || canResume {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if canResume {
                            Button("Resume Program", systemImage: "play") { isConfirmingResume = true }
                        }
                        if let workout = program.nextWorkout, workout.status == .active {
                            Button(
                                workout.isPaused ? "Resume Workout" : "Pause Workout",
                                systemImage: workout.isPaused ? "play" : "pause"
                            ) {
                                togglePause(workout)
                            }
                        }
                        if let trip = program.currentTrip() {
                            Button("Edit Travel", systemImage: "airplane") { editedTrip = trip }
                        } else if program.canStartTrip() {
                            // Shown during a workout too: the sheet says what's left of it will be skipped.
                            Button("Travel Mode", systemImage: "airplane") { isShowingTravelMode = true }
                        }
                        // Pushed through the router like every other Programs screen.
                        if program.nextWorkout != nil {
                            Button("Edit Days", systemImage: "square.and.pencil") {
                                router.showEditDays(program)
                            }
                        }
                        if developerToolsEnabled && program.canResetProgression {
                            Button("Force Update Progression", systemImage: "arrow.clockwise") {
                                isConfirmingProgressionUpdate = true
                            }
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis")
                    }
                }
            }
        }
        .alert("Force Update Progression?", isPresented: $isConfirmingProgressionUpdate) {
            Button("Force Update", role: .destructive, action: forceUpdateProgression)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Workouts you haven't started this week get fresh sets, reps and weights from your ratings. Any changes you made to them will be replaced.")
        }
        .alert("Resume \(program.templateName)?", isPresented: $isConfirmingResume) {
            Button(runningProgram == nil ? "Resume" : "Stop and Resume", action: resumeProgram)
            Button("Cancel", role: .cancel) {}
        } message: {
            if let runningProgram {
                Text("\(runningProgram.templateName) stops so this program can pick up where it left off. Logged workouts are kept, and you can resume it later the same way.")
            } else {
                Text("It picks up where it left off. Logged workouts are kept.")
            }
        }
        .saveErrorAlert($saveErrorMessage)
        .sheet(isPresented: $isShowingTravelMode) {
            TravelModeSheet(program: program)
        }
        .sheet(item: $editedTrip) { trip in
            EditTravelSheet(program: program, trip: trip) { travel in
                editedTrip = nil
                router.showEditDays(travel)
            }
        }
        // A trip whose end day came picks the program up, skipping the rest of its week if asked.
        .onAppear(perform: endFinishedTrips)
    }

    private func endFinishedTrips() {
        program.endFinishedTrips()
        if modelContext.hasChanges { modelContext.saveTraced("trip ended") }
    }

    /// A paused workout's clock stands still until Resume Workout or the next logged set.
    /// Pausing also ends the workout in Health and the Live Activity; resuming starts both again.
    private func togglePause(_ workout: Workout) {
        if workout.isPaused {
            workout.resume()
        } else {
            workout.pause()
        }
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            saveErrorMessage = "The workout couldn't be paused or resumed. Please try again."
            return
        }
        // The Live Activity follows the workout on its own (see `activityState`).
        if workout.isPaused {
            WorkoutMirroring.shared.endWatchWorkout()
        } else {
            WorkoutMirroring.shared.openOnWatch()
        }
    }

    /// Only one program runs, so the running one stops first, as it does when a new program starts.
    private func resumeProgram() {
        if let runningProgram {
            runningProgram.stop()
            runningProgram.stopAndCascade()
        }
        program.resume()
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            saveErrorMessage = "The program couldn't be resumed. Please try again."
        }
    }

    private func forceUpdateProgression() {
        program.resetProgression()
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            saveErrorMessage = "Progression couldn't be updated. Please try again."
        }
    }
}

#Preview("ProgramDetailView") {
    let scenario = PowerJackSeed.weekOneProgress()

    NavigationPreviewHost(modelContainer: scenario.container) {
        ProgramDetailView(program: scenario.program)
    }
}
