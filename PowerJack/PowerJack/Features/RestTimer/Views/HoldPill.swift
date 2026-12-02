//
//  HoldPill.swift
//  PowerJack
//
//  The header pill while a timed set runs: it grows and counts 3, 2, 1 in yellow, says GO in cyan,
//  then settles back and counts the hold down over a cyan fill that grows left to right.
//  Rest keeps its own orange look, so a hold never reads as a rest.
//

import SwiftUI

struct HoldPill: View {
    let clock: HoldClock

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            HoldPillFace(clock: clock, date: context.date)
        }
    }
}

private struct HoldPillFace: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .headline) private var restingHeight = 46.0
    @ScaledMetric(relativeTo: .largeTitle) private var countSize = 40.0

    let clock: HoldClock
    let date: Date

    private var phase: HoldClock.Phase { clock.phase(at: date) }
    private var secondsLeft: Int { Int(clock.remaining(at: date).rounded(.up)) }

    /// Get Set and GO grow the pill for big digits. With Reduce Motion it keeps its size.
    private var isGrown: Bool {
        guard !reduceMotion else { return false }
        switch phase {
        case .getSet, .go: return true
        case .holding, .done: return false
        }
    }

    private var tint: Color {
        if case .getSet = phase { return .yellow }
        return .cyan
    }

    /// New numbers pop in from slightly large. With Reduce Motion each step crossfades.
    private var pop: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .scale(scale: 1.5).combined(with: .opacity), removal: .opacity)
    }

    var body: some View {
        ZStack {
            switch phase {
            case .getSet(let count):
                HStack(spacing: 10) {
                    Text("Get Set")
                        .font(.caption.weight(.heavy))
                        .textCase(.uppercase)
                    Text("\(count)")
                        .font(.system(size: isGrown ? countSize : countSize * 0.65, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .id(count)
                        .transition(pop)
                }
                .foregroundStyle(.yellow)
                .transition(.opacity)
            case .go:
                Text("GO")
                    .font(.system(size: isGrown ? countSize : countSize * 0.65, weight: .heavy, design: .rounded))
                    .foregroundStyle(.cyan)
                    .transition(pop)
            case .holding, .done:
                holding
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: isGrown ? restingHeight * 1.4 : restingHeight)
        .background { Capsule().fill(.black.opacity(0.85)) }
        .overlay { Capsule().strokeBorder(tint.opacity(0.55), lineWidth: 1) }
        .clipShape(.capsule)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.4, bounce: 0.3), value: phase)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.updatesFrequently)
    }

    /// Big centered digits over a cyan fill that grows across the pill.
    private var holding: some View {
        GeometryReader { geometry in
            Rectangle()
                .fill(Color.cyan.opacity(0.42))
                .frame(width: geometry.size.width * clock.fractionHeld(at: date))
        }
        .overlay(alignment: .leading) {
            Text("Hold")
                .font(.caption2.weight(.heavy))
                .textCase(.uppercase)
                .foregroundStyle(.cyan)
                .padding(.leading, 16)
        }
        .overlay {
            Text(HoldTime.text(seconds: secondsLeft))
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText(countsDown: true))
                .animation(.easeOut(duration: 0.16), value: secondsLeft)
        }
    }

    private var accessibilityText: String {
        switch phase {
        case .getSet(let count): "Get set, \(count)"
        case .go: "Go"
        case .holding, .done: "Hold, \(secondsLeft) seconds left"
        }
    }
}

#Preview("Hold pill") {
    VStack(spacing: 20) {
        HoldPill(clock: HoldClock(startedAt: .now, reps: 9))
        HoldPill(clock: HoldClock(startedAt: .now.addingTimeInterval(-15), reps: 9))
    }
    .padding()
}
