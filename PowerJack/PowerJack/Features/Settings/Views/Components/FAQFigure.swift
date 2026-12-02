//
//  FAQFigure.swift
//  PowerJack
//
//  The FAQ's diagrams of how training progresses, in plain words. Keep them in step with the
//  progression rules: each one simplifies what all three kinds of programs do.
//

import Charts
import SwiftUI

struct FAQFigure: View {
    let figure: FAQ.Figure

    var body: some View {
        switch figure {
        case .repSteps:
            ExampleBars(title: "Working reps at 100 lb", unit: "reps", rows: [
                ("Week 1 · set 1", 8), ("Week 1 · set 2", 9),
                ("Week 2 · set 1", 9), ("Week 2 · set 2", 10),
                ("Week 3 · set 1", 10), ("Week 3 · set 2", 11),
            ])
        case .backOffWeights:
            ExampleBars(title: "Back-off load before equipment rounding", unit: "lb", rows: [
                ("1 rep left", 172.8), ("2 reps left", 180), ("3 reps left", 184.5),
            ])
        case .deloadSets:
            ExampleBars(title: "Working sets for one exercise", unit: "sets", rows: [
                ("Build week", 4), ("Lighter week", 2),
            ])
        case .weeklyLoop:
            WeeklyLoopChart()
        case .block:
            BlockChart()
        case .programLengths:
            ProgramLengthsChart()
        case .hypertrophy:
            HypertrophyChart()
        case .strength:
            StrengthChart()
        case .powerJack:
            PowerJackChart()
        case .pain:
            PainChart()
        case .breaks:
            BreaksChart()
        }
    }
}

private struct ExampleBars: View {
    let title: String
    let unit: String
    let rows: [(label: String, value: Double)]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            ForEach(rows, id: \.label) { row in
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(row.label) · \(row.value.formatted()) \(unit)")
                        .font(.caption)
                    Chart {
                        BarMark(x: .value(unit, row.value))
                            .foregroundStyle(ChartPalette.primary(scheme))
                    }
                    .chartXScale(domain: 0...(rows.map(\.value).max() ?? 1))
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .frame(height: 8)
                    .accessibilityHidden(true)
                }
            }
        }
    }
}

/// Lift, rate and finish the week, then the checks each exercise goes through before next week is planned.
private struct WeeklyLoopChart: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowStep(number: 1, title: "Lift your sets", detail: "Each set is filled in with its target. Change it if you did something different, then tap the circle.")
            FlowArrow()
            FlowStep(number: 2, title: "Rate each exercise", detail: "How many more good reps you had left, and whether anything hurt.")
            FlowArrow()
            FlowStep(number: 3, title: "Finish the week", detail: "Then, for each exercise:")
            FlowArrow()
            FlowQuestion(title: "Did it hurt?")
            FlowOutcome(tone: .easeOff, when: "Moderate or worse", title: "Back off", detail: "No increases until it settles, and lighter if it's bad.")
            FlowArrow(label: "None, mild or noticeable")
            FlowQuestion(title: "Lighter week due?", detail: "At the end of each block")
            FlowOutcome(tone: .easeOff, when: "Yes", title: "Lighter week", detail: "About half the sets, at about 90% of the weight.")
            FlowArrow(label: "No")
            FlowQuestion(title: "How did it feel?", detail: "Compared with its aim")
            FlowOutcome(tone: .hold, when: "Harder than the aim", title: "Hold", detail: "The same target again, or a little lighter if you fell well short.")
            FlowOutcome(tone: .stepUp, when: "Right on the aim", title: "Step up", detail: "One more rep, or a little more weight.")
            FlowOutcome(tone: .stepUp, when: "Easier than the aim", title: "Bigger step", detail: "More reps or weight, to catch up with you.")
            FlowArrow()
            FlowStep(number: 4, title: "Next week's plan", detail: "Your new targets are filled in for your next workout. Then the loop starts again.")
        }
    }
}

/// A block from a 10-week program: each hard week leaves fewer reps in the tank, then the lighter week backs off.
private struct BlockChart: View {
    private struct Week {
        /// Reps to leave in the tank, or nil for the lighter week.
        let repsLeft: Int?
        /// How hard the week is, as a share of the hardest.
        let effort: CGFloat

        var label: String {
            repsLeft.map { "\($0) left" } ?? "Lighter"
        }

        var spokenLabel: String {
            repsLeft.map { "\($0) reps left" } ?? "lighter week"
        }
    }

    private let weeks = [
        Week(repsLeft: 3, effort: 0.45),
        Week(repsLeft: 2, effort: 0.7),
        Week(repsLeft: 2, effort: 0.7),
        Week(repsLeft: 1, effort: 1),
        Week(repsLeft: nil, effort: 0.25),
    ]

    @ScaledMetric private var barHeight: CGFloat = 96

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutMetrics.compactSpacing) {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(weeks.indices, id: \.self) { index in
                    let week = weeks[index]
                    VStack(spacing: 4) {
                        Text(week.label)
                            .font(.caption2.weight(.semibold))
                        UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6)
                            .fill(week.repsLeft == nil ? FlowTone.easeOff.color : .blue)
                            .frame(height: barHeight * week.effort)
                        Text("Week \(index + 1)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Week \(index + 1), \(week.spokenLabel)")
                }
            }

            Text("Reps left in the tank on your last set")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Every length New Program offers, with its weeks laid out the way programs plan them.
private struct ProgramLengthsChart: View {
    private let lengths = Array(stride(from: 2, through: 12, by: 2))

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutMetrics.compactSpacing) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                ForEach(lengths, id: \.self) { length in
                    let plan = ProgramBlocks.layout(weeks: length, carry: 0)
                    GridRow {
                        Text("\(length) weeks")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        // A square for every week of the longest program, so weeks line up across rows.
                        HStack(spacing: 3) {
                            ForEach(0..<(lengths.last ?? length), id: \.self) { index in
                                WeekSquare(kind: plan.indices.contains(index) ? plan[index] : nil)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(summary(of: plan))
                    }
                }
            }

            HStack(spacing: LayoutMetrics.sectionSpacing) {
                LegendItem(kind: .build, title: "Hard week")
                LegendItem(kind: .deload, title: "Lighter week")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func summary(of plan: [WeekKind]) -> String {
        let lighter = plan.count(where: { $0 == .deload })
        let hard = plan.count - lighter
        return lighter == 0
            ? "\(plan.count) weeks, all hard"
            : "\(plan.count) weeks: \(hard) hard, \(lighter) lighter"
    }
}

private struct WeekSquare: View {
    let kind: WeekKind?

    var body: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(kind.map(\.figureColor) ?? .clear)
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 22)
    }
}

private struct LegendItem: View {
    let kind: WeekKind
    let title: String

    var body: some View {
        Label {
            Text(title)
        } icon: {
            RoundedRectangle(cornerRadius: 3)
                .fill(kind.figureColor)
                .frame(width: 12, height: 12)
        }
    }
}

private extension WeekKind {
    var figureColor: Color {
        self == .build ? .blue : FlowTone.easeOff.color
    }
}

/// Each set holds, gains a set, gains weight or gains a rep, from what was logged on it.
private struct HypertrophyChart: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowQuestion(title: "How did it go?")
            FlowOutcome(tone: .hold, when: "Moderate pain or worse, 0 reps left, or under the range", title: "Same again", detail: "Each set repeats what you did. A set under the range comes back at the bottom of it.")
            FlowArrow(label: "Otherwise")
            FlowQuestion(title: "2 or more reps left two weeks running?", detail: "One week is enough for muscles you're focusing on.")
            FlowOutcome(tone: .stepUp, when: "Yes", title: "Add a set", detail: "At the same weight, 3 reps lower, on top of the step below. Up to 25 sets a week for each muscle.")
            FlowArrow(label: "Either way")
            FlowQuestion(title: "Ready for more weight?", detail: "Any set near the top of the range, or every set at or above its middle. From 200 lb, every set at or above its middle.")
            FlowOutcome(tone: .stepUp, when: "Yes", title: "Add weight", detail: "The next weight you can load, at least 5\u{00A0}lb more. Same reps, or fewer after a big jump.")
            FlowOutcome(tone: .stepUp, when: "Not yet", title: "Add a rep", detail: "One more on every set, never past the top of the range. From 200 lb, one more on the set with the fewest reps.")
            FlowOutcome(tone: .stepUp, when: "Bodyweight", title: "Add reps", detail: "Half the reps you had left, saved up until they make a whole rep.", isLast: true)
        }
    }
}

/// Main lifts: a top set that gets heavier through the block, then back-offs that follow how it went.
private struct StrengthChart: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowStep(title: "Heavy top set", detail: "Triples early in the block, then a double, then a heavy single. A lift you train twice a week also gets a volume day of 4 or 5 reps.")
            FlowArrow()
            FlowQuestion(title: "How did the top set feel?", detail: "Rate it right after, compared with its aim")
            FlowOutcome(tone: .easeOff, when: "Harder than the aim, or reps short", title: "Lighter back-offs", detail: "About 4% lighter for each rep, up to 12%.")
            FlowOutcome(tone: .hold, when: "Right on the aim", title: "Back-offs as planned", detail: "3 sets at about 90% of the top set.")
            FlowOutcome(tone: .stepUp, when: "Easier than the aim", title: "Heavier back-offs", detail: "About 2.5% heavier for each rep, up to 5%.")
            FlowArrow()
            FlowStep(title: "Next week", detail: "Your best top set of the week shows how strong you are now, and next week's weights are worked out from it.")
        }
    }
}

/// Main lifts: a heavy top set, then volume, with the weight moving week to week. Everything else: reps, then weight.
private struct PowerJackChart: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowQuestion(title: "Is it a main lift?", detail: "Up to four big lifts, like squats, deadlifts and presses")
            FlowOutcome(tone: .info, when: "No", title: "Reps first, then weight", detail: "Reps climb through the exercise's range, then the weight goes up, like in Hypertrophy programs.")
            FlowArrow(label: "Yes")
            FlowStep(title: "Heavy top set, then volume", detail: "One heavy set of around 5 reps, then lighter sets of around 8. A lift you train twice a week gets a heavy day and a volume day.")
            FlowArrow()
            FlowQuestion(title: "How did it feel?", detail: "Compared with its aim")
            FlowOutcome(tone: .easeOff, when: "2 or more reps short", title: "Less weight", detail: "About 2.5% lighter for each rep you missed, up to 10%. One rep short twice running counts too.")
            FlowOutcome(tone: .hold, when: "Harder, or a rep short", title: "Same weight")
            FlowOutcome(tone: .stepUp, when: "Right on the aim", title: "Up with the block", detail: "The weight rises as the aim moves closer to your limit.")
            FlowOutcome(tone: .stepUp, when: "Easier than the aim", title: "Extra weight", detail: "About 2.5% more on top.", isLast: true)
        }
    }
}

/// What each pain rating does to the exercise's next session.
private struct PainChart: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowStep(title: "Rate any pain", detail: "After each exercise, along with your reps left.")
            FlowArrow()
            FlowQuestion(title: "How much did it hurt?")
            FlowOutcome(tone: .stepUp, when: "None, mild or noticeable", title: "Carry on", detail: "Training progresses as usual. If noticeable pain keeps coming back or gets worse, increases pause.")
            FlowOutcome(tone: .hold, when: "Moderate", title: "Hold back", detail: "No increases while it lasts, and the weight may come down about 10%.")
            FlowOutcome(tone: .easeOff, when: "Severe or extreme", title: "Ease off", detail: "Lighter weight and fewer sets. Before you train it again, PowerJack checks in, so you can carry on lighter or skip it that day.", isLast: true)
        }
    }
}

/// How the next workout changes with the time since you last trained.
private struct BreaksChart: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowQuestion(title: "How long since you last trained?")
            FlowOutcome(tone: .stepUp, when: "Under 2 weeks", title: "Carry on", detail: "Your next workout picks up where you left off.")
            FlowOutcome(tone: .hold, when: "2 weeks or more", title: "Fresh block", detail: "The hard weeks build up again from the start.")
            FlowOutcome(tone: .easeOff, when: "About a month or more", title: "Ease back in", detail: "A fresh block with weights up to about 10% lighter, and an easier first week back.")
            FlowOutcome(tone: .easeOff, when: "About 3 months or more", title: "Rebuild", detail: "A fresh block with weights up to about 20% lighter, and easier weeks to get back up to speed.", isLast: true)
        }
    }
}

#Preview("FAQ Figures") {
    ScrollView {
        VStack(alignment: .leading, spacing: 40) {
            ForEach(FAQ.Figure.allCases, id: \.self) { figure in
                FAQFigure(figure: figure)
            }
        }
        .padding(32)
        .background(Color(.secondarySystemGroupedBackground))
    }
    .background(Color(.systemGroupedBackground))
}
