import SwiftUI

/// Picks the exercises a page of lift graphs shows. Each tap adds or removes one at once.
/// Rows stay where they started, so a tapped row never jumps away under the finger.
struct GraphExercisesSheet: View {
    /// Every exercise the page can graph, most-trained first.
    let choices: [(key: String, name: String)]
    /// The exercises on the page, in page order.
    let shown: [String]
    /// Exercises on the page with no sets in the chosen range.
    let empty: Set<String>
    let apply: ([String]) -> Void

    @State private var picked: [String] = []
    @State private var firstShown: [String] = []
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                let onPage = rows(firstShown)
                let others = rows(choices.map(\.key).filter { !firstShown.contains($0) })
                if !onPage.isEmpty {
                    Section("On This Page") { ForEach(onPage, id: \.key, content: row) }
                }
                if !others.isEmpty {
                    Section("More Exercises") { ForEach(others, id: \.key, content: row) }
                }
            }
            .overlay {
                if !search.isEmpty && rows(choices.map(\.key) + firstShown).isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Exercise")
            .navigationTitle("Exercises")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .onAppear {
            picked = shown
            firstShown = shown
        }
    }

    private func name(_ key: String) -> String { choices.first { $0.key == key }?.name ?? key }

    /// The keys whose names match the search.
    private func rows(_ keys: [String]) -> [(key: String, name: String)] {
        let text = search.trimmingCharacters(in: .whitespaces)
        return keys.map { ($0, name($0)) }.filter { text.isEmpty || $0.name.localizedStandardContains(text) }
    }

    private func row(_ choice: (key: String, name: String)) -> some View {
        let isPicked = picked.contains(choice.key)
        // The page always keeps one graph.
        let locked = isPicked && picked.count == 1
        return Button {
            if isPicked { picked.removeAll { $0 == choice.key } } else { picked.append(choice.key) }
            apply(picked)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(choice.name).foregroundStyle(.primary).lineLimit(2)
                    if isPicked && empty.contains(choice.key) {
                        Text("No sets in this range").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isPicked ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .sensoryFeedback(.selection, trigger: isPicked)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityHint(locked ? "The page keeps at least one exercise."
                           : isPicked ? "Removes it from the page." : "Adds it to the page.")
        .accessibilityIdentifier("data.graphs.exercise.\(choice.key)")
    }
}
