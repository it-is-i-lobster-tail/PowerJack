//
//  MissingEntryShake.swift
//  PowerJack
//
//  Shakes an empty weight or reps box when a set is checked off without it, on the iPhone and the watch.
//

import SwiftUI

extension View {
    /// Pops and shakes the view each time `trigger` changes. With Reduce Motion on, it only brightens.
    func missingEntryShake(trigger: Int) -> some View {
        modifier(MissingEntryShake(trigger: trigger))
    }
}

private struct MissingEntryShake: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let trigger: Int

    private struct Motion {
        var scale: CGFloat = 1
        var offset: CGFloat = 0
    }

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: Motion(), trigger: trigger) { box, motion in
            box
                .scaleEffect(reduceMotion ? 1 : motion.scale)
                .offset(x: reduceMotion ? 0 : motion.offset)
                .brightness(reduceMotion ? motion.scale - 1 : 0)
        } keyframes: { _ in
            KeyframeTrack(\.scale) {
                LinearKeyframe(1.15, duration: 0.09, timingCurve: .easeInOut)
                LinearKeyframe(1.15, duration: 0.10)
                LinearKeyframe(1, duration: 0.13, timingCurve: .easeInOut)
            }
            KeyframeTrack(\.offset) {
                LinearKeyframe(-3, duration: 0.045)
                LinearKeyframe(3, duration: 0.075)
                LinearKeyframe(-2, duration: 0.065)
                SpringKeyframe(0, duration: 0.16, spring: .bouncy(duration: 0.16, extraBounce: 0.08))
            }
        }
    }
}
