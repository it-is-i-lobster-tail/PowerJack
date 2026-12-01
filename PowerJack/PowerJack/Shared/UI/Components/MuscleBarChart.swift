//
//  MuscleBarChart.swift
//  PowerJack
//
//  One labeled bar per muscle, sized against the longest bar, with the value riding at its end.
//  Used by the workout summary. `ValueBar` also draws the Data tab's sets-per-muscle card.
//

import SwiftUI

struct MuscleBar: Identifiable, Equatable {
    let muscle: Muscle
    let value: Double
    /// `nil` uses the app's tint.
    var color: Color? = nil
    /// Read by VoiceOver after the value, e.g. a volume tier.
    var accessibilityNote: String? = nil

    var id: Muscle { muscle }
}

struct MuscleBarChart: View {
    enum Reveal {
        /// Each row fades in and then grows, one at a time. Suits a short list shown once.
        case rowByRow
        /// Every bar grows at once, and later changes animate in place.
        case together
    }

    private static let startDelay: TimeInterval = 0.35
    private static let fadeDuration: TimeInterval = 0.35
    private static let growDuration: TimeInterval = 1.0
    /// Row-by-row timings, kept short so a long list of muscles still finishes quickly.
    private static let rowFadeDuration: TimeInterval = 0.2
    private static let rowGrowDuration: TimeInterval = 0.6

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let bars: [MuscleBar]
    var reveal: Reveal = .together
    /// Decimal places shown for values, e.g. 0 for whole sets.
    var fractionDigits = 0
    /// Short unit after the value, e.g. "sets". `nil` shows the number alone.
    var unit: ((Double) -> String)? = nil
    /// Unit read by VoiceOver, e.g. "sets per week".
    var spokenUnit = "sets"

    /// Rows whose label is on screen.
    @State private var shownRows = 0
    /// Rows whose bar has grown to its full length.
    @State private var filledRows = 0

    private var longestValue: Double { max(bars.map(\.value).max() ?? 0, 1) }

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 14) {
            ForEach(Array(bars.enumerated()), id: \.element.id) { index, bar in
                GridRow {
                    Text(bar.muscle.rawValue.capitalized)
                        .font(.headline)
                        .opacity(index < shownRows ? 1 : 0)

                    ValueBar(
                        value: bar.value,
                        fraction: bar.value / longestValue,
                        progress: index < filledRows ? 1 : 0,
                        color: bar.color,
                        fractionDigits: fractionDigits,
                        unit: unit
                    )
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(bar.muscle.rawValue.capitalized)
                .accessibilityValue(accessibilityValue(for: bar))
            }
        }
        .animation(.easeOut(duration: Self.fadeDuration), value: bars)
        .task {
            try? await revealRows()
        }
    }

    private func accessibilityValue(for bar: MuscleBar) -> String {
        let value = bar.value.formatted(.number.precision(.fractionLength(0...fractionDigits)))
        return [ "\(value) \(spokenUnit)", bar.accessibilityNote ]
            .compactMap { $0 }
            .joined(separator: ", ")
    }

    private func revealRows() async throws {
        guard !reduceMotion else {
            shownRows = bars.count
            filledRows = bars.count
            return
        }

        try await Task.sleep(for: .seconds(Self.startDelay))
        switch reveal {
        case .together:
            withAnimation(.easeOut(duration: Self.fadeDuration)) {
                shownRows = bars.count
            }
            withAnimation(.easeOut(duration: Self.growDuration)) {
                filledRows = bars.count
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
struct ValueBar: View, Animatable {
    private static let height: CGFloat = 28
    /// The marker stands a little taller than the bar so it reads over any fill.
    private static let markerHeight: CGFloat = 36
    private static let markerWidth: CGFloat = 2

    var value: Double
    var fraction: Double
    /// 0 is an empty bar, 1 is full length.
    var progress: Double
    let color: Color?
    let fractionDigits: Int
    let unit: ((Double) -> String)?
    /// Where to draw a short vertical line, as a fraction of full length, e.g. a usual week.
    var marker: Double? = nil
    /// `nil` shows the value in the primary color.
    var valueColor: Color? = nil
    /// Room kept at the end of the longest bar for the value, e.g. "12 sets".
    var valueWidth: CGFloat = 76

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

    /// The marker fades in over the last stretch of growth, so it appears as the bar lands.
    private var markerOpacity: Double {
        min(max((progress - 0.8) / 0.2, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let fullWidth = max(0, proxy.size.width - valueWidth)
            let barWidth = fullWidth * fraction * progress
            let markerX = marker.map { min(max(fullWidth * $0, Self.markerWidth / 2), fullWidth) }
            // The value rides the bar's end, but steps past the marker so the two never overlap.
            let valueStart = max(barWidth, (markerX ?? 0) + Self.markerWidth / 2)

            HStack(spacing: LayoutMetrics.compactSpacing) {
                Capsule()
                    .fill(fill)
                    .frame(width: barWidth)
                    .frame(width: valueStart, alignment: .leading)

                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(shownValue, format: .number.precision(.fractionLength(0...fractionDigits)))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(valueColor ?? .primary)
                    if let unit {
                        Text(unit(shownValue))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize()
                .opacity(progress > 0 ? 1 : 0)
            }
            .frame(maxHeight: .infinity)
            .overlay(alignment: .leading) {
                if let markerX {
                    Capsule()
                        .fill(.primary)
                        .frame(width: Self.markerWidth, height: Self.markerHeight)
                        .offset(x: markerX - Self.markerWidth / 2)
                        .opacity(markerOpacity)
                }
            }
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
