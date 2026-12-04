import SwiftUI

/// Explains the strength trend model at intro statistics level, and what it found for this exercise.
struct TrendInfo: View {
    let trend: StrengthTrend
    @Environment(\.dismiss) private var dismiss
    /// The model's workings, closed until asked for.
    @State private var showsMath = false

    /// Weeks a month, to show weekly rates a month at a time.
    static let weeksPerMonth = 52.0 / 12

    /// A weekly percent shown a month at a time: "+1.2%".
    static func monthly(_ weekly: Double) -> String {
        (weekly * weeksPerMonth).formatted(.number.precision(.fractionLength(1)).sign(strategy: .always())) + "%"
    }

    /// A weekly range shown a month at a time: "−0.4% to +2.1%".
    static func range(_ weekly: ClosedRange<Double>) -> String {
        "\(monthly(weekly.lowerBound)) to \(monthly(weekly.upperBound))"
    }

    private var found: String {
        let span = "From \(trend.workouts) workouts over \(Int(trend.weeks.rounded())) weeks."
        if trend.effectIsClear {
            let direction = trend.effect > 0 ? "faster" : "slower"
            return "\(span) Training it one more time a week goes with gains about \(Self.monthly(abs(trend.effect)).dropFirst()) "
                + "a month \(direction) (95% range \(Self.range(trend.effectRange)) a month). "
                + "This is a pattern in your own history, not proof: other things can change when you train more often."
        }
        return "\(span) The 95% range for the effect of training it one more time a week is \(Self.range(trend.effectRange)) a month. It includes 0, "
            + "so your history can't yet tell whether training it more often speeds your gains up, slows them down, "
            + "or does nothing. More weeks at different frequencies will narrow the range."
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    section("What it found") {
                        Text(found)
                    }
                    DisclosureGroup("Nerd Math", isExpanded: $showsMath) {
                        VStack(alignment: .leading, spacing: 16) {
                            section("The idea") {
                                Text("One workout's estimated max is noisy: a good or bad day moves it. So instead of reading each workout at face value, PowerJack fits a simple model to all your workouts of this exercise.")
                            }
                            section("The model") {
                                bullet("Your strength has a **level** and a **speed**: how many percent a week it's changing.")
                                bullet("Each workout's estimated max is the level plus day-to-day noise, about ±\(trend.noise.formatted(.number.precision(.fractionLength(0...1))))% for you.")
                                bullet("Between workouts, the level grows by the speed times the time between them, so workouts don't need to be evenly spaced.")
                                bullet("The speed drifts back toward a normal pace, halfway back in about \(Int(trend.halfLife)) weeks. A good stretch doesn't mean strength keeps speeding up forever.")
                                bullet("That normal pace depends on how many times you trained it in each of the 4 weeks before:")
                                Text("pace = a + b₁x₁ + b₂x₂ + b₃x₃ + b₄x₄")
                                    .font(.callout.italic())
                                    .padding(.leading, 16)
                                Text("xₖ is times trained k weeks ago. A Kalman filter updates every estimate after each workout, weighing it against what the model expected. The effect of one more workout a week is b₁ + b₂ + b₃ + b₄.")
                            }
                        }
                        .padding(.top, 8)
                    }
                    .font(.body)
                    .tint(.primary)
                    Text("A 95% range is the estimate ± about 2 standard errors: values outside it don't fit your data well.")
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("How this is worked out")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
    }

    private func bullet(_ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•")
            Text(text)
        }
    }
}
