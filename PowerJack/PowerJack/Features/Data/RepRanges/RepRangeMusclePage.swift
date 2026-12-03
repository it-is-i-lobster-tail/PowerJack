import SwiftUI

/// One muscle's rep ranges: the muscle as a whole, then each lift that trains it most,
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
                    RepRangeBars(rows: [overall], drawKey: "repRanges.\(muscle.rawValue).overall", opensLinks: false, focus: $focus)
                }
                if !split.lifts.isEmpty {
                    section("By lift") {
                        RepRangeBars(rows: split.lifts, drawKey: "repRanges.\(muscle.rawValue).lifts", showsLegend: false,
                                     focus: $focus)
                    }
                }
                if !split.few.isEmpty {
                    section("A few sets") {
                        RepRangeBars(rows: split.few, drawKey: "repRanges.\(muscle.rawValue).few", showsLegend: false,
                                     focus: $focus)
                    }
                    .opacity(0.85)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .overlay {
            if split.overall == nil {
                ContentUnavailableView("No Sets", systemImage: "chart.bar",
                                       description: Text("No working sets for \(muscle.rawValue) in these dates."))
            }
        }
        .navigationTitle(muscle.rawValue.capitalized)
        .accessibilityIdentifier("data.repRanges.muscle")
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}
