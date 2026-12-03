//
//  MuscleBarChart.swift
//  PowerJack
//
//  One labeled bar per muscle or lift, sized against the longest bar, with the value riding at its end.
//  Used by the workout summary, the Data tab's sets-per-muscle card and Set Volume.
//

import SwiftUI

struct MuscleBar: Identifiable, Equatable {
    /// The muscle's raw value, or another stable key such as a lift's name.
    let id: String
    let name: String
    /// Nil for a bar that isn't a muscle, such as a lift.
    let muscle: Muscle?
    let value: Double
    /// `nil` uses the app's tint.
    var color: Color? = nil
    /// `nil` shows the value in the primary color.
    var valueColor: Color? = nil
    /// Small secondary text after the value, e.g. "usual 8".
    var note: String? = nil
    /// Read by VoiceOver after the value, e.g. a volume tier.
    var accessibilityNote: String? = nil
    /// Dimmed while another row has the focus.
    var faded = false

    init(muscle: Muscle, value: Double, color: Color? = nil, valueColor: Color? = nil, note: String? = nil,
         accessibilityNote: String? = nil, faded: Bool = false) {
        self.init(id: muscle.rawValue, name: muscle.rawValue.capitalized, muscle: muscle, value: value, color: color,
                  valueColor: valueColor, note: note, accessibilityNote: accessibilityNote, faded: faded)
    }

    init(id: String, name: String, muscle: Muscle? = nil, value: Double, color: Color? = nil, valueColor: Color? = nil,
         note: String? = nil, accessibilityNote: String? = nil, faded: Bool = false) {
        self.id = id
        self.name = name
        self.muscle = muscle
        self.value = value
        self.color = color
        self.valueColor = valueColor
        self.note = note
        self.accessibilityNote = accessibilityNote
        self.faded = faded
    }
}

struct MuscleBarChart: View {
    enum Reveal {
        /// Each row fades in and then grows, one at a time. Suits a short list shown once.
        case rowByRow
        /// Names show from the start. Every bar grows at once, only the first time any such chart appears
        /// after launch, and later changes animate in place.
        case oncePerLaunch
    }

    /// Set once a `.oncePerLaunch` chart has grown its bars, so later visits open on full bars.
    private static var hasGrown = false

    private static let startDelay: TimeInterval = 0.35
    private static let fadeDuration: TimeInterval = 0.35
    private static let growDuration: TimeInterval = 1.0
    /// Row-by-row timings, kept short so a long list of muscles still finishes quickly.
    private static let rowFadeDuration: TimeInterval = 0.2
    private static let rowGrowDuration: TimeInterval = 0.6
    /// Room kept at the end of the longest bar for the value, e.g. "12 sets".
    private static let valueWidth: CGFloat = 76

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Room for a value with a note, e.g. "14 · usual 8".
    @ScaledMetric(relativeTo: .headline) private var notedValueWidth: CGFloat = 96

    let bars: [MuscleBar]
    var reveal: Reveal = .oncePerLaunch
    /// Decimal places shown for values, e.g. 0 for whole sets.
    var fractionDigits = 0
    /// Short unit after the value, e.g. "sets". `nil` shows the number alone.
    var unit: ((Double) -> String)? = nil
    /// Unit read by VoiceOver after the value, e.g. "sets per week".
    var spokenUnit: (Double) -> String = { $0 == 1 ? "set" : "sets" }
    /// The navigation value each row opens. `nil` leaves the rows still.
    var link: ((Muscle) -> any Hashable)? = nil
    /// Runs with the row's id when a row is tapped, for rows that don't open a page.
    var tap: ((String) -> Void)? = nil
    /// At accessibility text sizes, put each name above its bar so the bar keeps its room.
    var stacksAtLargeText = false
    /// Always put each name above its bar, for long names such as lifts.
    var namesAbove = false

    /// Rows whose label is on screen.
    @State private var shownRows = 0
    /// Rows whose bar has grown to its full length.
    @State private var filledRows = 0
    /// Whether a `.oncePerLaunch` chart's bars have grown.
    @State private var grown = MuscleBarChart.hasGrown

    private var longestValue: Double { max(bars.map(\.value).max() ?? 0, 1) }
    private var stacked: Bool { namesAbove || (stacksAtLargeText && typeSize.isAccessibilitySize) }

    var body: some View {
        VStack(alignment: .leading, spacing: namesAbove ? 18 : stacked ? 28 : 14) {
            ForEach(Array(bars.enumerated()), id: \.element.id) { index, bar in
                if let link, let muscle = bar.muscle {
                    linked(link(muscle)) { row(bar, index: index) }
                        .buttonStyle(.plain)
                } else if let tap {
                    Button { tap(bar.id) } label: { row(bar, index: index) }
                        .buttonStyle(.plain)
                } else {
                    row(bar, index: index)
                }
            }
        }
        .animation(.easeOut(duration: Self.fadeDuration), value: bars)
        .task {
            try? await revealRows()
        }
        .onDisappear {
            // Coming back replays a row-by-row reveal.
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) {
                shownRows = 0
                filledRows = 0
            }
        }
    }

    private func row(_ bar: MuscleBar, index: Int) -> some View {
        let name = Text(bar.name)
            .font(.headline)
            .opacity(reveal == .oncePerLaunch || index < shownRows ? 1 : 0)
        let valueBar = ValueBar(
            value: bar.value,
            fraction: bar.value / longestValue,
            progress: (reveal == .oncePerLaunch ? grown : index < filledRows) ? 1 : 0,
            color: bar.color,
            fractionDigits: fractionDigits,
            unit: unit,
            valueColor: bar.valueColor,
            note: bar.note,
            valueWidth: bars.contains { $0.note != nil } ? notedValueWidth : Self.valueWidth
        )
        return Group {
            if stacked {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        name
                        Spacer()
                        chevron
                    }
                    valueBar
                }
            } else {
                HStack(spacing: 12) {
                    // The hidden names keep this column as wide as the widest, so every bar starts at the same x.
                    ZStack(alignment: .leading) {
                        ForEach(bars) { Text($0.name).font(.headline).hidden() }
                        name
                    }
                    valueBar
                    chevron
                }
            }
        }
        .opacity(bar.faded ? 0.35 : 1)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(bar.name)
        .accessibilityValue(accessibilityValue(for: bar))
    }

    @ViewBuilder private var chevron: some View {
        if link != nil {
            Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
        }
    }

    /// Opens the type-erased value as its real type, so the stack's matching destination handles it.
    private func linked<Value: Hashable, Label: View>(_ value: Value, @ViewBuilder label: () -> Label)
        -> NavigationLink<Label, Never> {
        NavigationLink(value: value, label: label)
    }

    private func accessibilityValue(for bar: MuscleBar) -> String {
        let value = bar.value.formatted(.number.precision(.fractionLength(0...fractionDigits)))
        return [ "\(value) \(spokenUnit(bar.value))", bar.accessibilityNote ]
            .compactMap { $0 }
            .joined(separator: ", ")
    }

    private func revealRows() async throws {
        if reveal == .oncePerLaunch && grown { return }
        guard !reduceMotion else {
            shownRows = bars.count
            filledRows = bars.count
            grown = true
            Self.hasGrown = true
            return
        }

        try await Task.sleep(for: .seconds(Self.startDelay))
        switch reveal {
        case .oncePerLaunch:
            Self.hasGrown = true
            withAnimation(.easeOut(duration: Self.growDuration)) {
                grown = true
            }
        case .rowByRow:
            // The label appears, then its bar grows to length while the value climbs.
            for index in bars.indices {
                withAnimation(.easeOut(duration: Self.rowFadeDuration)) {
                    shownRows = index + 1
                }
                try await Task.sleep(for: .seconds(Self.rowFadeDuration))

                withAnimation(.easeOut(duration: Self.rowGrowDuration)) {
                    filledRows = index + 1
                }
                try await Task.sleep(for: .seconds(Self.rowGrowDuration))
            }
        }
    }
}

/// Value, length and growth are all animatable, so the number climbs frame by frame with the bar.
private struct ValueBar: View, Animatable {
    private static let height: CGFloat = 28

    var value: Double
    var fraction: Double
    /// 0 is an empty bar, 1 is full length.
    var progress: Double
    let color: Color?
    let fractionDigits: Int
    let unit: ((Double) -> String)?
    let valueColor: Color?
    let note: String?
    /// Room kept at the end of the longest bar for the value.
    let valueWidth: CGFloat

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { AnimatablePair(value, AnimatablePair(fraction, progress)) }
        set {
            value = newValue.first
            fraction = newValue.second.first
            progress = newValue.second.second
        }
    }

    /// Rounded down so a climbing count never shows a value it hasn't reached.
    private var shownValue: Double {
        let scale = pow(10, Double(fractionDigits))
        return (value * progress * scale).rounded(.down) / scale
    }

    private var fill: AnyShapeStyle {
        color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(TintShapeStyle())
    }

    var body: some View {
        GeometryReader { proxy in
            let fullWidth = max(0, proxy.size.width - valueWidth)

            HStack(spacing: 0) {
                Capsule()
                    .fill(fill)
                    .frame(width: fullWidth * fraction * progress)

                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(shownValue, format: .number.precision(.fractionLength(0...fractionDigits)))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(valueColor ?? .primary)
                    if let unit {
                        Text(unit(shownValue))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if let note {
                        Text("· \(note)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize()
                .opacity(progress > 0 ? 1 : 0)
                // An empty bar puts the value at the start of the row.
                .padding(.leading, fraction > 0 ? LayoutMetrics.compactSpacing : 0)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: Self.height)
    }
}

#Preview("MuscleBarChart") {
    MuscleBarChart(
        bars: [
            MuscleBar(muscle: .chest, value: 14.5, color: VolumeTier.maxGrowth.color),
            MuscleBar(muscle: .back, value: 9, color: VolumeTier.growth.color),
            MuscleBar(muscle: .calves, value: 1.5, color: VolumeTier.tooLittle.color),
        ],
        fractionDigits: 1
    )
    .padding()
}
