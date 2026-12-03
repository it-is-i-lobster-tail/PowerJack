import Charts
import SwiftUI

/// Donut charts stacked down the page, each followed by its table. The gallery tile shows the first donut alone.
/// Every pie in the app draws through here, so they all pick, scrub and open the same way.
struct StudyPiesView: View {
    let pies: [StudyPie]
    let note: String?
    let compact: Bool
    @State private var opened: OpenedSlice?
    /// Each pie's picked slice, by pie title.
    @State private var picked: [String: String] = [:]

    var body: some View {
        if compact {
            if let pie = pies.first { StudyDonut(pie: pie, selected: .constant(nil)) }
        } else {
            VStack(alignment: .leading, spacing: 28) {
                ForEach(pies, id: \.title) { pie in
                    StudyPieSection(pie: pie, selected: $picked[pie.title]) {
                        opened = OpenedSlice(name: $0.name, pie: pie.drilled(into: $0))
                    }
                }
                if let note {
                    Text(note).font(.footnote).foregroundStyle(.secondary)
                }
            }
            // A tap off the slices and rows goes back to the whole.
            .contentShape(Rectangle())
            .onTapGesture { picked = [:] }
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

    /// A slice opened on its own page, split one level down.
    private struct OpenedSlice: Hashable {
        let name: String
        let pie: StudyPie
    }
}

/// A donut and its table, sharing one pick. Tapping a slice or its row picks it and shows its share in the middle.
/// Tapping the picked one again opens it split one level down, or goes back to the whole when it can't split.
struct StudyPieSection: View {
    let pie: StudyPie
    @Binding var selected: String?
    /// False draws the donut alone, for a page that names the slices some other way.
    var showsTable = true
    let open: (StudyPie.Slice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(pie.title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            StudyDonut(pie: pie, selected: $selected, tapPicked: tapPicked).frame(height: 220)
            if showsTable {
                StudyPieTable(pie: pie, selected: selected) { name in
                    if selected == name { tapPicked(name) } else { selected = name }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
        .animation(.snappy(duration: 0.25), value: selected)
        .onChange(of: pie) { selected = nil }
    }

    private func tapPicked(_ name: String) {
        if let slice = pie.slice(named: name), !slice.parts.isEmpty {
            open(slice)
        } else {
            selected = nil
        }
    }
}

extension StudyPie.Slice {
    /// Same muscle, same color, in every pie. "Other" is gray.
    func ink(_ scheme: ColorScheme) -> Color {
        color.map { ChartPalette.color(at: $0, scheme: scheme) } ?? Color(.systemGray3)
    }
}

private extension StudyPie {
    /// A slice's color in this pie. Rep ranges keep their own colors.
    func ink(_ slice: Slice, _ scheme: ColorScheme) -> Color {
        if palette == .repRanges, let index = slice.color { return RepRangePalette.color(index, scheme: scheme) }
        return slice.ink(scheme)
    }
}

private struct StudyDonut: View {
    let pie: StudyPie
    @Binding var selected: String?
    /// Nil on the gallery tile, which only draws the pie.
    var tapPicked: ((String) -> Void)?
    /// What was picked when the finger came down, to tell a tap on the picked slice from a first tap.
    @State private var pickedAtTouch: String??
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Chart(pie.drawn, id: \.name) { slice in
            let on = pie.isPicked(slice, by: selected)
            // The picked slice stands out past the rest.
            SectorMark(angle: .value(pie.title, slice.value), innerRadius: .ratio(0.6),
                       outerRadius: .ratio(on || tapPicked == nil ? 1 : 0.92), angularInset: tapPicked == nil ? 1 : 1.5)
                .cornerRadius(tapPicked == nil ? 2 : 3)
                .foregroundStyle(pie.ink(slice, scheme))
                .opacity(selected == nil || on ? 1 : 0.35)
                .accessibilityLabel(slice.name)
                .accessibilityValue(StudyPie.percent(pie.share(slice)))
        }
        .chartLegend(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if tapPicked != nil, let anchor = proxy.plotFrame {
                    let frame = geometry[anchor]
                    let radius = min(frame.width, frame.height) / 2
                    let center = CGPoint(x: frame.midX, y: frame.midY)
                    middle.frame(width: radius).position(center)
                    Color.clear
                        .contentShape(Ring(center: center, inner: radius * 0.5, outer: radius * 1.05), eoFill: true)
                        .gesture(scrub(center: center))
                }
            }
        }
    }

    /// The picked slice's amount, name and share, one per line, or the whole amount when nothing is picked.
    private var middle: some View {
        let slice = selected.flatMap(pie.slice(named:))
        return VStack(spacing: 0) {
            Text(slice?.text ?? pie.totalText).font(.title3.weight(.semibold)).monospacedDigit()
                .contentTransition(.numericText())
            if let slice {
                HStack(spacing: 3) {
                    Text(slice.name).lineLimit(2)
                    if !slice.parts.isEmpty { Image(systemName: "chevron.right").imageScale(.small) }
                }
                .font(.caption).foregroundStyle(.secondary)
                Text(StudyPie.percent(pie.share(slice))).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            } else {
                Text(pie.title.lowercased()).font(.caption).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .multilineTextAlignment(.center)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    /// A finger on the ring picks the slice under it, and sliding round the ring moves the pick.
    /// Lifting it from the slice that was already picked counts as tapping that slice again.
    private func scrub(center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                if pickedAtTouch == nil { pickedAtTouch = .some(selected) }
                if let name = pie.slice(atTurn: turn(of: drag.location, from: center))?.name, name != selected {
                    selected = name
                }
            }
            .onEnded { drag in
                let tappedPicked = pickedAtTouch == .some(selected) && hypot(drag.translation.width, drag.translation.height) < 10
                pickedAtTouch = nil
                if tappedPicked, let selected { tapPicked?(selected) }
            }
    }

    /// Clockwise from twelve o'clock, as the pie is drawn, from 0 to 1.
    private func turn(of point: CGPoint, from center: CGPoint) -> Double {
        let turn = atan2(point.x - center.x, center.y - point.y) / (2 * .pi)
        return turn < 0 ? turn + 1 : turn
    }
}

/// The donut's hole and outside left out, so only the ring takes a finger.
private struct Ring: Shape {
    let center: CGPoint
    let inner: CGFloat
    let outer: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addEllipse(in: CGRect(x: center.x - outer, y: center.y - outer, width: outer * 2, height: outer * 2))
        path.addEllipse(in: CGRect(x: center.x - inner, y: center.y - inner, width: inner * 2, height: inner * 2))
        return path
    }
}

/// Every slice in the pie, largest first: color, name, amount and share. Tapping a row is tapping its slice.
private struct StudyPieTable: View {
    let pie: StudyPie
    let selected: String?
    let tap: (String) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(pie.slices.enumerated()), id: \.offset) { index, slice in
                if index > 0 { Divider() }
                let on = pie.isPicked(slice, by: selected)
                Button { tap(slice.name) } label: {
                    HStack(spacing: 12) {
                        Circle().fill(pie.ink(slice, scheme)).frame(width: 10, height: 10)
                        Text(slice.name).frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                        Text(slice.text).monospacedDigit()
                        Text(StudyPie.percent(pie.share(slice))).monospacedDigit().foregroundStyle(.secondary)
                            .frame(minWidth: 40, alignment: .trailing)
                    }
                    .fontWeight(on ? .semibold : nil)
                    .opacity(selected == nil || on ? 1 : 0.45)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityHint(on && !slice.parts.isEmpty ? "Opens \(slice.name) split further" : "")
            }
        }
        .font(.subheadline)
    }
}
