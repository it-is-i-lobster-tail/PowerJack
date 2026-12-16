//
//  SwapDayMenu.swift
//  PowerJack
//

import SwiftUI

/// Swaps the selected day's exercises with another day's, exactly as written, then shows that day.
/// No confirmation: swapping the same two again puts them back.
struct SwapDayMenu: View {
    let options: [BrowserOption]
    @Binding var selection: BrowserOption
    @Binding var draft: TemplateProgramDraft
    /// Days that can't swap, with why, like a running program's day with logged sets.
    var fixedDays: [Int: String] = [:]

    private var destinations: [BrowserOption] {
        options.filter { $0 != selection }
    }

    private func exerciseCountText(of option: BrowserOption) -> String {
        let count = draft.templateWorkoutDraftsValue[option.index].templateExerciseDrafts.count
        switch count {
        case 0: return "Empty"
        case 1: return "1 exercise"
        default: return "\(count) exercises"
        }
    }

    var body: some View {
        Menu {
            Section("Swap \(selection.name) with") {
                ForEach(destinations) { destination in
                    Button {
                        swap(with: destination)
                    } label: {
                        Text(destination.name)
                        Text(fixedDays[destination.index] ?? exerciseCountText(of: destination))
                    }
                    .disabled(fixedDays[destination.index] != nil)
                }
            }
        } label: {
            Image(systemName: "arrow.left.arrow.right")
        }
        .accessibilityLabel("Swap Day")
        .disabled(
            !options.contains(selection)
                || fixedDays[selection.index] != nil
                || destinations.allSatisfy { fixedDays[$0.index] != nil }
        )
    }

    private func swap(with destination: BrowserOption) {
        draft.swapTemplateWorkouts(selection.index, destination.index)
        withAnimation(.snappy) {
            selection = destination
        }
    }
}
