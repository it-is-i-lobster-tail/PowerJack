//
//  BuildForMeView.swift
//  PowerJack
//
//  The Build for Me form: a few quick choices, each with a default, then Build. The template opens
//  for review unsaved; nothing is stored until the lifter saves it. Fill the Rest uses the same form
//  with the template's type and days fixed, and builds only its empty days. With Apple's on-device
//  model, an "Anything else?" note shapes the picks; it is never stored.
//

import SwiftData
import SwiftUI

struct BuildForMeView: View {
    private enum Phase: Equatable {
        case choosing
        /// The day being picked and how many there are, once the model is picking days.
        case building(day: Int, of: Int)
        case notEnoughEquipment(String)
    }

    private enum Purpose {
        /// A new template. Called once it's saved, to leave the flow.
        case newTemplate(onSave: () -> Void)
        /// The lifter's template, handed back as reviewed: its empty days built, and any edit the
        /// lifter made on the review.
        case fill(onFill: (TemplateProgramDraft) -> Void)
    }

    private let purpose: Purpose
    /// Set for Fill the Rest.
    private let fill: FillTheRest?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.templateModel) private var model
    @Query private var exercises: [Exercise]
    @AppStorage(EquipmentChoice.storageKey) private var storedEquipment = ""
    // The Templates list moves to a new template's type.
    @AppStorage(TemplateType.selectionKey) private var listedType: TemplateType = .hypertrophy

    @State private var choices: BuildForMeChoices
    @State private var phase = Phase.choosing
    @State private var buildTask: Task<Void, Never>?
    @State private var review: TemplateProgramDraft?
    /// What the note ruled out, for the review.
    @State private var reviewNoteLine: String?
    /// "Anything else?" Kept only while the form is open, never stored.
    @State private var note = ""
    @FocusState private var noteIsFocused: Bool

    private let boxHeight: CGFloat = 85
    private let workoutsPerWeekOptions = Array(
        TemplateProgramDraft.minimumWorkoutsPerWeek...TemplateProgramDraft.maximumWorkoutsPerWeek
    )

    init(type: TemplateType, onSave: @escaping () -> Void) {
        purpose = .newTemplate(onSave: onSave)
        fill = nil
        var choices = BuildForMeChoices(type: type)
        choices.equipment = Self.storedEquipment
        choices.allowedLifts = AllowedLifts.saved
        _choices = State(initialValue: choices)
    }

    /// Fill the Rest for `fill`'s template.
    init(filling fill: FillTheRest, onFill: @escaping (TemplateProgramDraft) -> Void) {
        self.fill = fill
        purpose = .fill(onFill: onFill)
        var choices = fill.choices(equipment: Self.storedEquipment)
        choices.allowedLifts = AllowedLifts.saved
        _choices = State(initialValue: choices)
    }

    private static var storedEquipment: EquipmentChoice {
        EquipmentChoice(stored: UserDefaults.standard.string(forKey: EquipmentChoice.storageKey) ?? "")
    }



    var body: some View {
        content.traceScreen("Build for Me")
    }

    private var content: some View {
        GlassFormScaffold(
            navigationTitle: fill == nil ? "Build for Me" : "Fill the Rest",
            headerSystemImage: "wand.and.sparkles",
            headerTitle: fill == nil ? "Pick a few things and get a full template to review" : "Build the empty days around yours",
            focusedID: noteIsFocused ? AnyHashable(NoteField.id) : nil
        ) {
            // Fill the Rest keeps the template's type and days.
            Group {
                picker("Type", systemImage: "chart.line.uptrend.xyaxis", detail: fill == nil ? "How it progresses" : "From your template",
                       selection: $choices.type, options: TemplateType.allCases) { Text($0.name) }

                picker("Workouts per Week", systemImage: "calendar.badge.clock",
                       detail: fill == nil ? "Choose two to six workout days" : "From your template",
                       selection: $choices.workoutsPerWeek, options: workoutsPerWeekOptions) { Text($0, format: .number) }
            }
            .disabled(fill != nil)

            TemplateFocusSelectionLink(
                boxHeight: boxHeight,
                detail: "Optional, up to four",
                selectedMuscles: $choices.focus
            )

            EquipmentChips(choice: $choices.equipment)

            picker("Session Length", systemImage: "timer", detail: "Sets exercises per day",
                   selection: $choices.sessionMinutes, options: TemplateRequest.sessionLengths) { Text("\($0) min") }

            picker("Lean Toward", systemImage: "scalemass", detail: "Which kind of exercise comes first",
                   selection: $choices.lean, options: TemplateRequest.Lean.allCases) { Text($0.name) }

            Toggle(isOn: $choices.supersets) {
                FormFieldLabel(systemImage: "link", title: "Supersets", detail: "Pair small lifts to save time")
            }
            .padding(.horizontal, LayoutMetrics.sectionSpacing)
            .frame(maxWidth: .infinity, minHeight: boxHeight, maxHeight: boxHeight)
            .powerJackGlassCard(interactive: true)

            if model.isAvailable {
                NoteField(text: $note, isFocused: $noteIsFocused)
            }

            if case .notEnoughEquipment(let message) = phase {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } footer: {
            if case .building(let day, let total) = phase {
                HStack {
                    ProgressView()
                    Text(total > 1 ? "Day \(day) of \(total)" : "Building…")
                        .monospacedDigit()
                    Spacer()
                    Button("Cancel", action: cancel)
                }
                .padding(.vertical, 10)
            } else {
                FormSubmitButton(title: "Build", isEnabled: TemplatePrompts.wordCount(note) <= TemplatePrompts.maximumNoteWords,
                                 action: build)
            }
        }
        .onAppear { model.prewarm() }
        .onChange(of: choices) { _, newValue in
            storedEquipment = newValue.equipment.stored
            // A change might fix what the message names, so it waits for the next Build.
            if case .notEnoughEquipment = phase { phase = .choosing }
        }
        .navigationDestination(isPresented: isReviewing) {
            if let review {
                // Fill the Rest opens on the first day it built.
                BuildForMeReview(draft: review, discardTitle: fill == nil ? "Discard This Template?" : "Discard These Changes?",
                                 firstDay: fill?.emptyDays.first ?? 0, noteLine: reviewNoteLine, save: save)
            }
        }
    }

    private var isReviewing: Binding<Bool> {
        Binding(get: { review != nil }, set: { if !$0 { review = nil } })
    }

    private func picker<Option: Hashable, OptionLabel: View>(
        _ title: LocalizedStringKey,
        systemImage: String,
        detail: LocalizedStringKey,
        selection: Binding<Option>,
        options: [Option],
        @ViewBuilder optionLabel: @escaping (Option) -> OptionLabel
    ) -> some View {
        // The field picks from an optional; every choice here always has a value.
        let optional = Binding<Option?>(get: { selection.wrappedValue }, set: { $0.map { selection.wrappedValue = $0 } })
        return GlassPickerField(selection: optional, options: options, height: boxHeight) {
            FormFieldLabel(systemImage: systemImage, title: title, detail: detail)
        } optionLabel: { option in
            optionLabel(option)
        }
    }

    private func build() {
        phase = .building(day: 0, of: 0)
        let choices = choices
        let exercises = Self.inBuildOrder(exercises)
        let snapshot = exercises.map { BuilderExercise($0, uses: ($0.workoutExercisesValue ?? []).count) }
        let fill = fill
        let pinned = fill?.pinnedDays ?? [:]
        let build = ModelTemplateBuild(request: choices.request, exercises: snapshot, pinned: pinned,
                                       note: model.isAvailable ? note : "", model: model)
        buildTask = Task {
            // Lets the progress row show before the build runs.
            await Task.yield()
            let built = try? await build.run { day, total in phase = .building(day: day, of: total) }
            guard !Task.isCancelled else { return }
            if let built {
                let plan = built.plan
                phase = .choosing
                reviewNoteLine = built.avoidDropped
                    ? "Your note rules out too much to fill every day, so its limits weren't all kept."
                    : built.avoid.map { "From your note: \($0.summary)" }
                review = fill.map { $0.review(plan, request: choices.request, exercises: exercises) }
                    ?? plan.makeDraft(for: choices.request, exercises: exercises)
            } else {
                phase = .notEnoughEquipment(BuildForMeOutcome.message(for: choices, exercises: snapshot, pinned: pinned))
            }
        }
    }

    /// Built-ins in catalog order, then the lifter's own by name. The builder breaks ties by this
    /// order, and a fetch comes back in no fixed order, so the same choices always build the same template.
    static func inBuildOrder(_ exercises: [Exercise]) -> [Exercise] {
        let catalogOrder = Dictionary(uniqueKeysWithValues: ExerciseCatalog.entries.enumerated().map { ($1.id, $0) })
        return exercises.sorted { first, second in
            let firstRank = first.catalogID.flatMap { catalogOrder[$0] } ?? Int.max
            let secondRank = second.catalogID.flatMap { catalogOrder[$0] } ?? Int.max
            return firstRank != secondRank ? firstRank < secondRank : first.exerciseName < second.exerciseName
        }
    }

    private func save(_ reviewed: TemplateProgramDraft) throws {
        switch purpose {
        case .newTemplate(let onSave):
            guard let template = try reviewed.insertNewTemplate(into: modelContext) else { return }
            listedType = template.templateType
            onSave()
        case .fill(let onFill):
            onFill(reviewed)
        }
    }

    private func cancel() {
        buildTask?.cancel()
        buildTask = nil
        phase = .choosing
    }
}

/// "Anything else?": a sentence or two the model reads, with a live word count.
private struct NoteField: View {
    static let id = "note"

    @Binding var text: String
    var isFocused: FocusState<Bool>.Binding

    private var words: Int { TemplatePrompts.wordCount(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutMetrics.compactSpacing) {
            HStack(alignment: .firstTextBaseline) {
                FormFieldLabel(systemImage: "text.bubble", title: "Anything Else?", detail: "Optional, a sentence or two")
                Text("\(words)/\(TemplatePrompts.maximumNoteWords)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(words > TemplatePrompts.maximumNoteWords ? .orange : .secondary)
                    .accessibilityLabel("\(words) of \(TemplatePrompts.maximumNoteWords) words")
            }
            TextField("Like \"Bringing up my upper chest. No overhead pressing.\"", text: $text, axis: .vertical)
                .lineLimit(3...6)
                .textInputAutocapitalization(.sentences)
                .accessibilityLabel("Anything else")
                .focused(isFocused)
        }
        .padding(LayoutMetrics.sectionSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .powerJackGlassCard(interactive: true)
        .id(Self.id)
    }
}

extension TemplateRequest.Lean {
    var name: String {
        switch self {
        case .freeWeights: "Free Weights"
        case .mix: "Mix"
        case .machines: "Machines and Cables"
        }
    }
}

#Preview("Build for Me") {
    NavigationPreviewHost(modelContainer: PowerJackSeed.exercises().container) {
        BuildForMeView(type: .hypertrophy, onSave: {})
    }
}
