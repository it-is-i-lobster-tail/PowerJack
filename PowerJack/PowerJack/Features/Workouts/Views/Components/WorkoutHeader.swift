//
//  WorkoutHeader.swift
//  PowerJack
//
//  The workout header always shows the page's exercise name and equipment.
//  Between pages its width follows the swipe, from one exercise's bubble to the next.
//

import SwiftUI

/// The superset an exercise page belongs to, shown in the pill in the color of its bar.
struct WorkoutPageSuperset {
    let letter: String
    let color: Color
    let partners: [String]

    init(letter: String, color: Color, partners: [String]) {
        self.letter = letter
        self.color = color
        self.partners = partners
    }

    init?(_ workoutExercise: WorkoutExercise) {
        guard let index = workoutExercise.supersetIndex else { return nil }
        self.init(letter: Workout.supersetLetter(at: index),
                  color: SupersetStyle.color(at: index),
                  partners: workoutExercise.supersetPartners.compactMap { $0.shownExercise?.exerciseName })
    }

    /// e.g. "Superset A".
    var title: String { "Superset \(letter)" }
}

enum WorkoutPageHeader {
    case exercise(Exercise?, superset: WorkoutPageSuperset? = nil), review

    var title: String {
        switch self {
        case .exercise(let exercise, _): exercise?.exerciseName ?? "Exercise"
        case .review: "Review"
        }
    }

    var equipment: String? {
        if case .exercise(let exercise, _) = self { return exercise?.isCardio == true ? "Wind Run" : exercise?.equipmentDisplayName }
        return nil
    }

    var superset: WorkoutPageSuperset? {
        if case .exercise(_, let superset) = self { return superset }
        return nil
    }
}

struct WorkoutHeader: View {
    @Environment(\.workoutHeaderRest) private var rest
    @Environment(\.workoutHeaderHold) private var hold

    let pages: [WorkoutPageHeader]
    let pageScroll: ExercisePageScroll
    var showsHeartRate = false
    /// Opens the page exercise's rep maxes. A running rest keeps the tap for itself.
    var onTap: (() -> Void)? = nil

    /// Whether the pill keeps a slot for the heart rate. Only the slot reads each new reading,
    /// so a changing number never redraws or resizes the rest of the pill.
    private var heartRate: HeartRateSlot.Mode? {
        showsHeartRate && WorkoutHeartRate.shared.hasReading ? .live : nil
    }

    private var position: CGFloat {
        min(max(0, pageScroll.position), CGFloat(max(0, pages.count - 1)))
    }

    private var visiblePage: WorkoutPageHeader {
        pages.isEmpty ? .review : pages[Int(position.rounded(.toNearestOrEven))]
    }

    private var pageLabel: String {
        [visiblePage.title, visiblePage.superset.map { SupersetStyle.fullLabel(partners: $0.partners) }, visiblePage.equipment]
            .compactMap(\.self)
            .joined(separator: ", ")
    }

    /// The pages on either side of a swipe, and how far it has gone from the first to the second.
    private var swipe: (from: WorkoutPageHeader, to: WorkoutPageHeader, progress: CGFloat)? {
        guard pages.count > 1 else { return nil }
        let from = Int(position.rounded(.down))
        let progress = position - CGFloat(from)
        guard progress > 0.001, from + 1 < pages.count else { return nil }
        return (pages[from], pages[from + 1], progress)
    }

    var body: some View {
        ZStack {
            // Reserve the widest page title before the swipe starts. The toolbar can still
            // constrain long titles to the space between its leading and trailing buttons.
            ForEach(pages.indices, id: \.self) { index in
                HeaderLabel(page: pages[index], rest: rest?.period, heartRate: heartRate.map { _ in .placeholder })
                    .hidden()
                    .accessibilityHidden(true)
            }
        }
        .overlay {
            pill.fixedSize(horizontal: false, vertical: true)
                .opacity(hold == nil ? 1 : 0)
                .accessibilityHidden(hold != nil)
                .allowsHitTesting(hold == nil)
        }
        // A running hold takes the whole pill, in its own colors.
        .overlay {
            if let hold {
                HoldPill(clock: hold)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: rest != nil)
        .animation(.easeInOut(duration: 0.25), value: hold)
    }

    private var pill: some View {
        let swipe = swipe
        return SwipeWidthLayout(progress: swipe?.progress ?? 0) {
            HeaderLabel(page: visiblePage, rest: rest?.period, heartRate: heartRate, showsCountdown: swipe == nil, showsPageText: swipe == nil)
            // Mid-swipe each page carries its own timer, so it slides with that page's superset tag.
            if let swipe {
                HeaderLabel(page: swipe.from, rest: rest?.period, heartRate: heartRate, showsCountdown: true)
                    .accessibilityHidden(true)
                HeaderLabel(page: swipe.to, rest: rest?.period, heartRate: heartRate, showsCountdown: true)
                    .accessibilityHidden(true)
            }
        }
        .clipShape(.capsule)
        .background { Color.clear.glassEffect(.powerJackBar, in: .capsule) }
        .contentShape(.capsule)
        .gesture(TapGesture().onEnded(tap), isEnabled: rest != nil || onTap != nil)
        .accessibilityElement(children: rest == nil ? .ignore : .combine)
        .modifier(HeartRateAccessibilityLabel(pageLabel: pageLabel, includesHeartRate: heartRate != nil, isEnabled: rest == nil))
        .accessibilityAddTraits(rest == nil && onTap == nil ? [] : .isButton)
        .accessibilityHint(rest == nil && onTap != nil ? "Shows your best weights" : "")
        .accessibilityAddTraits(.isHeader)
        .accessibilityAction(.default, tap)
    }

    private func tap() {
        if let rest { rest.onTap() } else { onTap?() }
    }
}

/// The exercise name, then a line with its superset and equipment. A running rest timer takes the
/// equipment's place. The superset is in the color of its bar.
private struct HeaderLabel: View {
    let page: WorkoutPageHeader
    let rest: RestPeriod?
    let heartRate: HeartRateSlot.Mode?
    var showsCountdown = false
    var showsPageText = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(page.title)
                    .font(.headline)
                    .minimumScaleFactor(0.01)
                if let heartRate {
                    HeartRateSlot(mode: heartRate)
                }
            }
            .opacity(showsPageText ? 1 : 0)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let superset = page.superset {
                    Label(superset.title, systemImage: "link")
                        .labelStyle(.titleAndIcon)
                        // A touch smaller than the equipment, so it reads as a tag.
                        .font(.footnote)
                        .foregroundStyle(superset.color)
                        .opacity(showsPageText ? 1 : 0)
                        .accessibilityLabel(SupersetStyle.fullLabel(partners: superset.partners))
                }
                detail
            }
            .font(.subheadline)
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    /// The equipment, or a running rest timer in its place.
    @ViewBuilder
    private var detail: some View {
        if let rest {
            // Measure the widest countdown state, so the label keeps its width as the seconds change.
            ZStack {
                Text("Rest " + Duration.seconds(Int(rest.duration.rounded(.up))).minuteSecondText)
                Text("Start set")
            }
            .monospacedDigit()
            .padding(.leading, 16)
            .hidden()
            .overlay {
                if showsCountdown { HeaderRestSubtitle(rest: rest).fixedSize() }
            }
        } else if let equipment = page.equipment {
            Text(equipment)
                .foregroundStyle(.secondary)
                .opacity(showsPageText ? 1 : 0)
        }
    }
}

/// The heart and number beside the exercise name, always the same size. Its own view, so each new
/// reading redraws only this.
private struct HeartRateSlot: View {
    enum Mode { case live, placeholder }

    let mode: Mode

    var body: some View {
        WorkoutHeartRateLabel(
            bpm: mode == .live ? WorkoutHeartRate.shared.bpm : nil,
            font: .caption2.weight(.medium),
            showsUnit: false,
            usesZoneStyle: true
        )
        .foregroundStyle(.secondary)
    }
}

/// The pill's spoken label. Reads the heart rate here rather than in the header, so a new reading
/// only updates the label.
private struct HeartRateAccessibilityLabel: ViewModifier {
    let pageLabel: String
    let includesHeartRate: Bool
    let isEnabled: Bool

    func body(content: Content) -> some View {
        let bpm = includesHeartRate ? WorkoutHeartRate.shared.bpm : nil
        let label = [pageLabel, bpm.map { "Heart rate, \($0) beats per minute" }].compactMap(\.self).joined(separator: ", ")
        content.accessibilityLabel(label, isEnabled: isEnabled)
    }
}

private struct HeaderRestSubtitle: View {
    let rest: RestPeriod

    var body: some View {
        TimelineView(.periodic(from: rest.startedAt, by: 1)) { context in
            let date = context.date.addingTimeInterval(0.05)
            let ready = !rest.isResting(at: date)
            let seconds = Int(rest.remaining(at: date).rounded(.up))
            HStack(spacing: 4) {
                RestIslandRing(fractionRemaining: rest.fractionRemaining(at: date), isReady: ready, lineWidth: 1.5)
                    .frame(width: 12, height: 12)
                    .accessibilityHidden(true)
                Text(ready ? "Start set" : "Rest " + Duration.seconds(seconds).minuteSecondText)
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.easeOut(duration: 0.16), value: seconds)
            }
            .foregroundStyle(ready ? Color.green : .orange)
            .animation(.easeInOut(duration: 0.18), value: ready)
        }
    }
}
