import SwiftUI

/// Reps by Muscle: the All reps donut of where the reps went, then the Rep ranges rows, one per muscle
/// with its share, its change and its rep-range split. Picking a slice highlights its row.
struct RepsByMuscleView: View {
    let study: StudyResult
    let compact: Bool
    let fillsScreen: Bool
    @State private var picked: String?

    var body: some View {
        if compact {
            RepRangeBars(rows: study.repRangeRows, compact: true)
        } else {
            VStack(alignment: .leading, spacing: 28) {
                if let pie = study.repsPie {
                    // A second tap on the picked slice goes back to the whole.
                    StudyPieSection(pie: pie, selected: $picked, showsTable: false) { _ in picked = nil }
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Rep ranges").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    RepRangeBars(rows: study.repRangeRows, drawKey: fillsScreen ? nil : "repRanges",
                                 opensLinks: !fillsScreen, pickedRow: picked)
                }
            }
            // A tap off the slices and rows goes back to the whole.
            .contentShape(Rectangle())
            .onTapGesture { picked = nil }
        }
    }
}
