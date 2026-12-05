import Charts
import SwiftUI

/// Donut charts stacked down the page, each followed by its table. The gallery tile shows the first donut alone.
/// Every pie in the app draws through here, so they all pick, spin, open and expand the same way.
struct StudyPiesView: View {
    let pies: [StudyPie]
    let note: String?
    let compact: Bool
    /// A short explanation behind an info button beside the title. Opened pages leave it out.
    var info: String?
    @State private var opened: OpenedSlice?
    /// Each pie's picked slice, by pie title.
    @State private var picked: [String: String] = [:]

    var body: some View {
        if compact {
            if let pie = pies.first { StudyDonut(pie: pie, selected: .constant(nil)) }
        } else {
            VStack(alignment: .leading, spacing: 28) {
                ForEach(pies, id: \.title) { pie in
                    StudyPieSection(pie: pie, selected: $picked[pie.title], info: info) {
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
                opened.page
            }
        }
    }
}

/// A slice opened on its own page, split one level down.
struct OpenedSlice: Hashable {
    let name: String
    let pie: StudyPie
    var weightTrend: WeightMovedTrend?

    @ViewBuilder var page: some View {
        if let weightTrend {
            WeightMovedBreakdown(name: name, pie: pie, trend: weightTrend)
        } else {
            ScrollView {
                StudyPiesView(pies: [pie], note: nil, compact: false)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct WeightMovedTrend: Hashable {
    struct Series: Hashable {
        let slice: StudyPie.Slice
        let values: [Double]
    }

    let dates: [Date]
    let range: DateInterval
    let unit: WeightUnit
    let series: [Series]
}

private struct WeightMovedBreakdown: View {
    let name: String
    let pie: StudyPie
    let trend: WeightMovedTrend
    @State private var selected: String?
    @State private var opened: OpenedSlice?
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .caption) private var chartHeight = 155.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Weight over time").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Text(pie.measure.exact(pie.total)).font(.title2.bold())
                    weightChart
                }
                Divider()
                StudyPieSection(pie: pie, selected: $selected) { slice in
                    opened = OpenedSlice(name: slice.name, pie: pie.drilled(into: slice))
                }
            }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $opened) { opened in
            ScrollView {
                StudyPiesView(pies: [opened.pie], note: nil, compact: false).padding(16)
            }
            .navigationTitle(opened.name)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var weightChart: some View {
        Chart {
            ForEach(trend.series.indices, id: \.self) { index in
                let series = trend.series[index]
                let ink = pie.ink(series.slice, scheme)
                let opacity = selected == nil || pie.isPicked(series.slice, by: selected) ? 1.0 : 0.22
                ForEach(trend.dates.indices, id: \.self) { point in
                    if trend.dates.count == 1 {
                        BarMark(x: .value("Date", trend.dates[point]),
                                y: .value("Weight", series.values[point]), width: .ratio(0.55))
                            .foregroundStyle(ink).opacity(opacity)
                    } else {
                        AreaMark(x: .value("Date", trend.dates[point]),
                                 y: .value("Weight", series.values[point]),
                                 series: .value("Exercise", index), stacking: .standard)
                            .interpolationMethod(.monotone)
                            .foregroundStyle(ink).opacity(opacity)
                            .accessibilityLabel(series.slice.name)
                    }
                }
            }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: trend.range.start...trend.range.end)
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { tick in
                AxisGridLine()
                AxisValueLabel {
                    if let weight = tick.as(Double.self) {
                        Text(weight.formatted(.number.notation(.compactName)) + " " + trend.unit.symbol)
                    }
                }
            }
        }
        .frame(height: chartHeight)
        .animation(.snappy(duration: 0.25), value: selected)
    }
}

/// A donut and its table, sharing one pick. Tapping a slice or its row picks it and shows its share in the middle.
/// Tapping the picked one again opens it split one level down, or goes back to the whole when it can't split.
/// A drag spins the donut, and the expand button opens it alone in full screen with the same pick and spin.
struct StudyPieSection: View {
    let pie: StudyPie
    @Binding var selected: String?
    /// False draws the donut alone, for a page that names the slices some other way.
    var showsTable = true
    /// A short explanation behind an info button beside the title.
    var info: String?
    let open: (StudyPie.Slice) -> Void
    @State private var rotation = Angle.zero
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(pie.title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if let info { InfoButton(title: pie.title, text: info) }
                Spacer()
                ExpandChartButton(title: pie.title) { expanded = true }
            }
            StudyDonut(pie: pie, selected: $selected, rotation: $rotation, tapPicked: tapPicked).frame(height: 220)
            if showsTable {
                StudyPieTable(pie: pie, selected: selected) { name in
                    if selected == name { tapPicked(name) } else { selected = name }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
        .animation(.snappy(duration: 0.25), value: selected)
        .onChange(of: pie) { selected = nil }
        .fullScreenCover(isPresented: $expanded) {
            ExpandedChartPresentation(title: pie.title, close: { expanded = false }, accessory: { EmptyView() }) {
                // No pages open from full screen, so tapping the picked slice again only goes back to the whole.
                StudyDonut(pie: pie, selected: $selected, rotation: $rotation, opens: false) { _ in selected = nil }
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .modifier(ExportableChart())
                    .animation(.snappy(duration: 0.25), value: selected)
            }
        }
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
    /// How far the donut is turned clockwise. The gallery tile never turns.
    var rotation: Binding<Angle> = .constant(.zero)
    /// False where tapping the picked slice can't open it, so the middle shows no chevron.
    var opens = true
    /// Nil on the gallery tile, which only draws the pie.
    var tapPicked: ((String) -> Void)?
    /// Where the finger is round the ring, while it's down.
    @State private var fingerTurn: Double?
    /// True once the finger has moved far enough to spin rather than tap.
    @State private var spinning = false
    @State private var bumperTicks = 0
    @State private var coast: Task<Void, Never>?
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
        // Only the ring turns. The middle stays upright.
        .rotationEffect(rotation.wrappedValue)
        .overlay {
            GeometryReader { geometry in
                if tapPicked != nil {
                    let radius = min(geometry.size.width, geometry.size.height) / 2
                    let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
                    let seams = pie.seamTurns
                    if !seams.isEmpty {
                        Capsule()
                            .fill(.primary)
                            .frame(width: 3, height: 8)
                            .background(Capsule().stroke(.background, lineWidth: 2))
                            .position(x: center.x, y: center.y - radius * 0.92)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    middle.frame(width: radius).position(center)
                    Color.clear
                        .contentShape(Ring(center: center, inner: radius * 0.5, outer: radius * 1.05), eoFill: true)
                        .gesture(spinOrTap(center: center, seams: seams))
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.45), trigger: bumperTicks)
        .onDisappear { coast?.cancel() }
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
                    if opens && !slice.parts.isEmpty { Image(systemName: "chevron.right").imageScale(.small) }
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

    /// Dragging round the ring turns the donut with the finger, and a flick lets it coast to a stop.
    /// A touch that barely moves is a tap: it picks the slice under it, or taps the picked one again.
    private func spinOrTap(center: CGPoint, seams: [Double]) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                if fingerTurn == nil {
                    coast?.cancel()
                    fingerTurn = PieTurn.turn(of: drag.startLocation, from: center)
                }
                if hypot(drag.translation.width, drag.translation.height) >= 10 { spinning = true }
                guard spinning, let last = fingerTurn else { return }
                let now = PieTurn.turn(of: drag.location, from: center)
                _ = advance(by: PieTurn.step(from: last, to: now) * 360, seams: seams)
                fingerTurn = now
            }
            .onEnded { drag in
                defer { fingerTurn = nil; spinning = false }
                if spinning {
                    coast(from: PieTurn.spinSpeed(of: drag.velocity, at: drag.location, from: center), seams: seams)
                } else if let name = pie.slice(atTurn: PieTurn.turn(of: drag.location, from: center),
                                               rotatedBy: rotation.wrappedValue)?.name {
                    if name == selected { tapPicked?(name) } else { selected = name }
                }
            }
    }

    private func advance(by degrees: Double, seams: [Double]) -> Int {
        let start = rotation.wrappedValue.degrees
        let end = start + degrees
        let hits = PieTurn.crossings(from: start / 360, to: end / 360, seams: seams)
        rotation.wrappedValue = .degrees(end)
        bumperTicks += hits
        return hits
    }

    /// Lets the donut keep turning after a flick, slowing to a stop within about one more turn.
    private func coast(from speed: Double, seams: [Double]) {
        let settle = 0.35
        coast = Task {
            var speed = min(max(speed, -360 / settle), 360 / settle)
            let clock = ContinuousClock()
            var last = clock.now
            while abs(speed) > 4, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(8))
                guard !Task.isCancelled else { return }
                let now = clock.now
                let seconds = (now - last) / .seconds(1)
                last = now
                let hits = advance(by: speed * seconds, seams: seams)
                speed *= pow(0.96, Double(hits))
                speed *= exp(-seconds / settle)
            }
        }
    }
}

/// The angle math behind spinning a donut. Turns go clockwise from twelve o'clock, 0 to 1 for a full circle.
enum PieTurn {
    /// Where a point sits round the center, as the pie is drawn, from 0 to just under 1.
    static func turn(of point: CGPoint, from center: CGPoint) -> Double {
        wrapped(atan2(point.x - center.x, center.y - point.y) / (2 * .pi))
    }

    /// The shortest way from one turn to the next, so passing twelve o'clock doesn't jump a whole circle.
    static func step(from start: Double, to end: Double) -> Double {
        wrapped(end - start + 0.5) - 0.5
    }

    /// How fast a finger moving at this velocity is going round the center, in degrees a second, clockwise.
    static func spinSpeed(of velocity: CGSize, at point: CGPoint, from center: CGPoint) -> Double {
        let x = point.x - center.x, y = point.y - center.y
        let distance = max(hypot(x, y), 1)
        // Only the part of the motion going round the ring turns it.
        let around = (velocity.width * -y + velocity.height * x) / distance
        return around / distance * 180 / .pi
    }

    /// Count arrivals at twelve, excluding a seam already there when this step began.
    static func crossings(from start: Double, to end: Double, seams: [Double]) -> Int {
        seams.reduce(0) { hits, seam in
            let before = start + seam
            let after = end + seam
            if end >= start { return hits + Int(floor(after) - floor(before)) }
            return hits + Int(ceil(before) - ceil(after))
        }
    }

    static func wrapped(_ turn: Double) -> Double { turn - turn.rounded(.down) }
}

extension StudyPie {
    var seamTurns: [Double] {
        let visible = drawn.filter { $0.value > 0 }
        guard visible.count > 1 else { return [] }
        let total = visible.reduce(0) { $0 + $1.value }
        var sum = 0.0
        return visible.map { slice in
            defer { sum += slice.value }
            return sum / total
        }
    }

    /// The slice under a finger at this turn, with the donut turned clockwise by the rotation.
    func slice(atTurn turn: Double, rotatedBy rotation: Angle) -> Slice? {
        slice(atTurn: PieTurn.wrapped(turn - rotation.degrees / 360))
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
