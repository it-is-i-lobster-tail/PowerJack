//
//  CardioTemplateLabel.swift
//  PowerJack
//

import SwiftUI

/// A cardio step in the builder: "Cardio" and the run it does in Wind Run.
struct CardioTemplateLabel: View {
    @AppStorage(AppSettings.Key.weightUnit) private var weightUnit = WeightUnit.deviceDefault
    let plan: CardioPlan?
    var isLogged = false

    var body: some View {
        HStack {
            Image(systemName: "figure.run")
                .foregroundStyle(.blue)
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text("Cardio")
                    .foregroundStyle(.blue)
                Text("\((plan ?? CardioPlan()).title(unit: weightUnit)) in Wind Run")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isLogged {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.blue)
                    .accessibilityLabel("Done")
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}
