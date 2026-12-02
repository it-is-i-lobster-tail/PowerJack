//
//  SetGroupHeader.swift
//  PowerJack
//
//  Created by Claude on 10/7/26.
//

import SwiftData
import SwiftUI

/// The heading above a group of sets, with a menu to add, remove or skip sets in that group.
struct SetGroupHeader: View {
    let workoutExercise: WorkoutExercise
    let setType: SetType
    /// Shows the green check once every set in the group is done.
    var isDone = false
    /// Makes the title tappable, e.g. to show or hide finished warmups.
    var onTitleTap: (() -> Void)? = nil

    @Environment(\.modelContext) private var modelContext
    @Environment(\.workoutIsReadOnly) private var isReadOnly

    private var title: String { setType == .warmup ? "Warmup" : "Working Sets" }
    private var isLocked: Bool { workoutExercise.locked }

    var body: some View {
        HStack {
            if let onTitleTap {
                Button(action: onTitleTap) { titleLabel }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows or hides the sets")
            } else {
                titleLabel
            }

            Spacer()

            if !isReadOnly {
                Menu {
                    switch setType {
                    case .warmup: warmupActions
                    case .working: workingActions
                    }
                } label: {
                    Image(systemName: "plus.forwardslash.minus")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 44, height: 36)
                        .contentShape(.rect)
                }
                .accessibilityLabel("\(title) options")
            }
        }
        .padding(.vertical, LayoutMetrics.compactSpacing / 2)
    }

    private var titleLabel: some View {
        HStack {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            // Sized to the title so the heading keeps its height when the check appears.
            if isDone {
                Image(systemName: "checkmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.green)
                    .transition(.symbolEffect(.drawOn, options: .speed(2.2)))
                    .accessibilityLabel("\(title) done")
            }
        }
        // Draws the check in when a group finishes, whatever finished it.
        .animation(.default, value: isDone)
        // The whole heading height is tappable, not just the glyphs.
        .frame(minHeight: 36)
        .contentShape(.rect)
    }

    @ViewBuilder
    private var warmupActions: some View {
        Button {
            update { _ = workoutExercise.addWarmupSet() }
        } label: {
            Label("Add Warmup Set", systemImage: "plus")
            Text(Hint.addWarmup)
        }
        .disabled(isLocked || workoutExercise.warmupSets.count >= WorkoutExercise.maxWarmupSets)

        Button {
            update { workoutExercise.removeLastSet(type: .warmup) }
        } label: {
            Label("Remove Warmup Set", systemImage: "minus")
            Text(Hint.removeWarmup)
        }
        .disabled(!workoutExercise.canRemoveSet(type: .warmup))

        Divider()

        Button {
            update { workoutExercise.skipWarmups() }
        } label: {
            Label("Skip Warmups", systemImage: "forward")
            Text(Hint.skipWarmups)
        }
        .disabled(isLocked || workoutExercise.warmupSets.allSatisfy(\.isDone))

        Button {
            withAnimation { update { workoutExercise.disableWarmups() } }
        } label: {
            Label("Turn Off Warmups on This Day", systemImage: "nosign")
            Text(Hint.turnOffWarmups)
        }
        .disabled(isLocked)
    }

    @ViewBuilder
    private var workingActions: some View {
        Button {
            update { _ = workoutExercise.addSet() }
        } label: {
            Label("Add Set", systemImage: "plus")
            Text(Hint.addSet)
        }
        .disabled(isLocked || workoutExercise.workingSets.count >= WorkoutExercise.maxSets)

        Button {
            update { workoutExercise.removeLastSet() }
        } label: {
            Label("Remove Last Set", systemImage: "minus")
            Text(Hint.removeSet)
        }
        .disabled(!workoutExercise.canRemoveSet(type: .working))

        Divider()

        if workoutExercise.canRestoreSkipped {
            Button {
                update { workoutExercise.restoreSkipped() }
            } label: {
                Label("Restore Exercise", systemImage: "arrow.counterclockwise")
                Text(Hint.restoreExercise)
            }
        } else {
            Button {
                update { workoutExercise.skipRemainingSets() }
            } label: {
                Label("Skip Exercise", systemImage: "forward")
                Text(Hint.skipExercise)
            }
            .disabled(isLocked || workoutExercise.allSetsDone())
        }
    }

    private typealias Hint = WorkoutActionsMenu.Hint

    private func update(_ change: () -> Void) {
        change()
        workoutExercise.noteHandChange()
        modelContext.saveTraced("sets changed")
    }
}
