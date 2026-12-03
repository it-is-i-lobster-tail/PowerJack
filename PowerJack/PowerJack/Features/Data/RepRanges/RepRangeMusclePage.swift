import SwiftUI

/// One muscle's reps: its share and change, its rep ranges as a pie, then each exercise that trains it most,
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
                if let overall = split.overall {
                    summary(overall, span: span)
                } else {
                    Text(span).font(.subheadline).foregroundStyle(.secondary)
                }
                if let overall = split.overall {
                    VStack(alignment: .leading, spacing: 16) {
                        StudyPieSection(pie: StudyPie(title: "Working sets", repRanges: overall.split),
                                        selected: pickedSlice, showsTable: false) { _ in }
                        RepRangeLegend(focus: $focus)
                    }
                }
                if !split.lifts.isEmpty {
                    section("By exercise") {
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

    /// "Last 3 months · 1,240 reps · 18% of all reps", with the change from the span before.
    private func summary(_ overall: RepRangeRow, span: String) -> some View {
        let share = overall.share.map { " · \(StudyPie.percent($0)) of all reps" } ?? ""
        return HStack(alignment: .firstTextBaseline) {
            Text("\(span) · \(overall.reps.formatted()) reps\(share)")
                .font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if let change = overall.change { RepChangeText(change: change) }
        }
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
