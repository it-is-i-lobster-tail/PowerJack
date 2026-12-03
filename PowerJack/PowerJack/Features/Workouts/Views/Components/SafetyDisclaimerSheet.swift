//
//  SafetyDisclaimerSheet.swift
//  PowerJack
//
//  "Before You Lift": shown once over the first workout started on this iPhone (see `SafetyDisclaimer`).
//

import SwiftUI

struct SafetyDisclaimerSheet: View {
    let onAcknowledge: () -> Void

    /// One width for every row's symbol, so the text lines up.
    @ScaledMetric(relativeTo: .body) private var symbolWidth: CGFloat = 28

    private static let points: [(symbol: String, text: LocalizedStringKey)] = [
        ("stethoscope", "PowerJack isn't medical advice and doesn't replace a doctor or coach."),
        ("cross.case", "Check with a doctor before starting, especially if you have an injury or health condition."),
        ("hand.raised", "Stop right away if you feel pain, dizziness, or shortness of breath."),
        ("figure.strengthtraining.traditional", "You train at your own risk and are responsible for safe form and weights."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LayoutMetrics.sectionSpacing) {
                VStack(alignment: .leading, spacing: LayoutMetrics.compactSpacing) {
                    Image(systemName: "heart.text.square")
                        .font(.largeTitle)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text("Before You Lift")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                }

                ForEach(Self.points, id: \.symbol) { point in
                    Label {
                        Text(point.text)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: point.symbol)
                            .foregroundStyle(.secondary)
                            .frame(width: symbolWidth)
                    }
                    .font(.body)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(LayoutMetrics.sectionSpacing)
            .padding(.top, LayoutMetrics.sectionSpacing)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            Button(action: onAcknowledge) {
                Text("I Understand")
                    .font(.title3)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.glassProminent)
            .padding(LayoutMetrics.sectionSpacing)
        }
        .interactiveDismissDisabled()
        .traceScreen("Safety disclaimer")
    }
}

#Preview("Before You Lift") {
    Color.clear.sheet(isPresented: .constant(true)) {
        SafetyDisclaimerSheet {}
    }
}
