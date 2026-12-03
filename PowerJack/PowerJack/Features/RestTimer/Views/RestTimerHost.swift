//
//  RestTimerHost.swift
//  PowerJack
//
//  Shows the active workout's rest in the in-app island, buzzes as it ends, keeps the Live Activity
//  on its current set, and has the voice say the next set when the rest ends.
//

import AudioToolbox
import SwiftData
import SwiftUI
import TipKit

struct WorkoutHeaderRest {
    let period: RestPeriod
    let onTap: () -> Void
}

extension EnvironmentValues {
    @Entry var workoutHeaderRest: WorkoutHeaderRest? = nil
    /// The timed set's hold running in the workout, shown in the header pill.
    @Entry var workoutHeaderHold: HoldClock? = nil
    @Entry var restIslandHeight: CGFloat = 0
}

extension View {
    /// Adds the rest timer for the active program's current workout.
    func restTimer(inWorkoutHeader: Bool, onOpenCurrentExercise: @escaping () -> Void) -> some View {
        modifier(RestTimerHost(inWorkoutHeader: inWorkoutHeader, onOpenCurrentExercise: onOpenCurrentExercise))
    }
}

private struct RestTimerHost: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @Query(filter: Program.ownRows) private var programs: [Program]

    @AppStorage(AppSettings.Key.inAppRestTimer)
    private var showsInAppTimer = AppSettings.Default.inAppRestTimer
    @AppStorage(AppSettings.Key.restLiveActivity)
    private var showsLiveActivity = AppSettings.Default.restLiveActivity
    @AppStorage(AppSettings.Key.restVoice)
    private var speaksRestEnd = AppSettings.Default.restVoice

    @State private var isExpanded = false
    /// Refreshed when a rest starts and when its "Start set" window runs out.
    @State private var clock = Date.now

    let inWorkoutHeader: Bool
    let onOpenCurrentExercise: () -> Void

    /// The workout's rest timer state, worked out once each time the screen updates.
    private struct Now {
        var hint: RestTimerHint?
        var rest: RestPeriod?
        var islandRest: RestPeriod?
        var callout: RestCallout?
        var liveActivity: LiveActivityInput
        var hold: HoldClock?
    }

    private func now() -> Now {
        let activeProgram = programs.active
        let workout = activeProgram?.nextWorkout
        let rest = workout?.currentRest
        var hint: RestTimerHint?
        if let activeProgram, let workout,
           let occasion = HintOccasion(weekNumber: activeProgram.weekNumber(containing: workout), workout: workout),
           occasion.showsWorkoutBasics {
            hint = RestTimerHint(occasion: occasion)
        }
        return Now(
            hint: hint,
            rest: rest,
            islandRest: showsInAppTimer && rest.map { !$0.isExpired(at: clock) } == true ? rest : nil,
            callout: speaksRestEnd ? workout?.restCallout : nil,
            liveActivity: LiveActivityInput(
                state: workout?.activityState(),
                workoutTitle: workout.flatMap { activeProgram?.activityTitle(for: $0) },
                isEnabled: showsLiveActivity,
                isAppActive: scenePhase == .active
            ),
            hold: workout?.runningHold?.holdClock
        )
    }

    func body(content: Content) -> some View {
        let now = now()
        let rest = now.rest
        let floatingRest = inWorkoutHeader ? nil : now.islandRest
        content
            .environment(\.workoutHeaderRest, inWorkoutHeader ? now.islandRest.map { period in
                WorkoutHeaderRest(period: period) {
                    if period.isResting(at: .now) {
                        withAnimation(.smooth) { isExpanded = true }
                    } else {
                        onOpenCurrentExercise()
                    }
                }
            } : nil)
            .environment(\.workoutHeaderHold, inWorkoutHeader ? now.hold : nil)
            .environment(\.restIslandHeight, floatingRest == nil ? 0 : RestIsland.reservedHeight)
            .overlay {
                if isExpanded {
                    Color.black.opacity(VisualOpacity.subtle)
                        .ignoresSafeArea()
                        .onTapGesture(perform: collapse)
                        .transition(.opacity)
                }
            }
            // The expanded island draws over the content instead of pushing it down.
            .overlay(alignment: .top) {
                if let islandRest = now.islandRest, !inWorkoutHeader || isExpanded {
                    RestIsland(
                        rest: islandRest,
                        isExpanded: $isExpanded,
                        onOpenExercise: onOpenCurrentExercise
                    )
                    .popoverHint(inWorkoutHeader ? nil : now.hint)
                    .padding(.top, 4)
                    .transition(.scale(scale: 0.5, anchor: .top).combined(with: .opacity))
                } else if inWorkoutHeader, now.islandRest != nil, let hint = now.hint {
                    // Present from the screen; a toolbar item's hosting controller belongs to navigation.
                    Color.clear
                        .frame(width: 1, height: LayoutMetrics.barButtonSize)
                        .popoverHint(hint)
                        .allowsHitTesting(false)
                }
            }
            .animation(inWorkoutHeader ? nil : .spring(duration: 0.45, bounce: 0.2), value: now.islandRest != nil)
            .onChange(of: now.islandRest == nil) { _, isHidden in
                if isHidden { isExpanded = false }
            }
            // Tapping the island is the hint's whole lesson, so it's done after that.
            .onChange(of: isExpanded) { _, expanded in
                if expanded { now.hint?.invalidate(reason: .actionPerformed) }
            }
            .task(id: rest) { await refreshClock(for: rest) }
            .onChange(of: rest) { _, rest in traceRest(rest) }
            .onChange(of: isExpanded) { _, expanded in
                TraceLog.record(.timer, expanded ? "Rest island expanded" : "Rest island collapsed")
            }
            // Restarts when the app comes back, so cues missed in the background are skipped.
            .task(id: scenePhase == .active ? rest?.interval : nil) { await playCues(for: rest) }
            .task(id: now.liveActivity) { await syncLiveActivity(now.liveActivity) }
            // Also when the app comes back after the time ran out, so the set still logs at its end.
            .task(id: scenePhase == .active ? now.hold : nil) { await runHold(now.hold) }
            .onChange(of: now.callout, initial: true) { _, callout in RestVoice.shared.sync(callout) }
    }

    private func collapse() {
        withAnimation(.spring(duration: 0.4, bounce: 0.25)) {
            isExpanded = false
        }
    }

    private func traceRest(_ rest: RestPeriod?) {
        guard let rest else {
            TraceLog.record(.timer, "Rest cleared")
            return
        }
        let kind = rest.isWarmup ? "warmup" : "working"
        TraceLog.record(.timer, "Rest of \(Int(rest.duration))s, ends \(rest.endsAt.formatted(.iso8601)), before \(kind) set \(rest.setNumber) of \(rest.setCount)")
    }

    /// Hides the island once "Start set" has been up for its whole window.
    private func refreshClock(for rest: RestPeriod?) async {
        clock = .now
        guard let rest, !rest.isExpired(at: clock) else { return }
        try? await Task.sleep(for: .seconds(rest.expiresAt.timeIntervalSinceNow))
        guard !Task.isCancelled else { return }
        withAnimation { clock = .now }
    }

    private func playCues(for rest: RestPeriod?) async {
        guard scenePhase == .active, let rest else { return }
        await rest.playCues { RestHaptics.shared.play($0) }
    }

    /// Taps each count and GO, then logs the set when the time is up, with a success tap and a chime.
    /// Rest then starts from the moment the hold ended.
    private func runHold(_ clock: HoldClock?) async {
        guard scenePhase == .active, let clock else { return }
        for (cue, date) in clock.cues where cue == .done || date > .now.addingTimeInterval(-0.1) {
            let wait = date.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            switch cue {
            case .count: UIImpactFeedbackGenerator(style: .light).impactOccurred()
            case .go: UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            case .warning: break
            case .done:
                guard let workoutSet = programs.active?.nextWorkout?.runningHold,
                      workoutSet.holdClock == clock, workoutSet.finishHold() else { return }
                modelContext.saveTraced("hold finished")
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                AudioServicesPlaySystemSound(Self.chime)
            }
        }
    }

    /// The short chime that ends a hold.
    private static let chime: SystemSoundID = 1025

    private func syncLiveActivity(_ input: LiveActivityInput) async {
        await RestLiveActivityController.sync(
            state: input.state,
            workoutTitle: input.workoutTitle,
            isEnabled: input.isEnabled
        )
    }
}

/// Everything the Live Activity depends on. Coming back to the foreground re-syncs it,
/// which retries a start that failed in the background.
private struct LiveActivityInput: Equatable {
    let state: WorkoutActivityState?
    let workoutTitle: String?
    let isEnabled: Bool
    let isAppActive: Bool
}
