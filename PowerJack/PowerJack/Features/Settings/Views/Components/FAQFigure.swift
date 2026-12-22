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
            ExampleBars(title: "Two sets at 100 lb • Range of 8–12 reps", unit: "reps", rows: [
                ("Week 1 · set 1", 8), ("Week 1 · set 2", 9),
                ("Week 2 · set 1", 9), ("Week 2 · set 2", 10),
                ("Week 3 · set 1", 10), ("Week 3 · set 2", 11),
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
            FlowStep(number: 1, title: "Log each set", detail: "Enter the reps and weight you actually lifted, then tap the circle.")
            FlowArrow()
            FlowStep(number: 2, title: "Rate each lift", detail: "How many good reps were left on your last set? Did anything hurt?")
            FlowArrow()
            FlowStep(number: 3, title: "After the last workout", detail: "When you finish or skip it, PowerJack plans the next week automatically.")
            FlowArrow()
            FlowQuestion(title: "Did it hurt?")
            FlowOutcome(tone: .easeOff, when: "Moderate or worse", title: "Progress slows", detail: "Your strength max can’t rise. Hypertrophy lifts gain no weight or sets. A scheduled lighter week still applies.")
            FlowArrow(label: "None, mild or noticeable")
            FlowQuestion(title: "Is a lighter week due?", detail: "Only Strength and PowerJack programs schedule them.")
            FlowOutcome(tone: .easeOff, when: "Yes", title: "Lighter week", detail: "Strength lifts get 3 sets of 5 at about 70% of your max. Hypertrophy lifts drop up to 2 sets.")
            FlowArrow(label: "No")
            FlowQuestion(title: "Which rule fits this lift?", detail: "A single workout can include both kinds of lifts.")
            FlowOutcome(tone: .hold, when: "Strength", title: "Follow the planned reps", detail: "Your weights come from your estimated max. Rate reps left afterward.")
            FlowOutcome(tone: .stepUp, when: "Hypertrophy with weights", title: "Stop with about 2 good reps left", detail: "PowerJack uses each set you logged to adjust the rep estimate or weight.")
            FlowOutcome(tone: .stepUp, when: "Reps only", title: "Stop with about 2 good reps left", detail: "For push-ups, finishing with 2 reps left on the last set adds 1 rep to each estimate, up to the top of your range.")
            FlowArrow()
            FlowStep(number: 4, title: "Next workout", detail: "Check the new plan before you start. Strength weights use your latest max.")
        }
    }
}

/// Working sets for one strength lift in the first block of a 10-week program.
private struct BlockChart: View {
    private struct Week {
        let sets: Int
        let deload: Bool

        var label: String { "\(sets) sets" }
        var spokenLabel: String { deload ? "\(label), lighter week" : label }
    }

    private let weeks = ProgramBlocks.layout(weeks: 10, carry: 0).prefix(5).enumerated().map { index, kind in
        let day = LiftDay(block: 1, week: index + 1, deload: kind == .deload)
        let scheme = LiftRules.scheme(at: day)
        return Week(sets: scheme.fives + scheme.threes, deload: day.deload)
    }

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
                            .fill(week.deload ? FlowTone.easeOff.color : .blue)
                            .frame(height: barHeight * CGFloat(week.sets) / 5)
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

            Text("Each bar shows working sets of 5 reps. Week 5 uses lighter weights.")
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
            FlowQuestion(title: "What did you log on your working sets?")
            FlowOutcome(tone: .hold, when: "Moderate pain or worse, 0 reps left or below the range", title: "No weight increase", detail: "For a set below the range, the next estimate usually starts at the bottom of the range.")
            FlowArrow(label: "Otherwise")
            FlowQuestion(title: "At least 2 reps left for two weeks in a row?", detail: "One week is enough for a focus muscle.")
            FlowOutcome(tone: .stepUp, when: "Yes", title: "Extra set within the limits", detail: "The new set uses your last weight and up to 3 fewer reps. The app checks the 5-set exercise limit and the weekly limit per muscle.")
            FlowArrow(label: "Either way")
            FlowQuestion(title: "Ready for more weight?", detail: "For 8–12 reps, every set needs at least 10. Below 200 lb (about 91 kg), one set of 11 or more also counts.")
            FlowOutcome(tone: .stepUp, when: "Yes", title: "Add weight", detail: "PowerJack looks for the next weight at least 5 lb heavier. A big jump can lower the rep estimate or delay the increase.")
            FlowOutcome(tone: .stepUp, when: "Not yet", title: "Raise the estimate", detail: "Each set gets 1 more rep, up to the top of the range. At 200 lb or more, only the set with the fewest reps gains 1.")
            FlowOutcome(tone: .stepUp, when: "Reps only", title: "Half a rep per rep left", detail: "Say your range is 8–12 push-ups. Log 8 with 1 left two weeks in a row. The two halves add up to 1 extra rep, so your next estimate is 9.", isLast: true)
        }
    }
}

/// Strength lifts: 3 × 5 at 85% of the max, and the max moves with what was logged.
private struct StrengthChart: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowStep(title: "Do the planned reps", detail: "Start with sets of 5 at about 85% of your max after warmups. Stop at 5 even if you have extra reps left.")
            FlowArrow()
            FlowQuestion(title: "How did the working sets go?", detail: "Report reps left on your last set. The app counts up to 3 extra reps on each set when it estimates your max.")
            FlowOutcome(tone: .hold, when: "Met every weight and rep target", title: "Your max won’t drop", detail: "PowerJack keeps at least your previous max.")
            FlowOutcome(tone: .stepUp, when: "Estimate above your max", title: "Limited increase", detail: "Your level caps the increase at 1%, 2% or 3% per strength session.")
            FlowOutcome(tone: .easeOff, when: "Missed a target", title: "Your max can drop", detail: "It drops when the average estimate from your sets is below your previous max.")
            FlowArrow()
            FlowStep(title: "Next strength workout", detail: "PowerJack uses the latest max and rounds weights to fit your equipment. A lighter week leaves the max unchanged.")
        }
    }
}

/// Strength lifts run 3 × 5 from their max. Everything else: reps, then weight.
private struct PowerJackChart: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowQuestion(title: "Is this a main lift?", detail: "PowerJack picks up to 4 from your plan, one per movement. Examples include squats, deadlifts, chest presses and overhead presses.")
            FlowOutcome(tone: .info, when: "No", title: "Hypertrophy", detail: "The rep count is a guide. Stop when you reach the goal for reps left.")
            FlowArrow(label: "Yes")
            FlowStep(title: "Check the weekly schedule", detail: "The first workout for that lift trains strength, the second trains muscle, then they alternate. When the lift appears twice in one workout, strength comes first.")
            FlowArrow()
            FlowStep(title: "Follow the rule for this lift", detail: "“Next” under Working Sets marks a strength lift. Follow the planned reps. For hypertrophy, stop with about 2 good reps left in a regular week.")
        }
    }
}

/// What each pain rating does to the exercise's next session.
private struct PainChart: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowStep(title: "Stop if you feel pain", detail: "Log the pain rating for that exercise.")
            FlowArrow()
            FlowQuestion(title: "What does the app change?")
            FlowOutcome(tone: .stepUp, when: "None, mild or noticeable", title: "Usual planning rules", detail: "The rating alone doesn’t block increases.")
            FlowOutcome(tone: .hold, when: "Moderate", title: "Increases pause", detail: "Strength max increases stop. Hypertrophy lifts get no extra weight or sets.")
            FlowOutcome(tone: .easeOff, when: "Severe or extreme", title: "Increases pause too", detail: "For hypertrophy, the app also asks you to check in before repeating the exercise in a regular training week.", isLast: true)
        }
    }
}

/// How the next workout changes with the time since you last trained.
private struct BreaksChart: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlowQuestion(title: "What happens to the next workout?")
            FlowOutcome(tone: .stepUp, when: "Time off between workouts", title: "Same place in the program", detail: "PowerJack keeps your next workout on the schedule.")
            FlowOutcome(tone: .hold, when: "Skipped workout", title: "Next workout in order", detail: "Skipping the last workout of a week ends that week.")
            FlowOutcome(tone: .easeOff, when: "No working sets logged", title: "Hypertrophy", detail: "The plan carries the previous sets forward.")
            FlowOutcome(tone: .easeOff, when: "14 days away from a lift", title: "Weight check", detail: "PowerJack checks your recent lifts when you start. After a full break, you choose whether to adjust your weights.", isLast: true)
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
