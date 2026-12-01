import SwiftUI

struct StudyCustomizationView: View {
    let id: TrainingStudy
    let history: StudyHistory
    let apply: (StudyOptions) -> Void
    @State var draft: StudyOptions
    @State private var detent: PresentationDetent = .large
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let source = history.result(for: id, options: draft)
        let preview = source.presented(as: draft.presentation, transpose: draft.transpose)
        return NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        StudyFigureView(study: preview, compact: true)
                            .frame(width: 76, height: 46).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(preview.displayTitle).font(.headline)
                            Text(source.figure == nil ? "No matching history" : source.scope)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Display") {
                    Picker("Chart type", selection: $draft.presentation) {
                        ForEach(source.availablePresentations, id: \.self) { type in
                            Text(type == .original ? nativeName(source) : type.label).tag(type)
                        }
                        if !source.availablePresentations.contains(draft.presentation) {
                            Text("\(draft.presentation.label) (saved)").tag(draft.presentation)
                        }
                    }
                    .accessibilityIdentifier("data.control.presentation")
                    if preview.presentation != draft.presentation, case .table = source.figure {
                        Text("The available observations are shown in a table.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let label = source.transposeLabel {
                        Toggle(label, isOn: $draft.transpose)
                            .accessibilityIdentifier("data.control.transpose")
                    }
                }
                Section("Dates") {
                    ChartRangePicker(range: Binding(get: { draft.range(for: id) }, set: { draft.setRange($0, for: id) }),
                                     choices: id.ranges)
                }
                Section("Focus") {
                    if id.hasMuscleFocus {
                        choiceLink(
                            "Muscles",
                            binding: Binding(
                                get: { draft.muscles.map(\.rawValue) },
                                set: { draft.muscles = $0.compactMap(Muscle.init(rawValue:)) }
                            ), choices: Muscle.displayOrder.map { .init(key: $0.rawValue, name: $0.rawValue.capitalized) },
                            multiple: true, fallback: defaultMuscles)
                            .accessibilityIdentifier("data.control.muscles")
                    }
                    if id != .weeklySets && id != .workouts {
                        choiceLink(
                            id.exerciseRole, binding: $draft.exerciseKeys, choices: exercises,
                            multiple: id.multipleExercises, fallback: id.defaultExerciseLabel)
                            .accessibilityIdentifier("data.control.exercise")
                    }
                }
                if draft != StudyOptions() {
                    Button("Restore chart defaults") { draft = StudyOptions() }
                }
            }
            .navigationTitle("Customize chart")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        apply(draft)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
    }

    private func nativeName(_ study: StudyResult) -> String {
        switch study.figure {
        case .matrix: "Heatmap (default)"
        case .traces, .liftPanels: "Trend (default)"
        case .bars: "Bars (default)"
        case .table: "Table (default)"
        case .bandSets: "Bands (default)"
        case .attempts: "Attempt counts (default)"
        case .comparison: "Comparison (default)"
        case nil: "Chart default"
        }
    }

    private var exercises: [StudyChoice] {
        var names: [String: String] = [:]
        for session in history.sessions where !session.done.isEmpty {
            if id == .bands && !session.usesBands { continue }
            if id.needsExternalLoad && !EstimatedMax.estimates(session) { continue }
            names[session.key] = session.name
        }
        return names.map { StudyChoice(key: $0.key, name: $0.value) }.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private var defaultMuscles: String {
        if !draft.exerciseKeys.isEmpty { return "Exercise muscles" }
        return id == .repsOverTime ? StudyHistory.arms.map(\.rawValue).joined(separator: ", ") : "All muscles"
    }

    private func choiceLink(
        _ label: String, binding: Binding<[String]>, choices: [StudyChoice], multiple: Bool, fallback: String
    ) -> some View {
        let keys = binding.wrappedValue
        let text =
            keys.isEmpty
            ? fallback
            : (keys.count > 1 ? "\(keys.count) selected" : choices.first { $0.key == keys.first }?.name ?? "Selected")
        return NavigationLink {
            StudyChoiceList(title: label, fallback: fallback, choices: choices, multiple: multiple, keys: binding)
        } label: {
            LabeledContent(label, value: text)
        }
    }
}

private struct StudyChoice: Identifiable {
    var key: String
    var name: String
    var id: String { key }
}

private struct StudyChoiceList: View {
    let title: String
    let fallback: String
    let choices: [StudyChoice]
    let multiple: Bool
    @Binding var keys: [String]
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let (shown, correction) = SpellingCorrection.results(
            for: search, vocabulary: { choices.map(\.name) }, isEmpty: \.isEmpty
        ) { text in choices.filter { text.isEmpty || $0.name.localizedCaseInsensitiveContains(text) } }
        List {
            Section {
                row("Default · \(fallback)", selected: keys.isEmpty) {
                    keys = []
                    if !multiple { dismiss() }
                }
                ForEach(shown) { item in
                    row(item.name, selected: keys.contains(item.key)) {
                        if !multiple {
                            keys = [item.key]
                            dismiss()
                        } else if keys.contains(item.key) {
                            keys.removeAll { $0 == item.key }
                        } else {
                            keys.append(item.key)
                        }
                    }
                }
            } header: {
                if let correction { SpellingCorrectionNote(correction: correction) }
            }
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Find \(title.lowercased())")
        .searchAutocorrects()
    }

    private func row(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }.contentShape(.rect)
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}
