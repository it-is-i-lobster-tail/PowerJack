//
//  RestTimerLiveActivity.swift
//  PowerJackWidgets
//
//  The active workout in the Dynamic Island and on the Lock Screen: the current set, its weight and reps,
//  and a check to log it as entered. Between sets of an exercise the rest counts down on its own;
//  once the activity goes stale (the end of the rest) it shows "Start set" instead.
//  Once every set is done it asks for Review until the workout is finished.
//  Tapping anywhere else opens PowerJack on the current exercise, or Review. On Apple Watch it has its own
//  smaller layout, and tapping it opens the watch app.
//

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct RestTimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RestActivityAttributes.self) { context in
            WorkoutActivityView(state: context.state, phase: RestPhase(context))
            .activityBackgroundTint(.black.opacity(0.85))
            .activitySystemActionForegroundColor(.white)
            .widgetURL(RestActivityAttributes.currentExerciseURL)
        } dynamicIsland: { context in
            let state = context.state
            let phase = RestPhase(context)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ActivityBadge(phase: phase)
                        .frame(width: 46, height: 46)
                        .padding(.leading, 4)
                        .frame(maxHeight: .infinity)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RestStatus(phase: phase)
                        .font(phase == .ready ? .headline : .system(size: 30, weight: .semibold, design: .rounded))
                        // Room for "9:59" next to a long exercise name.
                        .frame(width: phase == .none || phase == .done ? 0 : 84, alignment: .trailing)
                        .padding(.trailing, 4)
                        .frame(maxHeight: .infinity)
                }
                DynamicIslandExpandedRegion(.center) {
                    SetHeading(state: state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if phase != .done {
                        SetTargets(state: state)
                            .padding(.horizontal, 4)
                    }
                }
            } compactLeading: {
                CompactLeading(phase: phase, state: state)
            } compactTrailing: {
                CompactTrailing(phase: phase, state: state)
            } minimal: {
                ActivityBadge(phase: phase, bpm: state.heartRateBPM)
            }
            .widgetURL(RestActivityAttributes.currentExerciseURL)
            .contentMargins(.all, state.heartRateBPM == nil ? 7 : 4.5, for: .minimal)
            .keylineTint(RestPalette.tint(for: phase))
        }
        // Its own layout in the Apple Watch Smart Stack, instead of the Dynamic Island's compact one.
        .supplementalActivityFamilies([.small])
    }
}

// A reduced-width compact Island still has two sides. The minimal presentation
// has only one slot, even when it appears attached to the camera.
private struct CompactLeading: View {
    @Environment(\.isDynamicIslandLimitedInWidth) private var limited
    let phase: RestPhase
    let state: WorkoutActivityState

    var body: some View {
        if limited, state.heartRateBPM != nil {
            if phase.isResting {
                RestStatus(phase: phase)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: 26)
            } else {
                ActivityBadge(phase: phase)
                    .frame(width: 18, height: 18)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                CompactRestStatus(phase: phase)
                if state.heartRateBPM != nil {
                    CompactSetLabel(state: state)
                }
            }
            .padding(.leading, 7)
        }
    }
}

private struct CompactTrailing: View {
    let phase: RestPhase
    @Environment(\.isDynamicIslandLimitedInWidth) private var limited
    let state: WorkoutActivityState

    var body: some View {
        if limited, let bpm = state.heartRateBPM {
            IslandHeartRate(bpm: bpm, resting: phase.isResting)
        } else {
            VStack(alignment: .trailing, spacing: 0) {
                CompactExerciseName(name: state.exerciseName)
                if let bpm = state.heartRateBPM {
                    HeartRate(bpm: bpm, showsUnit: phase.isResting)
                        .font(.system(size: phase.isResting ? 10 : 13, weight: .semibold))
                        .fixedSize()
                        .layoutPriority(1)
                } else {
                    CompactSetLabel(state: state)
                }
            }
            .padding(.trailing, 7)
        }
    }
}

private struct CompactSetLabel: View {
    let state: WorkoutActivityState

    var body: some View {
        Text(state.compactSetText)
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

/// Where the rest before the current set stands.
private enum RestPhase: Equatable {
    /// No rest: the start of the workout or of a new exercise.
    case none
    case resting(ClosedRange<Date>)
    /// The rest ran out and the set is waiting.
    case ready
    /// Every set is done; the workout waits on Review.
    case done

    var isResting: Bool {
        if case .resting = self { return true }
        return false
    }

    init(_ context: ActivityViewContext<RestActivityAttributes>) {
        if context.state.allSetsDone == true {
            self = .done
        } else if let rest = context.state.rest {
            self = context.isStale || rest.upperBound <= .now ? .ready : .resting(rest)
        } else {
            self = .none
        }
    }
}

private enum RestPalette {
    static func tint(for phase: RestPhase) -> Color {
        switch phase {
        case .none: .white
        case .resting: .orange
        case .ready, .done: .green
        }
    }
}

/// The Lock Screen, or the smaller layout on Apple Watch.
private struct WorkoutActivityView: View {
    @Environment(\.activityFamily) private var family

    let state: WorkoutActivityState
    let phase: RestPhase

    var body: some View {
        if family == .small {
            WorkoutWatchView(state: state, phase: phase)
        } else {
            WorkoutLockScreenView(state: state, phase: phase)
        }
    }
}

/// The Apple Watch Smart Stack: the exercise, the current set's weight and reps, and the rest.
/// Tapping it opens PowerJack on the watch.
private struct WorkoutWatchView: View {
    let state: WorkoutActivityState
    let phase: RestPhase

    private var currentSet: ActivitySet? {
        state.sets.first { $0.progress == .current }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.exerciseName)
                .font(.headline)
                .lineLimit(1)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let currentSet {
                    Text("\(currentSet.weightWithUnit(repsOnly: state.repsOnly)) × \(currentSet.repsText)")
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }

                Spacer(minLength: 4)

                RestStatus(phase: phase)
                    .font(phase == .ready ? .footnote.weight(.semibold) : .title3.weight(.semibold))
                    .lineLimit(1)
            }

            Text(state.setText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(.white)
    }
}

private struct WorkoutLockScreenView: View {
    let state: WorkoutActivityState
    let phase: RestPhase

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ActivityBadge(phase: phase)
                    .frame(width: 44, height: 44)

                SetHeading(state: state)

                Spacer(minLength: 8)

                RestStatus(phase: phase)
                    .font(phase == .ready
                          ? .subheadline.weight(.semibold)
                          : .system(size: 30, weight: .semibold, design: .rounded))
                    .frame(maxWidth: 120, alignment: .trailing)
            }

            if phase != .done {
                SetTargets(state: state)
            }
        }
        .padding(16)
        .foregroundStyle(.white)
    }
}

private struct CompactRestStatus: View {
    let phase: RestPhase

    var body: some View {
        switch phase {
        case .resting(let rest):
            ZStack(alignment: .leading) {
                HStack(spacing: 3) {
                    ProgressView(timerInterval: rest, countsDown: true) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .progressViewStyle(.circular)
                    .tint(.orange)
                    .frame(width: 14, height: 14)
                    .accessibilityHidden(true)
                    RestStatus(phase: phase)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(width: 34)
                }
                ready
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(.black)
                    .mask { deadlineReveal(at: rest.upperBound) }
                    .accessibilityHidden(true)
            }
            .fixedSize()
        case .ready:
            ready
        case .none:
            PowerJackMark().frame(height: 16)
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.green)
                .accessibilityHidden(true)
        }
    }

    // ActivityKit can deliver its stale update after the timer reaches zero. A system-rendered
    // progress view reveals the ready label at the deadline, even while the app is suspended.
    private func deadlineReveal(at end: Date) -> some View {
        GeometryReader { geometry in
            ProgressView(timerInterval: end...end.addingTimeInterval(0.1), countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .progressViewStyle(.linear)
            .tint(.white)
            .frame(width: geometry.size.width + 8, height: 4)
            .background(.black)
            .compositingGroup()
            .contrast(8)
            .luminanceToAlpha()
            .scaleEffect(x: 1, y: geometry.size.height, anchor: .center)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
    }

    private var ready: some View {
        HStack(spacing: 3) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 14, weight: .semibold))
                .accessibilityHidden(true)
            Text("Start Set")
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(.green)
    }
}

private struct CompactExerciseName: View {
    let name: String

    private var shortName: String {
        for prefix in ["Barbell ", "Dumbbell ", "Kettlebell ", "Machine ", "Cable "] where name.hasPrefix(prefix) {
            return String(name.dropFirst(prefix.count))
        }
        return name
    }

    var body: some View {
        Text(shortName)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .accessibilityLabel(name)
    }
}

/// The exercise, then the set ("Warmup 1 of 2") and the live heart rate.
private struct SetHeading: View {
    let state: WorkoutActivityState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(state.exerciseName)
                .font(.headline)
                .lineLimit(1)
            HStack(spacing: 8) {
                Text(state.setText)
                    .foregroundStyle(.secondary)
                if let bpm = state.heartRateBPM {
                    // Just the number, so it fits beside a running rest countdown.
                    HeartRate(bpm: bpm, showsUnit: false)
                        .fixedSize()
                }
            }
            .font(.caption)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A pink heart and the live beats per minute, read as one label. Always sized for three digits,
/// so a new reading never shifts what sits beside it.
private struct HeartRate: View {
    let bpm: Int
    var showsUnit = true

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "heart")
                .foregroundStyle(.pink)
                .frame(width: 14)
            Text(showsUnit ? "888 BPM" : "888")
                .hidden()
                .overlay(alignment: .leading) {
                    Text(showsUnit ? "\(bpm) BPM" : "\(bpm)")
                        .foregroundStyle(.secondary)
                }
                .monospacedDigit()
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Heart rate, \(bpm) beats per minute")
    }
}

/// Every set of the exercise side by side, the current one highlighted,
/// and the check that logs the current set as entered.
private struct SetTargets: View {
    let state: WorkoutActivityState

    var body: some View {
        let window = state.chipWindow()
        HStack(spacing: 6) {
            MoreSets(count: window.before)
            ForEach(Array(window.sets.enumerated()), id: \.offset) { _, activitySet in
                SetChip(activitySet: activitySet, repsOnly: state.repsOnly)
            }
            MoreSets(count: window.after)

            // The chips' weights in one unit, said once to save room.
            if let unit = state.chipUnitText(for: window.sets) {
                Text(unit)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            if state.canCompleteAtTarget {
                Button(intent: CompleteSetIntent(exerciseOrder: state.exerciseOrder, setOrder: state.setOrder, workoutID: state.workoutID)) {
                    Image(systemName: "checkmark")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 44, height: 44)
                        .background(.green, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Complete set")
            }
        }
    }
}

/// Sets off one side of the chips, as a dot each (up to three).
private struct MoreSets: View {
    let count: Int

    var body: some View {
        if count > 0 {
            VStack(spacing: 3) {
                ForEach(0..<min(count, 3), id: \.self) { _ in
                    Circle().frame(width: 4, height: 4)
                }
            }
            .foregroundStyle(.secondary)
            .accessibilityLabel("\(count) more \(count == 1 ? "set" : "sets")")
        }
    }
}

/// One set: its label ("W1" for a warmup), then weight and reps. Done sets show what was logged, the rest what's entered.
private struct SetChip: View {
    let activitySet: ActivitySet
    let repsOnly: Bool

    private var isCurrent: Bool { activitySet.progress == .current }
    private var isFinished: Bool { activitySet.progress == .done || activitySet.progress == .skipped }

    var body: some View {
        VStack(spacing: 1) {
            HStack(spacing: 2) {
                Text(activitySet.label)
                switch activitySet.progress {
                case .done:
                    Image(systemName: "checkmark")
                        .foregroundStyle(.green)
                case .skipped:
                    Image(systemName: "forward.fill")
                default:
                    EmptyView()
                }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)

            Text(activitySet.weightText(repsOnly: repsOnly))
                .font(isCurrent ? .headline : .subheadline.weight(.semibold))
            Text("× \(activitySet.repsText)")
                .font(.caption)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: 58)
        .padding(.vertical, 5)
        .background {
            if isCurrent {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.white.opacity(0.16))
                    .strokeBorder(.white.opacity(0.5), lineWidth: 1)
            }
        }
        .opacity(isFinished ? 0.55 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// The countdown while resting, "Start set" once the rest is over, and nothing without a rest.
/// The countdown runs by itself, so it needs no updates.
private struct RestStatus: View {
    let phase: RestPhase

    var body: some View {
        Group {
            switch phase {
            case .none, .done:
                EmptyView()
            case .resting(let rest):
                Text(timerInterval: rest, countsDown: true, showsHours: false)
                    .monospacedDigit()
            case .ready:
                Text("Start set")
            }
        }
        .multilineTextAlignment(.trailing)
        .foregroundStyle(RestPalette.tint(for: phase))
    }
}

private struct PowerJackMark: View {
    var body: some View {
        Image("PowerJackMark")
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

/// The PJ mark, ringed by the rest's progress while resting and on a green disc once it is over.
/// Given a heart rate (the minimal Dynamic Island), the live beats per minute take the mark's place.
private struct ActivityBadge: View {
    let phase: RestPhase
    var bpm: Int?

    var body: some View {
        Group {
            switch phase {
            case .none:
                Circle()
                    .fill(.white.opacity(0.12))
            case .resting(let rest):
                ProgressView(timerInterval: rest, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.circular)
                .tint(RestPalette.tint(for: phase))
            case .ready, .done:
                Circle()
                    .fill(RestPalette.tint(for: phase).opacity(0.25))
            }
        }
        .overlay {
            if let bpm {
                IslandHeartRate(bpm: bpm, resting: phase.isResting, inCircle: true)
            } else if phase == .done {
                Image(systemName: "checkmark")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(RestPalette.tint(for: phase))
                    .accessibilityHidden(true)
            } else {
                PowerJackMark()
                    .scaleEffect(0.5)
            }
        }
    }
}

private struct IslandHeartRate: View {
    let bpm: Int
    let resting: Bool
    var inCircle = false

    // Leave clearance for the outer digits where the circle narrows below the heart.
    private var digitSize: CGFloat {
        if inCircle { return resting ? 8 : 10 }
        return resting ? 9 : 12
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "heart.fill")
                .font(.system(size: resting ? 6 : 8, weight: .bold))
                .foregroundStyle(.pink)
            Text("\(bpm)")
                .font(.system(size: digitSize, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Heart rate, \(bpm) beats per minute")
    }
}

// MARK: Previews

private extension RestActivityAttributes {
    static let preview = RestActivityAttributes(workoutTitle: "Day 2 · Week 2")
}

private extension WorkoutActivityState {
    static let resting = WorkoutActivityState(
        exerciseName: "Barbell Back Squat",
        setText: "Set 1 of 3",
        exerciseOrder: 0,
        setOrder: 1,
        sets: [
            ActivitySet(label: "1", progress: .current, reps: 8, weightTenthsPounds: 2250),
            ActivitySet(label: "2", progress: .upcoming, reps: 8, weightTenthsPounds: 2250),
            ActivitySet(label: "3", progress: .upcoming, reps: 7, weightTenthsPounds: 2300),
        ],
        repsOnly: false,
        canCompleteAtTarget: true,
        rest: .now ... .now.addingTimeInterval(180)
    )

    static let restingWithHeartRate: WorkoutActivityState = {
        var state = resting
        state.heartRateBPM = 145
        return state
    }()

    static let liftingWithHeartRate: WorkoutActivityState = {
        var state = restingWithHeartRate
        state.rest = nil
        return state
    }()

    static let firstWeek = WorkoutActivityState(
        exerciseName: "Barbell Back Squat",
        setText: "Set 1 of 2",
        exerciseOrder: 0,
        setOrder: 0,
        sets: [
            ActivitySet(label: "1", progress: .current, reps: nil, weightTenthsPounds: nil),
            ActivitySet(label: "2", progress: .upcoming, reps: nil, weightTenthsPounds: nil),
        ],
        repsOnly: false,
        canCompleteAtTarget: false,
        rest: nil
    )

    static let allSetsDone = WorkoutActivityState.allSetsDone(workoutID: nil)
}

#Preview("Lock Screen", as: .content, using: RestActivityAttributes.preview) {
    RestTimerLiveActivity()
} contentStates: {
    WorkoutActivityState.resting
    WorkoutActivityState.restingWithHeartRate
    WorkoutActivityState.liftingWithHeartRate
    WorkoutActivityState.firstWeek
    WorkoutActivityState.allSetsDone
}

#Preview("Island Compact", as: .dynamicIsland(.compact), using: RestActivityAttributes.preview) {
    RestTimerLiveActivity()
} contentStates: {
    WorkoutActivityState.resting
    WorkoutActivityState.restingWithHeartRate
    WorkoutActivityState.liftingWithHeartRate
    WorkoutActivityState.firstWeek
    WorkoutActivityState.allSetsDone
}

#Preview("Island Expanded", as: .dynamicIsland(.expanded), using: RestActivityAttributes.preview) {
    RestTimerLiveActivity()
} contentStates: {
    WorkoutActivityState.resting
    WorkoutActivityState.restingWithHeartRate
    WorkoutActivityState.liftingWithHeartRate
    WorkoutActivityState.firstWeek
    WorkoutActivityState.allSetsDone
}

#Preview("Island Minimal", as: .dynamicIsland(.minimal), using: RestActivityAttributes.preview) {
    RestTimerLiveActivity()
} contentStates: {
    WorkoutActivityState.resting
    WorkoutActivityState.restingWithHeartRate
    WorkoutActivityState.liftingWithHeartRate
    WorkoutActivityState.firstWeek
    WorkoutActivityState.allSetsDone
}
