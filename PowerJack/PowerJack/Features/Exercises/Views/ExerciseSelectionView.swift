//
//  ExerciseSelectionView.swift
//  PowerJack
//
//  Created on 7/4/26.
//

import SwiftData
import SwiftUI

struct ExerciseSelectionView: View {
    @Environment(\.dismiss) private var dismiss

    let navigationTitle: String
    let mode: ExercisePickerMode
    let onSelect: ((Exercise) -> Void)?
    /// Offers a cardio step first, for adding to a day. Nil hides it, as when Wind Run isn't installed.
    let onCardio: ((CardioPlan) -> Void)?

    @Query private var exercises: [Exercise]
    @State private var index: ExerciseSearch.Index?
    @State private var familiarity = ExerciseFamiliarity.none
    @State private var searchText = ""
    @State private var muscles: Set<Muscle> = []
    @State private var exerciseToEdit: Exercise?
    @State private var isCreating = false
    @State private var isFiltering = false
    /// The on-device model's reading of a long search, and the text it read.
    @State private var reading: ExerciseFilters?
    @State private var readText = ""
    @AppStorage(EquipmentChoice.storageKey) private var storedGym = ""
    @AppStorage(AllowedLifts.storageKey) private var storedAllowedLifts = ""
    /// A lift on equipment that's off, picked for the second time: the lifter says what to do.
    @State private var offPick: Exercise?

    init(navigationTitle: String, mode: ExercisePickerMode = .add, onSelect: ((Exercise) -> Void)? = nil, onCardio: ((CardioPlan) -> Void)? = nil) {
        self.navigationTitle = navigationTitle
        self.mode = mode
        self.onSelect = onSelect
        self.onCardio = onCardio
    }

    var body: some View {
        let typed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        // Typing on drops the reading, so the fast results return.
        let filters = readText == typed ? reading : nil
        let (results, correction) = SpellingCorrection.results(
            for: searchText, vocabulary: { exercises.map(\.exerciseName) }, isEmpty: \.isEmpty
        ) { text in
            ExercisePickerResults(exercises: exercises, index: index, familiarity: familiarity,
                                  query: text, filters: filters, muscles: muscles, mode: mode,
                                  gym: EquipmentChoice(stored: storedGym), allowedLifts: AllowedLifts.read(storedAllowedLifts))
        }
        NavigationStack {
            List {
                if let filters {
                    Section {
                        HStack {
                            Text("Showing: \(filters.summary)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Show All Matches", systemImage: "xmark.circle.fill") { reading = nil }
                                .labelStyle(.iconOnly)
                                .foregroundStyle(.secondary)
                                .buttonStyle(.borderless)
                        }
                    }
                }
                if let onCardio, typed.isEmpty, muscles.isEmpty {
                    Section {
                        NavigationLink {
                            CardioPlanForm { plan in
                                onCardio(plan)
                                dismiss()
                            }
                        } label: {
                            Label {
                                VStack(alignment: .leading) {
                                    Text("Cardio")
                                    Text("A run in Wind Run").font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "figure.run")
                            }
                        }
                    }
                }
                Section {
                    ForEach(results.matches) { exercise in row(exercise) }
                    if !typed.isEmpty && !mode.picksExisting {
                        Button("Add \u{201C}\(typed)\u{201D}", systemImage: "plus") { isCreating = true }
                    }
                } header: {
                    if let correction { SpellingCorrectionNote(correction: correction) }
                }
                if !results.others.isEmpty {
                    Section("All Exercises") {
                        ForEach(results.others) { exercise in row(exercise) }
                    }
                }
            }
            .overlay {
                if results.isEmpty {
                    if index == nil && !searchText.isEmpty {
                        ProgressView("Preparing search")
                    } else {
                        EmptyStateView(title: searchText.isEmpty && muscles.isEmpty ? "No exercises" : "No matching exercises",
                                       systemImage: "magnifyingglass")
                    }
                }
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Search exercises")
            .searchAutocorrects()
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .onSubmit(of: .search) {
                guard results.isThin else { return }
                Task { await read(typed) }
            }
            .onChange(of: typed.split(separator: " ").count >= 3) { _, isLong in
                if isLong { ExerciseQueryModel.shared.prewarm() }
            }
            .navigationDestination(item: $exerciseToEdit) { exercise in
                ExerciseDetailView(exercise: exercise)
            }
            .navigationDestination(isPresented: $isCreating) {
                ExerciseNewView(name: typed, onSave: handleNewExercise)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if mode.picksExisting {
                        Button("Cancel", action: dismiss.callAsFunction)
                    } else {
                        Button("Close", systemImage: "arrow.left", action: dismiss.callAsFunction)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Filter", systemImage: muscles.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") {
                        isFiltering = true
                    }
                    .accessibilityValue(muscles.isEmpty ? "All muscles" : "\(muscles.count) selected")
                }
                if !mode.picksExisting {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Add", systemImage: "plus") { isCreating = true }
                    }
                }
            }
        }
        .sheet(isPresented: $isFiltering) {
            NavigationStack {
                List {
                    FilterOptions("All muscles", choices: Muscle.allCases.sorted { $0.rawValue < $1.rawValue },
                                  selected: $muscles, title: { $0.rawValue.capitalized })
                }
                .navigationTitle("Filter")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { isFiltering = false }
                    }
                }
            }
        }
        .alert(offPickTitle, isPresented: Binding(get: { offPick != nil }, set: { if !$0 { offPick = nil } }),
               presenting: offPick) { exercise in
            let offItems = EquipmentChoice(stored: storedGym).offItems(for: exercise)
            Button("Turn On \(offItems.map(\.name).formatted(.list(type: .and)))") {
                var gym = EquipmentChoice(stored: storedGym)
                offItems.forEach { $0.turnOn(&gym) }
                storedGym = gym.stored
                finish(exercise)
            }
            Button("Allow This Exercise Only") {
                storedAllowedLifts = AllowedLifts.adding(exercise, to: storedAllowedLifts)
                finish(exercise)
            }
            Button("No Change", role: .cancel) { finish(exercise) }
        } message: { exercise in
            Text("You\u{2019}ve picked \(exercise.exerciseName) twice. PowerJack won\u{2019}t suggest exercises that need \(offNames(exercise)), and lists them last in search.")
        }
        .background { ExerciseSearchIndexLoader(index: $index, familiarity: $familiarity) }
        .scrollEdgeEffectStyle(.soft, for: .all)
        .traceScreen(traceName)
    }

    @ViewBuilder
    private func row(_ exercise: Exercise) -> some View {
        if case .substitute(let workoutExercise) = mode {
            ExerciseSelectionRow(exercise: exercise, isSelected: exercise === workoutExercise.substitute) {
                selectOrEdit(exercise)
            }
            .buttonStyle(.plain)
        } else if mode.picksExisting {
            ExerciseSelectionRow(exercise: exercise) { selectOrEdit(exercise) }
                .buttonStyle(.plain)
        } else {
            ExerciseSelectionRow(exercise: exercise) { selectOrEdit(exercise) }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(swipeAction: "Edit", systemImage: "pencil") { edit(exercise) }
                        .tint(.blue)
                }
        }
    }

    private var traceName: String {
        switch mode {
        case .substitute: "Substitute Picker"
        case .merge: "Merge Picker"
        case .add, .change: "Exercise Picker"
        }
    }

    /// Fast results stay on screen while the model reads the search.
    private func read(_ text: String) async {
        guard let found = await ExerciseQueryModel.shared.filters(for: text),
              searchText.trimmingCharacters(in: .whitespacesAndNewlines) == text else { return }
        readText = text
        reading = found
    }

    private func selectOrEdit(_ exercise: Exercise) {
        guard let onSelect else {
            edit(exercise)
            return
        }
        let isOff = !EquipmentChoice(stored: storedGym).allows(exercise)
            && !AllowedLifts.read(storedAllowedLifts).contains(StrengthLifts.key(for: exercise))
        if isOff, OffEquipmentPicks.record(exercise) == OffEquipmentPicks.asksAt {
            offPick = exercise
            return
        }
        finish(exercise)
    }

    private func offNames(_ exercise: Exercise) -> String {
        EquipmentChoice(stored: storedGym).offItems(for: exercise).map(\.name).formatted(.list(type: .and))
    }

    private var offPickTitle: String {
        guard let offPick else { return "" }
        let count = EquipmentChoice(stored: storedGym).offItems(for: offPick).count
        return "\(offNames(offPick)) \(count == 1 ? "Is" : "Are") Off"
    }

    private func finish(_ exercise: Exercise) {
        onSelect?(exercise)
        dismiss()
    }

    private func handleNewExercise(_ exercise: Exercise) {
        guard let onSelect else { return }
        onSelect(exercise)
        dismiss()
    }

    private func edit(_ exercise: Exercise) {
        exerciseToEdit = exercise
    }
}

#Preview("ExerciseSelection - Change Exercise") {
    let scenario = PowerJackSeed.weekOneProgress()

    ExerciseSelectionView(
        navigationTitle: "Change Exercise",
        mode: .change(scenario.weekOneWorkouts[2].workoutExercises[0].exercise),
        onSelect: { exercise in
            scenario.weekOneWorkouts[2].workoutExercises[0]
                .changeExercise(newExercise: exercise)
        }
    )
    .modelContainer(scenario.container)
}

#Preview("ExerciseSelection - Browse Only") {
    let scenario = PowerJackSeed.weekOneProgress()

    ExerciseSelectionView(
        navigationTitle: "Select Exercise"
    )
    .modelContainer(scenario.container)
}

#Preview("ExerciseSelection - Empty") {
    ExerciseSelectionView(
        navigationTitle: "Select Exercise"
    )
    .modelContainer(PowerJackSeed.makeInMemoryContainer())
}
