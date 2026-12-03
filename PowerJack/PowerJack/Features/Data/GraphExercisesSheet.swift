import SwiftData
import SwiftUI

/// Picks the exercises a page of lift graphs shows. Each tap adds or removes one at once.
/// Rows stay where they started, so a tapped row never jumps away under the finger.
/// Search is the same exercise search as the exercise picker, so "legs" finds leg exercises.
struct GraphExercisesSheet: View {
    /// Exercises with graphable sets, most-trained first, with their names.
    let charted: [(key: String, name: String)]
    /// The exercises on the page, in page order.
    let shown: [String]
    /// Exercises on the page with sets, but none in the chosen range.
    let emptyInRange: Set<String>
    let apply: ([String]) -> Void

    @Query private var exercises: [Exercise]
    @State private var index: ExerciseSearch.Index?
    @State private var familiarity = ExerciseFamiliarity.none
    @State private var picked: [String] = []
    @State private var firstShown: [String] = []
    @State private var search = ""
    @FocusState private var searching: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let order = rowOrder
        let onPage = order.filter { firstShown.contains($0) }
            .sorted { (firstShown.firstIndex(of: $0) ?? 0) < (firstShown.firstIndex(of: $1) ?? 0) }
        let others = order.filter { !firstShown.contains($0) }
        NavigationStack {
            List {
                if !onPage.isEmpty {
                    Section("On This Page") { ForEach(onPage, id: \.self, content: row) }
                }
                if !others.isEmpty {
                    Section("More Exercises") { ForEach(others, id: \.self, content: row) }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { searchField }
            .scrollDismissesKeyboard(.immediately)
            .overlay {
                if order.isEmpty && !query.isEmpty { ContentUnavailableView.search(text: query) }
            }
            .navigationTitle("Exercises")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark", role: .confirm) { dismiss() }
                        .accessibilityIdentifier("data.graphs.done")
                }
            }
        }
        .background { ExerciseSearchIndexLoader(index: $index, familiarity: $familiarity) }
        .onAppear {
            picked = shown
            firstShown = shown
        }
    }

    /// A plain field under the title, so the sheet's only top button is the checkmark that closes it.
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search", text: $search)
                .focused($searching)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .accessibilityIdentifier("data.graphs.search")
            if !search.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { search = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        // The whole capsule focuses the field, so a tap near its edge never reaches a row behind it.
        .contentShape(.capsule)
        .onTapGesture { searching = true }
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var hasData: Set<String> { Set(charted.map(\.key)) }

    /// Every exercise by key: the lifter's exercises, and any logged only under a name.
    private var names: [String: String] {
        var names = Dictionary(charted.map { ($0.key, $0.name) }, uniquingKeysWith: { first, _ in first })
        for exercise in exercises where !exercise.isArchived && !exercise.isCardio {
            names[exercise.searchKey] = names[exercise.searchKey] ?? exercise.exerciseName
        }
        return names
    }

    /// With no search: exercises with sets, most trained first, then the rest by name.
    /// A search ranks with the exercise search, then adds names it can't index.
    private var rowOrder: [String] {
        let names = names
        let withData = charted.map(\.key)
        guard !query.isEmpty else {
            let rest = names.keys.filter { !hasData.contains($0) }
                .sorted { names[$0, default: $0].localizedStandardCompare(names[$1, default: $1]) == .orderedAscending }
            return (withData + rest).uniqued()
        }
        let found = ExercisePickerResults(exercises: exercises, index: index, familiarity: familiarity, query: query,
                                          muscles: [], mode: .add).matches.map(\.searchKey)
        let unindexed = names.filter { key, name in
            !exercises.contains { $0.searchKey == key } && name.localizedStandardContains(query)
        }.map(\.key)
        return (found + unindexed).filter { names[$0] != nil }.uniqued()
    }

    private func row(_ key: String) -> some View {
        let name = names[key] ?? key
        let isPicked = picked.contains(key)
        let noData = !hasData.contains(key)
        // The page always keeps one graph.
        let locked = isPicked && picked.count == 1
        return Button {
            if isPicked { picked.removeAll { $0 == key } } else { picked.append(key) }
            apply(picked)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(name)\(Text(noData ? " (No Data)" : "").foregroundStyle(.secondary))")
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if isPicked && !noData && emptyInRange.contains(key) {
                        Text("No sets in this range").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isPicked ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .contentTransition(.symbolEffect(.replace))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .sensoryFeedback(.selection, trigger: isPicked)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityHint(locked ? "The page keeps at least one exercise."
                           : isPicked ? "Removes it from the page." : "Adds it to the page.")
        .accessibilityIdentifier("data.graphs.exercise.\(key)")
    }
}
