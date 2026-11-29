import SwiftUI

/// Picks a chart's rep target on a wheel. Leaving the wheel alone keeps the chart default.
struct StudyRepsEditor: View {
    let title: String
    let defaultValue: Int?
    @Binding var value: Int?
    @State private var selection: Int
    @Environment(\.dismiss) private var dismiss

    init(title: String, defaultValue: Int?, value: Binding<Int?>) {
        self.title = title
        self.defaultValue = defaultValue
        _value = value
        _selection = State(initialValue: Self.wheelStart(value: value.wrappedValue, defaultValue: defaultValue))
    }

    /// The wheel opens on the chosen reps, else the chart default, kept inside the rep limit.
    static func wheelStart(value: Int?, defaultValue: Int?) -> Int {
        let range = StudyParameter.reps.range
        return min(range.upperBound, max(range.lowerBound, value ?? defaultValue ?? 5))
    }

    var body: some View {
        Form {
            Section {
                Picker(title, selection: $selection) {
                    ForEach(StudyParameter.reps.range, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.wheel)
                .labelsHidden()
            }
            Button("Use chart default") {
                value = nil
                dismiss()
            }
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    if value != nil || selection != Self.wheelStart(value: nil, defaultValue: defaultValue) {
                        value = selection
                    }
                    dismiss()
                }
            }
        }
    }
}
