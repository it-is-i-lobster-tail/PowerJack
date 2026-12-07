import SwiftUI

/// Both predicates apply to the same completed set. Loads use the log's canonical tenths of a pound.
struct ExactSetFilter: Codable, Hashable {
    var load: Int?
    var reps: Int?

    var isEmpty: Bool { load == nil && reps == nil }

    func matches(load recordedLoad: Int?, reps recordedReps: Int?) -> Bool {
        (load == nil || load == recordedLoad) && (reps == nil || reps == recordedReps)
    }

    func description(unit: WeightUnit) -> String {
        [load.map { Self.loadText($0, unit: unit) }, reps.map(Self.repText)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    static func loadText(_ raw: Int, unit: WeightUnit) -> String {
        let value = unit.value(fromTenthsPounds: raw)
        let tenth = (value * 10).rounded() / 10
        let digits = unit.tenthsPounds(from: tenth) == raw ? 1 : 2
        return "\(value.formatted(.number.precision(.fractionLength(0...digits)))) \(unit.symbol)"
    }

    static func repText(_ value: Int) -> String { "\(value) \(value == 1 ? "rep" : "reps")" }
}

/// Offers distinct logged values and preserves a search or saved value even when no set currently matches it.
struct ExactSetFilterControls: View {
    @Binding var filter: ExactSetFilter?
    let sets: [GraphSet]
    let unit: WeightUnit

    var body: some View {
        picker("Exact weight", path: \.load, values: sets.compactMap(\.load)) { ExactSetFilter.loadText($0, unit: unit) }
        picker("Exact reps", path: \.reps, values: sets.compactMap(\.reps), label: ExactSetFilter.repText)
    }

    private func picker(_ title: String, path: WritableKeyPath<ExactSetFilter, Int?>, values: [Int],
                        label: @escaping (Int) -> String) -> some View {
        let selection = Binding<Int?>(get: { filter?[keyPath: path] }, set: { value in
            var updated = filter ?? ExactSetFilter()
            updated[keyPath: path] = value
            filter = updated.isEmpty ? nil : updated
        })
        var choices = Set(values)
        if let current = selection.wrappedValue { choices.insert(current) }
        return Picker(title, selection: selection) {
            Text("Any").tag(nil as Int?)
            ForEach(choices.sorted(), id: \.self) { value in Text(label(value)).tag(Optional(value)) }
        }
        .pickerStyle(.menu)
    }
}
