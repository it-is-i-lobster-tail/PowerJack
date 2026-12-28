//
//  WatchWorkoutView.swift
//  PowerJackWatch
//
//  One page per exercise, with an overview for jumping to an exercise or finishing. Swiping moves between exercises;
//  logging an exercise's last set asks for its feedback, then moves on to the next one.
//  In a superset, logging a set moves to the exercise whose turn it is.
//

import SwiftData
import SwiftUI
import WatchKit

/// Sheets the workout presents for the exercise on screen.
private enum WorkoutSheet: Identifiable, Hashable {
    case overview
    case feedback(WorkoutExercise)
    case checkIn(WorkoutExercise)
    case confirmMax(WorkoutExercise)

    var id: Self { self }

    /// Answered already, here or on the iPhone, so the sheet has nothing left to ask.
    var isAnswered: Bool {
        switch self {
        case .overview: false
        case .feedback(let workoutExercise): !workoutExercise.needsFeedback
        case .checkIn(let workoutExercise): !workoutExercise.checkInPending
        case .confirmMax(let workoutExercise): !workoutExercise.needsLiftMaxConfirmation
        }
    }
}

struct WatchWorkoutView: View {
    private enum AfterDismiss: Equatable {
        case select(Int)
        case overview
        case finish
        case skipWorkout
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(WatchSync.self) private var sync

    let program: Program
    @Bindable var workout: Workout
    let onFinished: () -> Void
    /// Syncing deleted `workout`, the watch's copy of the day, once iCloud brought the iPhone's own row.
    let onGone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @Environment(\.scenePhase) private var scenePhase
    @State private var page: Int
    @ScaledMetric(relativeTo: .caption2) private var heartRateSize: CGFloat = 11
    @State private var sheet: WorkoutSheet?
    /// The sheet actually on screen, to notice one watchOS dropped (see `StuckSheet`).
    @State private var sheetShown: WorkoutSheet?
    @State private var menuExercise: WorkoutExercise?
    @State private var isPresentingMenu = false
    /// Opening another sheet waits until watchOS has dismissed the current one.
    @State private var afterDismiss: AfterDismiss?

    init(program: Program, workout: Workout, onFinished: @escaping () -> Void, onGone: @escaping () -> Void) {
        self.program = program
        self.workout = workout
        self.onFinished = onFinished
        self.onGone = onGone
        _page = State(initialValue: workout.currentExerciseIndex)
    }

    private var exercises: [WorkoutExercise] { workout.workoutExercises }

    private var exerciseOnScreen: WorkoutExercise? {
        exercises.indices.contains(page) ? exercises[page] : nil
    }

    /// What the exercise on screen waits to be asked: feedback, a check-in, its first max.
    private var questionsWaiting: [Bool]? {
        exerciseOnScreen.map { [$0.needsFeedback, $0.checkInPending, $0.needsLiftMaxConfirmation] }
    }

    var body: some View {
        // A deleted row can't be read, so nothing is drawn from it until the surviving row takes its place.
        if workout.isGone {
            Color.clear.onAppear(perform: onGone)
        } else {
            workoutPages
        }
    }

    private var workoutPages: some View {
        TabView(selection: $page) {
            ForEach(Array(exercises.enumerated()), id: \.element.id) { index, workoutExercise in
                WatchExerciseView(
                    workoutExercise: workoutExercise,
                    rest: workout.rest(shownOn: workoutExercise),
                    onSetLogged: { setLogged(on: workoutExercise) },
                    onShowActions: { showActions(for: workoutExercise) }
                )
                .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbarVisibility(.hidden, for: .navigationBar)
        .overlay {
            GeometryReader { geometry in
                HStack(spacing: 1) {
                    navigationButton("Back", symbol: "chevron.backward") { dismiss() }
                        .foregroundStyle(.tint)
                        .opacity(isLuminanceReduced ? 0 : 1)
                    // Only the label reads each new beat, so a reading redraws it alone, not the workout.
                    if WorkoutHeartRate.shared.hasReading {
                        WatchHeartRate(size: heartRateSize)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity)
                            .allowsHitTesting(false)
                    }
                }
                .padding(.leading, 2)
                .padding(.trailing, 49)
                .frame(width: geometry.size.width, alignment: .leading)
            }
            .ignoresSafeArea(.container, edges: .top)
        }
        .fullScreenCover(item: $menuExercise, onDismiss: menuDismissed) { exercise in
            WatchExerciseMenu(exercise: exercise, workout: workout) { edit, target in
                editExercise(edit, target: target, selected: exercise)
            } onSkipWorkout: {
                afterDismiss = .skipWorkout
                menuExercise = nil
            }
        }
        .sheet(item: $sheet, onDismiss: sheetDismissed) { presented in
            sheetContent(presented)
                .onAppear { sheetShown = presented }
                .onDisappear {
                    if sheetShown == presented { sheetShown = nil }
                }
        }
        .onAppear(perform: presentSheetIfNeeded)
        .onChange(of: workout.allExercisesFinished, initial: true) { _, finished in
            if finished, !isPresentingMenu, afterDismiss == nil {
                if sheet == nil {
                    sheet = .overview
                } else if sheet != .overview {
                    afterDismiss = .overview
                }
            }
        }
        .onChange(of: page) { presentSheetIfNeeded() }
        .onChange(of: questionsWaiting) { presentSheetIfNeeded() }
        .onChange(of: workout.currentSet?.workoutSet.id) { followSuperset() }
        // The iPhone answered the open sheet first: close it and move on, as if answered here.
        .onChange(of: sheet?.isAnswered == true) { _, isAnswered in
            if isAnswered { finishedSheet() }
        }
        // A sheet asked for while the app was covered comes back on wake.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { checkSheet() }
        }
        // Gives a sheet a moment to appear, then asks again if watchOS dropped it.
        .task(id: sheet) {
            guard sheet != nil else { return }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            if scenePhase == .active { checkSheet() }
        }
        .task(id: workout.currentRest?.endsAt) {
            await RestAlert.schedule(for: workout.currentRest)
        }
        // A hold logs itself when its time is up, then rest starts from its end.
        .task(id: workout.runningHold?.holdClock) {
            let workoutSet = workout.runningHold
            await HoldAlert.run(workoutSet?.holdClock) {
                guard let workoutSet else { return }
                sync.perform { $0.finishHold(on: workoutSet) }
            }
        }
        .task {
            // Keeps the app on screen and links it to the iPhone while the workout runs.
            await WorkoutMirroring.shared.begin()
        }
    }

    @ViewBuilder private func sheetContent(_ presented: WorkoutSheet) -> some View {
        switch presented {
        case .overview:
            WatchFinishView(
                workout: workout,
                selectedExercise: exerciseOnScreen,
                onSelectExercise: { index in
                    afterDismiss = .select(index)
                    sheet = nil
                },
                onSkipWarmups: { exercise in
                    if exercise.nextSet?.isWarmup == true, !exercise.checkInPending {
                        WKInterfaceDevice.current().play(.click)
                        sync.perform { $0.skipWarmups(of: exercise) }
                    }
                    sheet = nil
                },
                onFinish: finish
            )
        case .feedback(let workoutExercise):
            WatchFeedbackView(workoutExercise: workoutExercise) { finishedSheet() }
        case .checkIn(let workoutExercise):
            WatchCheckInView(workoutExercise: workoutExercise) { finishedSheet() }
        case .confirmMax(let workoutExercise):
            WatchConfirmMaxView(workoutExercise: workoutExercise) { finishedSheet() }
        }
    }

    private func showActions(for workoutExercise: WorkoutExercise) {
        isPresentingMenu = true
        menuExercise = workoutExercise
    }

    private func navigationButton(_ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 25.5, height: 25.5)
                .glassEffect(.regular.interactive(), in: .circle)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func editExercise(_ edit: WatchChange.ExerciseEdit, target: WorkoutExercise, selected: WorkoutExercise) {
        sync.perform { $0.edit(edit, of: target, in: program) }
        if let index = exercises.firstIndex(where: { $0 === selected }) {
            page = index
        }
    }

    private func menuDismissed() {
        isPresentingMenu = false
        if afterDismiss == .skipWorkout {
            sync.perform { $0.skip(workout, in: program) }
            WorkoutMirroring.shared.end()
            Task { await RestAlert.schedule(for: nil) }
            onFinished()
            return
        }
        if afterDismiss == .overview || workout.allExercisesFinished && exerciseOnScreen?.needsFeedback != true {
            afterDismiss = nil
            sheet = .overview
        } else if exerciseOnScreen?.needsFeedback == true {
            presentSheetIfNeeded()
        } else if exerciseOnScreen?.isDone == true {
            advance()
        } else {
            presentSheetIfNeeded()
        }
    }

    private func setLogged(on workoutExercise: WorkoutExercise) {
        save()
        if workoutExercise.needsFeedback {
            sheet = .feedback(workoutExercise)
        } else if workoutExercise.isDone {
            advance()
        }
    }

    /// In a superset, moves to the exercise whose turn it is once a set is logged, here or on the iPhone.
    /// After the round's last exercise that's back to the first, with the rest counting down.
    private func followSuperset() {
        guard
            !isPresentingMenu,
            sheet == nil,
            let exerciseOnScreen,
            let next = workout.currentSet?.workoutExercise,
            exerciseOnScreen.supersetPartners.contains(where: { $0 === next }),
            let index = exercises.firstIndex(where: { $0 === next })
        else { return }
        withAnimation {
            page = index
        }
    }

    /// Feedback, a check-in or a strength exercise's first max waits on the exercise on screen, e.g. after
    /// relaunching mid-workout.
    private func presentSheetIfNeeded() {
        guard !isPresentingMenu, sheet == nil, afterDismiss == nil, let exerciseOnScreen else { return }
        if exerciseOnScreen.needsFeedback {
            sheet = .feedback(exerciseOnScreen)
        } else if exerciseOnScreen.checkInPending {
            sheet = .checkIn(exerciseOnScreen)
        } else if exerciseOnScreen.needsLiftMaxConfirmation, workout.status == .active {
            sheet = .confirmMax(exerciseOnScreen)
        }
    }

    private func checkSheet() {
        switch StuckSheet.check(requested: sheet, shown: sheetShown, menuIsUp: isPresentingMenu) {
        case .none: break
        case .presentIfNeeded: presentSheetIfNeeded()
        case .recover: recoverStuckSheet()
        }
    }

    /// Clears a sheet watchOS never showed, then carries on as if it had closed, which asks for it again.
    private func recoverStuckSheet() {
        TraceLog.record(.watch, "Workout sheet was set but never appeared; asking again")
        if sheet == .overview, afterDismiss == nil {
            afterDismiss = .overview
        }
        sheet = nil
        Task {
            // onDismiss may already have run for the dropped sheet and asked for the next one.
            guard sheet == nil else { return }
            sheetDismissed()
        }
    }

    private func finishedSheet() {
        save()
        sheet = nil
        if afterDismiss != .finish, exerciseOnScreen?.isDone == true {
            afterDismiss = workout.allExercisesFinished ? .overview : .select(workout.currentExerciseIndex)
        }
    }

    private func advance() {
        withAnimation {
            page = workout.currentExerciseIndex
        }
    }

    /// Skips anything still unlogged and asks each partly logged exercise for its feedback, as the
    /// iPhone does, then moves the program on. Finishing a week plans the next one.
    private func finish() {
        afterDismiss = .finish
        sync.perform { $0.skipRemainingSets(of: workout) }
        sheet = nil
    }

    /// Runs as each sheet closes, to ask the next question while Finish Workout is waiting on feedback.
    private func sheetDismissed() {
        switch afterDismiss {
        case .finish:
            askFeedbackOrFinish()
        case .overview:
            afterDismiss = nil
            sheet = .overview
        case .select(let index):
            afterDismiss = nil
            page = index
            presentSheetIfNeeded()
        case .skipWorkout, nil:
            presentSheetIfNeeded()
        }
    }

    /// Asks the next unrated exercise's feedback, and finishes once none is left.
    private func askFeedbackOrFinish() {
        guard workout.status == .active else {
            afterDismiss = nil
            onFinished()
            return
        }
        if let unrated = exercises.first(where: \.needsFeedback) {
            // A sheet still closing comes back here when it's gone.
            if sheet == nil { sheet = .feedback(unrated) }
            return
        }
        afterDismiss = nil
        let loggedSets = !workout.completedSetsByMuscle.isEmpty
        sync.perform { $0.finish(workout, in: program) }
        if loggedSets { WKInterfaceDevice.current().play(.success) }
        WorkoutMirroring.shared.end(finished: true)
        Task { await RestAlert.schedule(for: nil) }
        onFinished()
    }

    private func save() {
        modelContext.saveTraced("watch workout")
    }
}

/// The live heart rate. A short dropout keeps its place, with a faint heart.
private struct WatchHeartRate: View {
    let size: CGFloat

    var body: some View {
        WorkoutHeartRateLabel(bpm: WorkoutHeartRate.shared.bpm, font: .system(size: size, weight: .medium))
    }
}
