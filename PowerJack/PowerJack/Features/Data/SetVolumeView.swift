import SwiftUI

/// One muscle on the Set Volume page.
struct SetVolumeRow: Equatable {
    let muscle: Muscle
    /// Working sets per week, averaged over the chosen dates.
    let perWeek: Double
    /// The pie slice the muscle belongs to: its own name, or Core for abs and obliques.
    let group: String
}

/// Set Volume: each muscle's sets per week as bars in its group's pie color, then the sets split by main muscle
/// in a pie and its table. Tapping a bar, slice or row focuses that slice in all three, and tapping it
/// again opens its own page of lifts. The gallery tile shows the pie alone.
struct SetVolumeView: View {
    let rows: [SetVolumeRow]
    let pie: StudyPie
    /// Each group's lifts, by group name.
    let lifts: [String: StudyPie]
    /// The weeks the averages cover.
    let weeks: Double
    let compact: Bool
    @State private var opened: StudyPie.Slice?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if compact {
            StudyPiesView(pies: [pie], note: nil, compact: true)
        } else {
            FocusedSetVolume(bars: rows.map(bar), pie: pie, slice: { id in rows.first { $0.muscle.rawValue == id }?.group },
                             namesAbove: false, open: { opened = $0 })
                .navigationDestination(item: $opened) { group in
                    ChartPage(range: nil) { SetVolumeLiftBreakdown(lifts: liftPie(for: group), weeks: weeks) }
                        .navigationTitle(group.name)
                }
        }
    }

    private func bar(_ row: SetVolumeRow) -> MuscleBar {
        MuscleBar(muscle: row.muscle, value: row.perWeek, color: pie.slice(named: row.group)?.ink(scheme))
    }

    /// A group's lifts. "Other" holds the lifts of every group folded into it.
    private func liftPie(for group: StudyPie.Slice) -> StudyPie {
        let names = group.name == StudyPie.other ? group.parts.map(\.name) : [group.name]
        let all = names.flatMap { lifts[$0]?.slices ?? [] }.sorted { ($0.value, $1.name) > ($1.value, $0.name) }
        return StudyPie(title: "Total sets", slices: all.enumerated().map { index, lift in
            var lift = lift
            lift.color = index
            return lift
        })
    }
}

/// One group's lifts: each lift's sets per week as a bar in its slice's color, then the pie of its lifts.
struct SetVolumeLiftBreakdown: View {
    let lifts: StudyPie
    let weeks: Double
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        FocusedSetVolume(bars: lifts.slices.map(bar), pie: lifts, slice: { $0 }, namesAbove: true, open: nil)
    }

    private func bar(_ lift: StudyPie.Slice) -> MuscleBar {
        MuscleBar(id: lift.name, name: lift.name, value: lift.value / weeks,
                  color: lift.ink(scheme))
    }
}

/// Bars over a pie and its table, sharing one focus. Tapping a bar picks its slice; tapping the picked one
/// again opens it when `open` is given, or else lets it go. Tapping off them shows everything again.
private struct FocusedSetVolume: View {
    let bars: [MuscleBar]
    let pie: StudyPie
    /// The pie slice a bar belongs to, by the bar's id.
    let slice: (String) -> String?
    /// Puts each name above its bar, for long names such as lifts.
    let namesAbove: Bool
    let open: ((StudyPie.Slice) -> Void)?
    @State private var focus: String?
    @State private var barPicks = 0
    @Environment(\.chartPageEmptyTaps) private var emptyTaps

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Average sets per week").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                MuscleBarChart(
                    bars: bars.map(faded),
                    fractionDigits: 1,
                    spokenUnit: { $0 == 1 ? "set a week" : "sets a week" },
                    tap: { id in
                        guard let name = slice(id) else { return }
                        if focus != name {
                            barPicks += 1
                            focus = name
                        } else if let open, let picked = pie.slice(named: name) {
                            open(picked)
                        } else {
                            focus = nil
                        }
                    },
                    stacksAtLargeText: true,
                    namesAbove: namesAbove
                )
                .sensoryFeedback(.selection, trigger: barPicks)
            }
            StudyPieSection(pie: pie, selected: $focus) { picked in
                if let open { open(picked) } else { focus = nil }
            }
        }
        // A tap off the bars, slices and rows goes back to everything.
        .contentShape(Rectangle())
        .onTapGesture { focus = nil }
        .onChange(of: emptyTaps) { focus = nil }
        .animation(.snappy(duration: 0.25), value: focus)
    }

    private func faded(_ bar: MuscleBar) -> MuscleBar {
        var bar = bar
        let picked = slice(bar.id).flatMap { name in pie.slices.first { $0.name == name } }
        bar.faded = focus != nil && !(picked.map { pie.isPicked($0, by: focus) } ?? false)
        return bar
    }
}
