import SwiftUI

/// One muscle's rep ranges: the muscle as a whole as a pie, then each lift that trains it most,
/// for the same dates as the chart it was opened from.
struct RepRangeMusclePage: View {
    let muscle: Muscle
    /// The chart's history, already set to its dates and lifts.
    let history: StudyHistory
    /// The range picked in the legend, highlighted in every bar on the page.
    @State private var focus: Int?

    var body: some View {
        let split = history.repRangeLifts(for: muscle)
        let span = history.rangeLabel
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(span).font(.subheadline).foregroundStyle(.secondary)
                if let overall = split.overall {
                    VStack(alignment: .leading, spacing: 16) {
                        StudyPieSection(pie: StudyPie(title: "Working sets", repRanges: overall.split),
                                        selected: pickedSlice, showsTable: false) { _ in }
                        RepRangeLegend(focus: $focus)
                    }
                }
                if !split.lifts.isEmpty {
                    section("By lift") {
                        RepRangeBars(rows: split.lifts, drawKey: "repRanges.\(muscle.rawValue).lifts", showsLegend: false,
                                     focus: $focus)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        // A tap anywhere off the slices, chips and bars goes back to every range.
        .contentShape(Rectangle())
        .onTapGesture { focus = nil }
        .overlay {
            if split.overall == nil {
                ContentUnavailableView("No Sets", systemImage: "chart.bar",
                                       description: Text("No working sets for \(muscle.rawValue) in these dates."))
            }
        }
        .navigationTitle(muscle.rawValue.capitalized)
        .accessibilityIdentifier("data.repRanges.muscle")
    }

    /// The pie's pick, as the slice name for the picked range.
    private var pickedSlice: Binding<String?> {
        Binding(get: { focus.map(StudyPie.repRangeName) },
                set: { focus = $0.flatMap(StudyPie.repRange(named:)) })
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}
