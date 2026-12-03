//
//  MaxWheel.swift
//  PowerJack
//
//  The wheel a lifter picks a one-rep max on, in the exercise's load step from My Gym, such as 10 lb for a
//  barbell, so every choice is one it can plan with. Shared by the confirm sheet and the lift history sheet.
//

import SwiftUI

struct MaxWheel: View {
    /// The max on screen, counted in load steps.
    @Binding var steps: Int
    let scale: Scale

    /// A load step in the lifter's unit, and the conversions to and from it.
    struct Scale {
        let unit: WeightUnit
        let step: Double

        init(for exercise: Exercise?, unit: WeightUnit = .current) {
            self.unit = unit
            step = exercise.flatMap { StrengthLoadSteps.step(for: $0.equipment, in: unit) } ?? (unit == .pounds ? 5 : 2.5)
        }

        /// How many steps fit under the heaviest weight a set can log.
        var count: Int { Int((unit.maxEntry / step).rounded(.down)) }

        /// The step nearest `pounds`, or 135 lb / 60 kg with nothing to start from.
        func steps(nearest pounds: Double?) -> Int {
            let start = pounds.map { unit.value(fromTenthsPounds: WeightUnit.tenthsPounds(fromPounds: $0)) } ?? (unit == .pounds ? 135 : 60)
            return min(max(Int((start / step).rounded()), 1), count)
        }

        func pounds(_ steps: Int) -> Double {
            Double(unit.tenthsPounds(from: Double(steps) * step)) / 10
        }

        func text(_ steps: Int) -> String {
            "\((Double(steps) * step).formatted(.number.precision(.fractionLength(0...2)))) \(unit.symbol)"
        }
    }

    var body: some View {
        Picker("Max", selection: $steps) {
            ForEach(1...scale.count, id: \.self) { count in
                Text(scale.text(count))
                    .font(.title2.bold())
                    .monospacedDigit()
                    .tag(count)
            }
        }
        .pickerStyle(.wheel)
        .frame(height: 150)
    }
}
