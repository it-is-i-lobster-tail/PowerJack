//
//  WorkoutSetView.swift
//  PowerJack
//
//  Created on 6/24/26.
//

import SwiftUI
import OSLog
import SwiftData

struct WorkoutSetView: View {
    let focusedSetField: FocusState<FocusedSetField?>.Binding
    // The text field fills its whole box so one light tap anywhere on it focuses it.
    // Sizes grow with the text size, so large text still fits.
    @ScaledMetric private var scaledFieldWidth = 76.0
    @ScaledMetric private var fieldHeight = 44.0
    @ScaledMetric private var scaledNumberWidth = 28.0
    @ScaledMetric private var weightLabelWidth = 43.0
    @ScaledMetric private var repsLabelWidth = 30.0
    private static let animationDuration = 0.050

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.workoutIsReadOnly) private var isReadOnly
    @Environment(\.workoutAllowsCorrections) private var allowsCorrections
    @Environment(IdleControls.self) private var idleControls: IdleControls?
    @AppStorage(AppSettings.Key.weightUnit) private var weightUnit = WeightUnit.deviceDefault
    @Bindable var workoutSet: WorkoutSet
    let repsOnly: Bool
    /// 1-based position within the set's type, so working sets count from 1 after the warmups.
    let number: Int
    /// Called with the new weight and the one it replaced.
    let onWeightChange: (Int?, Int?) -> Void

    // Text-backed so the model updates on every keystroke.
    @State private var repsText: String
    @State private var weightText: String
    @State private var repsSelection: TextSelection?
    @State private var weightSelection: TextSelection?
    /// Counts sets checked off here, so the success tap is felt for those and not for the watch's.
    @State private var checksHere = 0

    init(
        focusedSetField: FocusState<FocusedSetField?>.Binding,
        workoutSet: WorkoutSet,
        repsOnly: Bool = false,
        number: Int? = nil,
        onWeightChange: @escaping (Int?, Int?) -> Void = { _, _ in }
    ) {
        self.focusedSetField = focusedSetField
        self.workoutSet = workoutSet
        self.repsOnly = repsOnly
        self.number = number ?? workoutSet.order + 1
        self.onWeightChange = onWeightChange
        _repsText = State(initialValue: Self.text(forReps: workoutSet.reps, timed: workoutSet.workoutExerciseValue?.isTimed == true))
        _weightText = State(initialValue: Self.text(forWeight: workoutSet.weightTenthsPounds, in: .current))
    }

    /// A timed hold shows its reps as time, 5 seconds a rep, and takes time typed like a microwave.
    private var isTimed: Bool { workoutSet.workoutExerciseValue?.isTimed == true }

    private var repsIsFocused: Bool {
        focusedSetField.wrappedValue == .reps(workoutSet.id)
    }

    /// "W1" for warmups, "1" for working sets.
    private var setLabel: String {
        workoutSet.isWarmup ? "W\(number)" : "\(number)"
    }

    private var accessibilityName: String {
        workoutSet.isWarmup ? "Warmup \(number)" : "Set \(number)"
    }

    // Widths grow only so far, so the row still fits the screen at the largest text sizes.
    private var fieldWidth: Double { min(scaledFieldWidth, 100) }
    private var numberWidth: Double { min(scaledNumberWidth, 44) }
    /// At accessibility text sizes the "Weight" and "Reps" captions give their room to the numbers.
    /// The fields still say what they hold to VoiceOver.
    private var showsFieldCaptions: Bool { !dynamicTypeSize.isAccessibilitySize }

    private var statusDescription: String {
        switch workoutSet.status {
        case .complete: "Done"
        case .skipped: "Skipped"
        default: workoutSet.locked ? "Locked" : "Not done"
        }
    }

    private var weightIsFocused: Bool {
        focusedSetField.wrappedValue == .weight(workoutSet.id)
    }

    /// Loadable bodyweight at 0 reads "BW" until the field is tapped to add weight.
    private var showsBodyweight: Bool {
        workoutSet.addsToBodyweight && workoutSet.weightTenthsPounds == 0 && !weightIsFocused
    }

    private var isEditable: Bool {
        (!isReadOnly && workoutSet.status == .active && !workoutSet.locked) || isCorrecting
    }

    /// A logged set in the workout underway, or a logged or skipped set in an unlocked, finished workout:
    /// its weight and reps can be fixed in place, and it stays logged.
    private var isCorrecting: Bool {
        (allowsCorrections || !isReadOnly) && workoutSet.canCorrect
    }

    /// Zero reps are shown as invalid and never saved. A time is only checked once it's typed,
    /// since "130" starts as 0:01.
    private var repsInvalid: Bool {
        guard !(isTimed && repsIsFocused), let reps = Self.enteredReps(repsText, timed: isTimed) else { return false }
        return !WorkoutSet.isValidReps(reps)
    }

    private var isFullyLogged: Bool {
        workoutSet.reps != nil && (repsOnly || workoutSet.weightTenthsPounds != nil)
    }

    /// A set can only be checked off once its weight and reps are entered; a checked set can always be unchecked.
    /// A skipped warmup shows a check like a logged one: it's out of the way, and a tap opens it again.
    private var showsCheck: Bool {
        workoutSet.status == .complete || (workoutSet.isWarmup && workoutSet.status == .skipped)
    }

    /// A timed set still to do: its circle plays and stops the hold instead of checking it off.
    private var showsHoldControl: Bool {
        isTimed && workoutSet.status == .active && !workoutSet.locked && !isReadOnly
    }

    private var canToggleCompletion: Bool {
        guard !isReadOnly else { return false }
        if workoutSet.holdClock != nil { return true }
        if workoutSet.status == .skipped { return workoutSet.canReopenSkippedWarmup }
        guard !workoutSet.locked else { return false }
        if workoutSet.status == .complete { return true }
        return isFullyLogged && !repsInvalid
    }

    private var plannedRepsPrompt: Text {
        guard let plannedReps = workoutSet.repsPlanned else {
            // Build warmups aren't taken near failure, so they have no reps to leave in reserve.
            if workoutSet.isWarmup && workoutSet.workoutExerciseValue?.templateType == .hypertrophy {
                return Text("")
            }
            // Without a rep target, the prompt is the reps to leave, e.g. "2 left".
            guard let repsLeft = workoutSet.workoutExerciseValue?.rirTarget else { return Text("") }
            return Text("\(repsLeft) left")
        }

        return isTimed ? Text(HoldTime.text(reps: plannedReps)) : Text(plannedReps, format: .number)
    }

    /// Band exercises show a band box in the weight box's place.
    private var usesBands: Bool { workoutSet.workoutExerciseValue?.shownExercise?.usesBands == true }

    private var plannedWeightPrompt: Text {
        guard let plannedWeight = workoutSet.weightTenthsPlannedPounds else {
            return Text("")
        }

        return Text(plannedWeight == 0 ? "BW" : weightUnit.format(tenthsPounds: plannedWeight))
    }

    var body: some View {
        GlassEffectContainer(spacing: LayoutMetrics.compactSpacing) {
            HStack(alignment: .center, spacing: 6) {
                Text(setLabel)
                    .frame(width: numberWidth, alignment: .leading)
                    .font(workoutSet.isWarmup ? .callout.weight(.semibold) : .title3)
                    .foregroundStyle(workoutSet.isWarmup ? .secondary : .primary)

                if showsFieldCaptions {
                    Text(usesBands ? "Band" : "Weight")
                        .frame(width: weightLabelWidth, alignment: .trailing)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Group {
                    if usesBands {
                        BandBox(workoutSet: workoutSet, isEditable: isEditable, isCorrecting: isCorrecting, width: fieldWidth, height: fieldHeight) {
                            isCorrecting ? saveCorrection() : saveEntry()
                        }
                    } else if repsOnly {
                        // Bodyweight sets log reps only, so the weight box just says so.
                        Text("BW")
                            .foregroundStyle(.secondary)
                            .frame(width: fieldWidth, height: fieldHeight)
                            .accessibilityValue("Bodyweight")
                    } else {
                        TextField(
                            "Actual weight",
                            text: $weightText,
                            selection: $weightSelection,
                            prompt: plannedWeightPrompt
                        )
                        .keyboardType(.decimalPad)
                        .disabled(!isEditable)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(showsBodyweight ? Color.clear : Color.primary)
                        .overlay {
                            if showsBodyweight {
                                Text("BW").allowsHitTesting(false)
                            }
                        }
                        .frame(width: fieldWidth, height: fieldHeight)
                        .contentShape(.rect)
                        .onTapGesture { focus(.weight(workoutSet.id)) }
                        .focused(focusedSetField, equals: .weight(workoutSet.id))
                    }
                }
                .transition(
                    .scale(scale: 0.95, anchor: .center)
                    .combined(with: .opacity)
                )
                .glassEffect(
                    .regular.tint(fieldTint(isFocused: weightIsFocused, isInvalid: false)),
                    in: .rect(cornerRadius: 26)
                )
                .accessibilityLabel("\(accessibilityName) \(usesBands ? "band" : "weight")")

                if showsFieldCaptions {
                    Text(isTimed ? "Time" : "Reps")
                        .frame(width: repsLabelWidth, alignment: .trailing)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                TextField(
                    "Actual Reps",
                    text: $repsText,
                    selection: $repsSelection,
                    prompt: plannedRepsPrompt
                )
                .keyboardType(.numberPad)
                .disabled(!isEditable)
                .multilineTextAlignment(.center)
                .frame(width: fieldWidth, height: fieldHeight)
                .contentShape(.rect)
                .onTapGesture { focus(.reps(workoutSet.id)) }
                .foregroundStyle(repsInvalid ? .red : .primary)
                .focused(focusedSetField, equals: .reps(workoutSet.id))
                .transition(
                    .scale(scale: 0.95, anchor: .center)
                    .combined(with: .opacity)
                )
                .glassEffect(
                    .regular.tint(fieldTint(isFocused: repsIsFocused, isInvalid: repsInvalid)),
                    in: .rect(cornerRadius: 26)
                )
                .accessibilityLabel("\(accessibilityName) \(isTimed ? "time" : "reps")")
                .toolbar {
                    if isTimed && repsIsFocused {
                        ToolbarItemGroup(placement: .keyboard) {
                            TimeEntryBar(text: repsText)
                        }
                    }
                }

                Button(action: toggleCompletion) {
                    ZStack {
                        if showsHoldControl {
                            HoldCircle(clock: workoutSet.holdClock)
                        } else {
                            Image(systemName: "circle")
                                .font(.system(size: 35, weight: .thin))
                        }

                        if showsCheck {
                            Image(systemName: "checkmark")
                                .font(.system(size: 17, weight: .bold))
                                .transition(
                                    .symbolEffect(
                                        .drawOn,
                                        options: .speed(2.2)
                                    )
                                )
                                .foregroundStyle(.green)
                        } else if workoutSet.status == .skipped {
                            Image(systemName: "forward")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                        } else if workoutSet.locked {
                            Image(systemName: "lock")
                                .font(.system(size: 13, weight: .semibold))
                        }
                    }
                    // Only the circle is tappable, so taps near the reps field stay there.
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                }
                // A plain style stops the List from turning the whole row into this button.
                .buttonStyle(.plain)
                .disabled(!canToggleCompletion)
                .opacity(canToggleCompletion || workoutSet.locked ? 1 : VisualOpacity.light)
                .accessibilityLabel(accessibilityName)
                .accessibilityValue(statusDescription)
                .accessibilityHint(completionHint)
                // Felt as well as seen, with the phone on the bench.
                .sensoryFeedback(.success, trigger: checksHere)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 5)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .animation(.easeInOut(duration: Self.animationDuration), value: focusedSetField.wrappedValue)
            .powerJackGlassCard()
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .onChange(of: focusedSetField.wrappedValue) { _, field in
            // The whole value is selected on focus, so typing replaces it instead of adding to it.
            if field == .weight(workoutSet.id) {
                weightSelection = Self.selectingAll(weightText)
            } else if field == .reps(workoutSet.id) {
                repsSelection = Self.selectingAll(repsText)
            }
            // A fix that can't be saved, such as an emptied box, shows what's logged again.
            if isCorrecting {
                if field != .weight(workoutSet.id) {
                    weightText = Self.text(forWeight: workoutSet.weightTenthsPounds, in: weightUnit)
                }
                if field != .reps(workoutSet.id) {
                    repsText = Self.text(forReps: workoutSet.reps, timed: isTimed)
                }
            }
            // Typed time reads back as the 5 second step it was saved as, such as 47 as 0:45.
            if isTimed, field != .reps(workoutSet.id), !repsInvalid {
                repsText = Self.text(forReps: workoutSet.reps, timed: true)
            }
        }
        .onChange(of: repsText) { oldValue, newValue in
            updateReps(from: newValue, previous: oldValue)
        }
        .onChange(of: weightText) { oldValue, newValue in
            updateWeight(from: newValue, previous: oldValue)
        }
        .onChange(of: workoutSet.reps) { _, newValue in
            // Keep text in sync when the model changes elsewhere, e.g. completing with planned values.
            // A time being typed rounds as it goes ("1" is 0:00), so it's left as typed until done.
            if Self.enteredReps(repsText, timed: isTimed) != newValue, !repsInvalid, !(isTimed && repsIsFocused) {
                repsText = Self.text(forReps: newValue, timed: isTimed)
            }
        }
        .onChange(of: workoutSet.weightTenthsPounds) { _, newValue in
            if enteredWeight(weightText) != newValue {
                weightText = Self.text(forWeight: newValue, in: weightUnit)
            }
        }
        .onChange(of: isTimed) { _, timed in
            // A substitute or an edit can switch the exercise between reps and time.
            repsText = Self.text(forReps: workoutSet.reps, timed: timed)
        }
        .onChange(of: weightUnit) { _, unit in
            // Switching units in Settings mid-workout shows the same weight in the new unit.
            weightText = Self.text(forWeight: workoutSet.weightTenthsPounds, in: unit)
        }
        .onChange(of: weightIsFocused) { _, isFocused in
            // Tapping "BW" empties the box, so typed weight replaces the 0 instead of joining it.
            guard workoutSet.addsToBodyweight, workoutSet.weightTenthsPounds == 0 else { return }
            weightText = isFocused ? "" : Self.text(forWeight: 0, in: weightUnit)
        }
    }

    /// Lets a tap anywhere on a field's box focus it, not just on the text itself.
    private func focus(_ field: FocusedSetField) {
        guard isEditable else { return }
        idleControls?.noteSetTap()
        // Runs after the app-wide tap-outside handler so the new focus sticks.
        Task { focusedSetField.wrappedValue = field }
    }

    private func fieldTint(isFocused: Bool, isInvalid: Bool) -> Color {
        if isInvalid { return .red.opacity(VisualOpacity.light) }
        return isFocused
            ? .blue.opacity(VisualOpacity.light)
            : .gray.opacity(VisualOpacity.subtle)
    }

    private func updateReps(from text: String, previous: String) {
        guard isEditable else { return }
        let allowed = isTimed ? Self.timeInput(text, previous: previous) : Self.repsInput(text, previous: previous)
        if allowed != text {
            repsText = allowed
            return
        }
        // Zero reps are stored as nil so they can never be saved.
        let newValue = Self.enteredReps(allowed, timed: isTimed)
        guard newValue != workoutSet.reps else { return }
        if isCorrecting {
            if let newValue, WorkoutSet.isValidReps(newValue), workoutSet.correctReps(newValue) {
                saveCorrection()
            }
            return
        }
        workoutSet.reps = newValue
        saveEntry()
    }

    private func updateWeight(from text: String, previous: String) {
        guard isEditable else { return }
        let allowed = Self.weightInput(text, previous: previous, unit: weightUnit)
        if allowed != text {
            weightText = allowed
            return
        }
        // The box already shows the stored weight, e.g. after a unit switch. Reading it back would round it.
        guard text != Self.text(forWeight: workoutSet.weightTenthsPounds, in: weightUnit) else { return }
        // Stored in tenths of a pound whatever the unit, so a typed weight keeps its value.
        let newValue = enteredWeight(text)
        let previousValue = workoutSet.weightTenthsPounds
        guard newValue != previousValue else { return }
        // Logged sets after it keep what they logged. Sets still to do that held the old weight take the fix.
        if isCorrecting {
            if let newValue, workoutSet.correctWeight(newValue) {
                onWeightChange(newValue, previousValue)
                saveCorrection()
            }
            return
        }
        workoutSet.weightTenthsPounds = newValue
        onWeightChange(newValue, previousValue)
        saveEntry()
    }

    /// Saved as it's typed, so it's never lost and the watch shows it straight away.
    private func saveEntry() {
        modelContext.saveTraced("set entry")
    }

    /// Saved as it's typed, like a live entry, and copied to the long history if the program has ended.
    private func saveCorrection() {
        do {
            try HistoryArchive.correct(workoutSet, in: modelContext)
        } catch {
            Logger.persistence.error("Could not correct a set's saved history: \(error.localizedDescription)")
        }
        modelContext.saveTraced("set corrected")
    }

    /// In tenths of a pound. 0 is only a weight for loadable bodyweight, where it is bodyweight alone,
    /// as is an empty box.
    private func enteredWeight(_ text: String) -> Int? {
        let value = Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
        if value > 0 { return weightUnit.tenthsPounds(from: value) }
        return workoutSet.addsToBodyweight ? 0 : nil
    }

    /// Keeps typed reps to whole numbers from 0 to `WorkoutSet.maxReps`; anything else keeps `previous`.
    static func repsInput(_ text: String, previous: String) -> String {
        let digits = text.filter(\.isNumber)
        guard !digits.isEmpty else { return "" }
        guard digits.count <= String(WorkoutSet.maxReps).count,
              let reps = Int(digits), reps <= WorkoutSet.maxReps
        else { return previous }
        return digits
    }

    /// Keeps typed time to digits, with the colon it's shown with, up to `WorkoutSet.maxReps` (4:10);
    /// anything else keeps `previous`. Read like a microwave: "130" is 1:30 (see `HoldTime`).
    static func timeInput(_ text: String, previous: String) -> String {
        guard text.allSatisfy({ $0.isNumber || $0 == ":" }), text.filter({ $0 == ":" }).count <= 1 else { return previous }
        let digits = text.filter(\.isNumber)
        guard !digits.isEmpty else { return "" }
        guard String(digits.drop { $0 == "0" }).count <= 3,
              let seconds = HoldTime.seconds(typed: digits),
              seconds <= HoldTime.seconds(reps: WorkoutSet.maxReps)
        else { return previous }
        return text
    }

    /// The reps in a reps or time box: "9", or "0:45" and "45" for a timed set, rounded to the nearest 5 seconds.
    static func enteredReps(_ text: String, timed: Bool) -> Int? {
        timed ? HoldTime.reps(typed: text.filter(\.isNumber)) : Int(text)
    }

    /// Keeps typed weight from 0 to the heaviest weight a set can log in `unit`, to one decimal;
    /// anything else keeps `previous`. A digit typed after a lone 0 replaces it, so "0" then "2" reads "2".
    static func weightInput(_ text: String, previous: String, unit: WeightUnit = .pounds) -> String {
        let parts = text.split(omittingEmptySubsequences: false) { $0 == "." || $0 == "," }
        guard parts.count <= 2,
              parts.allSatisfy({ $0.allSatisfy(\.isNumber) }),
              parts[0].count <= String(Int(unit.maxEntry)).count,
              parts.count == 1 || parts[1].count <= 1
        else { return previous }

        let value = Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
        guard value <= unit.maxEntry else { return previous }
        if text.count > 1, text.first == "0", text.dropFirst().first?.isNumber == true {
            return String(text.dropFirst())
        }
        return text
    }

    private var completionHint: String {
        if showsCheck { return "Reopens the set" }
        guard showsHoldControl else { return "Logs the set at the weight and reps entered" }
        return workoutSet.holdClock == nil ? "Starts the hold after a 3 second count" : "Stops the hold and logs the time held"
    }

    private func toggleCompletion() {
        idleControls?.noteSetTap()
        if showsHoldControl {
            toggleHold()
            return
        }
        switch workoutSet.status {
        case .complete:
            workoutSet.start()
            // Saved now, so the watch shows the set open again and quitting doesn't lose it.
            modelContext.saveTraced("set reopened")
        case .skipped:
            workoutSet.reopenSkippedWarmup()
            modelContext.saveTraced("warmup reopened")
        default:
            withAnimation {
                completeSet()
            }
            if workoutSet.status == .complete { checksHere += 1 }
        }
    }

    /// Play starts the Get Set. The square cancels it, or ends the hold and logs the time held.
    private func toggleHold() {
        if workoutSet.holdClock == nil {
            guard workoutSet.startHold() else { return }
            modelContext.saveTraced("hold started")
        } else {
            withAnimation {
                if workoutSet.stopHold() { checksHere += 1 }
            }
            modelContext.saveTraced("hold stopped")
        }
    }

    private func completeSet() {
        if let workoutExercise = workoutSet.workoutExerciseValue {
            workoutExercise.completeSet(workoutSet)
        } else {
            workoutSet.complete()
        }
        modelContext.saveTraced("set logged")
    }

    private static func selectingAll(_ text: String) -> TextSelection {
        TextSelection(range: text.startIndex..<text.endIndex)
    }

    private static func text(forReps reps: Int?, timed: Bool) -> String {
        reps.map { HoldTime.repsText($0, timed: timed) } ?? ""
    }

    private static func text(forWeight tenthsPounds: Int?, in unit: WeightUnit) -> String {
        tenthsPounds.map(unit.format(tenthsPounds:)) ?? ""
    }
}

/// A timed set's circle: play to start, a dashed yellow ring with a square during Get Set, then a cyan
/// ring that fills clockwise as the hold runs, the opposite of the rest ring, which empties.
private struct HoldCircle: View {
    let clock: HoldClock?

    private static let size = 31.0
    private static let lineWidth = 2.5

    var body: some View {
        if let clock {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                running(clock, at: context.date)
            }
        } else {
            ZStack {
                Image(systemName: "circle")
                    .font(.system(size: 35, weight: .thin))
                Image(systemName: "play.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.cyan)
                    .offset(x: 1)
            }
        }
    }

    @ViewBuilder private func running(_ clock: HoldClock, at date: Date) -> some View {
        let phase = clock.phase(at: date)
        let color: Color = if case .getSet = phase { .yellow } else { .cyan }
        ZStack {
            if case .getSet = phase {
                Circle()
                    .strokeBorder(color, style: StrokeStyle(lineWidth: Self.lineWidth, dash: [4, 4.2]))
            } else {
                Circle()
                    .strokeBorder(Color.secondary.opacity(VisualOpacity.light), lineWidth: Self.lineWidth)
                Circle()
                    .inset(by: Self.lineWidth / 2)
                    .trim(from: 0, to: clock.fractionHeld(at: date))
                    .stroke(color, style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 10, height: 10)
        }
        .frame(width: Self.size, height: Self.size)
    }
}

/// Above the number pad while a time is typed: how to type it and the time it saves, to the nearest 5 seconds.
private struct TimeEntryBar: View {
    let text: String

    private var saved: String? {
        HoldTime.reps(typed: text.filter(\.isNumber)).map(HoldTime.text(reps:))
    }

    var body: some View {
        HStack {
            Text("Type 1 3 0 for 1:30")
                .foregroundStyle(.secondary)
            Spacer()
            Text(saved ?? "0:00")
                .font(.headline)
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: saved)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

/// A band set's band, in the weight box's place and size: a color dot and the band's name, the planned band
/// until one is picked. A tap opens the bands, lightest first. There's no number pad, so nothing new sits by the keyboard.
private struct BandBox: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var workoutSet: WorkoutSet
    let isEditable: Bool
    let isCorrecting: Bool
    let width: Double
    let height: Double
    let saved: () -> Void

    private var shown: Band? { BandList.band(workoutSet.upcomingBandID, context: modelContext) }
    private var isPlannedOnly: Bool { workoutSet.bandID == nil && workoutSet.bandPlannedID != nil }

    var body: some View {
        Menu {
            Picker("Band", selection: selection) {
                ForEach(workoutSet.workoutExerciseValue?.bandChoices(for: workoutSet) ?? []) { band in
                    Label { Text(band.name) } icon: { Image(systemName: "circle.fill") }
                        .tint(band.color.color)
                        .tag(band.storedID)
                }
            }
        } label: {
            label
                .frame(width: width, height: height)
                .contentShape(.rect)
        }
        // The band reads like a typed weight, not like a link.
        .tint(.primary)
        .disabled(!isEditable)
        .accessibilityValue(shown.map { isPlannedOnly ? "\($0.name), planned" : $0.name } ?? "None")
    }

    @ViewBuilder private var label: some View {
        if let shown {
            HStack(spacing: 5) {
                BandDot(color: shown.color, size: 10)
                Text(shown.name)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 6)
            .foregroundStyle(isPlannedOnly ? .secondary : .primary)
        } else {
            Text("—").foregroundStyle(.secondary)
        }
    }

    private var selection: Binding<UUID?> {
        Binding {
            workoutSet.upcomingBandID
        } set: { id in
            guard let id, let workoutExercise = workoutSet.workoutExerciseValue else { return }
            if isCorrecting {
                if workoutSet.correctBand(id) { saved() }
            } else {
                workoutExercise.enterBand(id, on: workoutSet)
                saved()
            }
        }
    }
}
