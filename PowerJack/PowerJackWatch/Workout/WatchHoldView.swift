//
//  WatchHoldView.swift
//  PowerJackWatch
//
//  A timed set's hold on the wrist: a giant yellow 3, 2, 1, then GO and a cyan ring that fills while
//  holding, with Stop to end it early. Counted from the shared start, so it matches the iPhone.
//

import SwiftUI

struct WatchHoldView: View {
    let clock: HoldClock
    let onStop: () -> Void

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            WatchHoldFace(clock: clock, date: context.date, onStop: onStop)
        }
    }
}

private struct WatchHoldFace: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let clock: HoldClock
    let date: Date
    let onStop: () -> Void

    private var phase: HoldClock.Phase { clock.phase(at: date) }
    private var secondsLeft: Int { Int(clock.remaining(at: date).rounded(.up)) }

    private var pop: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .scale(scale: 1.4).combined(with: .opacity), removal: .opacity)
    }

    var body: some View {
        VStack(spacing: 4) {
            switch phase {
            case .getSet(let count):
                Text("Get Set")
                    .font(.footnote.weight(.bold))
                    .textCase(.uppercase)
                    .foregroundStyle(.yellow)
                Text("\(count)")
                    .font(.system(size: 84, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.yellow)
                    .id(count)
                    .transition(pop)
                    .frame(maxHeight: .infinity)
            case .go:
                Text("GO")
                    .font(.system(size: 64, weight: .heavy, design: .rounded))
                    .foregroundStyle(.cyan)
                    .transition(pop)
                    .frame(maxHeight: .infinity)
            case .holding, .done:
                Text("Hold")
                    .font(.footnote.weight(.bold))
                    .textCase(.uppercase)
                    .foregroundStyle(.cyan)
                ring
                    .frame(maxHeight: .infinity)
            }
            Button(action: onStop) {
                Label(isCounting ? "Cancel" : "Stop", systemImage: "stop.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .tint(.cyan)
            .controlSize(.small)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
        .ignoresSafeArea(.container, edges: .bottom)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.35, bounce: 0.3), value: phase)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityText)
    }

    private var isCounting: Bool {
        if case .getSet = phase { return true }
        return false
    }

    /// Fills clockwise as the hold runs, the opposite of the rest ring, which empties.
    private var ring: some View {
        ZStack {
            Circle()
                .stroke(Color.cyan.opacity(0.25), lineWidth: 8)
            Circle()
                .trim(from: 0, to: clock.fractionHeld(at: date))
                .stroke(Color.cyan, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(HoldTime.text(seconds: secondsLeft))
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
                .animation(.easeOut(duration: 0.16), value: secondsLeft)
        }
        .padding(4)
    }

    private var accessibilityText: String {
        switch phase {
        case .getSet(let count): "Get set, \(count)"
        case .go: "Go"
        case .holding, .done: "Hold, \(secondsLeft) seconds left"
        }
    }
}
