import Charts
import SwiftUI

/// Donut charts stacked down the page, each followed by its table. The gallery tile shows the first donut alone.
struct StudyPiesView: View {
    let pies: [StudyPie]
    let note: String?
    let compact: Bool

    var body: some View {
        if compact {
            if let pie = pies.first { StudyDonut(pie: pie, compact: true) }
        } else {
            VStack(alignment: .leading, spacing: 28) {
                ForEach(pies, id: \.title) { pie in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(pie.title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                        StudyDonut(pie: pie, compact: false).frame(height: 220)
                        StudyPieTable(pie: pie)
                    }
                }
                if let note {
                    Text(note).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Same muscle, same color, in every pie. "Other" is gray.
private func sliceColor(_ slice: StudyPie.Slice, _ scheme: ColorScheme) -> Color {
    slice.color.map { WorkoutChartPalette.color(at: $0, scheme: scheme) } ?? Color(.systemGray3)
}

private struct StudyDonut: View {
    let pie: StudyPie
    let compact: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Chart(pie.drawn, id: \.name) { slice in
            SectorMark(angle: .value(pie.title, slice.value), innerRadius: .ratio(0.6),
                       angularInset: compact ? 1 : 1.5)
                .cornerRadius(compact ? 2 : 3)
                .foregroundStyle(sliceColor(slice, scheme))
                .accessibilityLabel(slice.name)
                .accessibilityValue(StudyPie.percent(pie.share(slice)))
        }
        .chartLegend(.hidden)
        .chartBackground { proxy in
            GeometryReader { geometry in
                if !compact, let anchor = proxy.plotFrame {
                    let frame = geometry[anchor]
                    VStack(spacing: 0) {
                        Text(pie.totalText).font(.title3.weight(.semibold)).monospacedDigit()
                        Text(pie.title.lowercased()).font(.caption).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: frame.width * 0.5)
                    .position(x: frame.midX, y: frame.midY)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Every muscle in the pie, largest first: color, name, amount and share.
private struct StudyPieTable: View {
    let pie: StudyPie
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 0) {
            ForEach(Array(pie.slices.enumerated()), id: \.offset) { index, slice in
                if index > 0 { Divider().gridCellUnsizedAxes(.horizontal) }
                GridRow {
                    Circle().fill(sliceColor(slice, scheme)).frame(width: 10, height: 10)
                        .accessibilityHidden(true)
                    Text(slice.name).frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                    Text(slice.text).monospacedDigit().gridColumnAlignment(.trailing)
                    Text(StudyPie.percent(pie.share(slice))).monospacedDigit().foregroundStyle(.secondary)
                        .gridColumnAlignment(.trailing)
                }
            }
        }
        .font(.subheadline)
    }
}
