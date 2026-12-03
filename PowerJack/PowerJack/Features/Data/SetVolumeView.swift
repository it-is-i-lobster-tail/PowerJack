import SwiftUI

/// One muscle on the Set Volume page.
struct SetVolumeRow: Equatable {
    let muscle: Muscle
    /// Working sets per week, averaged over the chosen dates.
    let perWeek: Double
    /// The muscle's usual week, as on the Data home. Zero hides it.
    let usual: Double
    /// The pie slice the muscle belongs to, such as Arms.
    let group: String
}

/// Set Volume: each muscle's sets per week as bars colored by volume tier, then the sets split by muscle
/// group in a pie and its table. Tapping a bar, slice or row focuses that group in all three and fades the
/// rest. Tapping off them shows everything again. The gallery tile shows the pie alone.
struct SetVolumeView: View {
    let rows: [SetVolumeRow]
    let pie: StudyPie
    let compact: Bool
    /// The focused group, by its slice name.
    @State private var focus: String?
    @State private var opened: OpenedSlice?

    var body: some View {
        if compact {
            StudyPiesView(pies: [pie], note: nil, compact: true)
        } else {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Sets per week").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    MuscleBarChart(
                        bars: rows.map(bar),
                        fractionDigits: 1,
                        spokenUnit: { $0 == 1 ? "set a week" : "sets a week" },
                        tap: { muscle in
                            guard let group = rows.first(where: { $0.muscle == muscle })?.group else { return }
                            focus = focus == group ? nil : group
                        },
                        stacksAtLargeText: true
                    )
                    TierLegend().font(.caption).foregroundStyle(.secondary)
                }
                StudyPieSection(pie: pie, selected: $focus) {
                    opened = OpenedSlice(name: $0.name, pie: pie.drilled(into: $0))
                }
            }
            // A tap off the bars, slices and rows goes back to everything.
            .contentShape(Rectangle())
            .onTapGesture { focus = nil }
            .animation(.snappy(duration: 0.25), value: focus)
            .navigationDestination(item: $opened) { opened in
                ScrollView {
                    StudyPiesView(pies: [opened.pie], note: nil, compact: false)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
                .navigationTitle(opened.name)
            }
        }
    }

    private func bar(_ row: SetVolumeRow) -> MuscleBar {
        let usual = row.usual > 0 ? row.usual.studyNumber : nil
        let tier = VolumeTier(weeklySets: row.perWeek)
        return MuscleBar(
            muscle: row.muscle,
            value: row.perWeek,
            color: tier.color,
            note: usual.map { "usual \($0)" },
            accessibilityNote: ([tier.name] + [usual.map { "usual week \($0)" }].compactMap { $0 }).joined(separator: ", "),
            faded: focus != nil && !isFocused(row)
        )
    }

    /// Whether the row's group is focused, including a group folded into the pie's "Other".
    private func isFocused(_ row: SetVolumeRow) -> Bool {
        guard let slice = pie.slices.first(where: { $0.name == row.group }) else { return false }
        return pie.isPicked(slice, by: focus)
    }

    /// A slice opened on its own page, split one level down.
    private struct OpenedSlice: Hashable {
        let name: String
        let pie: StudyPie
    }
}
