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
    /// The page a slice opens to, when it isn't just the slice's own pie, such as Weight Moved's muscle with its chart.
    var page: ((StudyPie.Slice) -> OpenedSlice?)?
    @State private var opened: OpenedSlice?
    /// Each pie's picked slice, by pie title.
    @State private var picked: [String: String] = [:]

    var body: some View {
        if compact {
            if let pie = pies.first { StudyDonut(pie: pie, selected: .constant(nil), coast: .constant(nil)) }
        } else {
            VStack(alignment: .leading, spacing: 28) {
                ForEach(pies, id: \.title) { pie in
                    StudyPieSection(pie: pie, selected: $picked[pie.title], info: info) {
                        opened = page?($0) ?? OpenedSlice(name: $0.name, pie: pie.drilled(into: $0))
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

/// Weight moved piling up over a range, one band per pie slice. Each band only rises, and the stack ends on the pie's total.
struct WeightMovedTrend: Hashable {
    struct Series: Hashable {
        let slice: StudyPie.Slice
        /// Running totals, one per date.
        let values: [Double]
    }

    let dates: [Date]
    let range: DateInterval
    let unit: WeightUnit
    let series: [Series]

    /// The top of the stack on the last date.
    var total: Double { series.reduce(0) { $0 + ($1.values.last ?? 0) } }
}

private struct WeightMovedBreakdown: View {
    let name: String
    let pie: StudyPie
    let trend: WeightMovedTrend
    @State private var selected: String?
    @State private var opened: OpenedSlice?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Weight over time").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Text(pie.measure.exact(pie.total)).font(.title2.bold())
                    WeightMovedChart(trend: trend, pie: pie, selected: selected)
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
}

/// The stacked "Weight over time" chart: each band a pie slice in its color, rising to the pie's total.
struct WeightMovedChart: View {
    let trend: WeightMovedTrend
    let pie: StudyPie
    /// The pie's picked slice. The other bands fade.
    var selected: String?
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .caption) private var chartHeight = 155.0

    var body: some View {
        Chart {
            ForEach(trend.series.indices, id: \.self) { index in
                let series = trend.series[index]
                let ink = pie.ink(series.slice, scheme)
                let opacity = selected == nil || pie.isPicked(series.slice, by: selected) ? 1.0 : 0.22
                ForEach(trend.dates.indices, id: \.self) { point in
                    AreaMark(x: .value("Date", trend.dates[point]),
                             y: .value("Weight", series.values[point]),
                             series: .value("Exercise", index), stacking: .standard)
                        // Monotone never swings below a point, so the running totals only rise.
                        .interpolationMethod(.monotone)
                        .foregroundStyle(ink).opacity(opacity)
                        .accessibilityLabel(series.slice.name)
                }
            }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: trend.range.start...trend.range.end)
        // Headroom over the total, so the top of the stack never touches the edge.
        .chartYScale(domain: 0...max(1, trend.total * 1.1))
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
    @State private var tablePicks = 0
    @State private var inlineCoast: Task<Void, Never>?
    @State private var fullscreenCoast: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(pie.title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if let info { InfoButton(title: pie.title, text: info) }
                Spacer()
                ExpandChartButton(title: pie.title) {
                    inlineCoast?.cancel()
                    inlineCoast = nil
                    expanded = true
                }
            }
            StudyDonut(pie: pie, selected: $selected, rotation: $rotation, coast: $inlineCoast, tapPicked: tapPicked).frame(height: 220)
            if showsTable {
                StudyPieTable(pie: pie, selected: selected) { name in
                    inlineCoast?.cancel()
                    inlineCoast = nil
                    tablePicks += 1
                    if selected == name { tapPicked(name) } else { selected = name }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: tablePicks)
        .onChange(of: pie) { selected = nil }
        .fullScreenCover(isPresented: $expanded) {
            ExpandedChartPresentation(title: pie.title, close: { expanded = false }, accessory: { EmptyView() }) {
                // No pages open from full screen, so tapping the picked slice again only goes back to the whole.
                StudyDonut(pie: pie, selected: $selected, rotation: $rotation, coast: $fullscreenCoast, opens: false) { _ in selected = nil }
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .modifier(ExportableChart())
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

/// Spin emphasis follows angular position directly, not an animation restarted at every seam.
private struct DonutMarks: View, Equatable {
    let pie: StudyPie
    let selected: String?
    let focusTurn: Double?
    let interactive: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pie == rhs.pie && lhs.selected == rhs.selected && lhs.interactive == rhs.interactive && lhs.focusTurn == rhs.focusTurn
    }

    var body: some View {
        let slices = pie.drawn
        let starts = slices.reduce(into: [0.0]) { $0.append(($0.last ?? 0) + pie.share($1)) }
        return Chart(Array(slices.enumerated()), id: \.element.name) { index, slice in
            let on = pie.isPicked(slice, by: selected)
            let emphasis = focusTurn.map { PieTurn.focus(at: $0, start: starts[index], width: pie.share(slice)) }
            SectorMark(angle: .value(pie.title, slice.value), innerRadius: .ratio(0.6),
                       outerRadius: .ratio(emphasis.map { 0.92 + 0.08 * $0 } ?? (on || !interactive ? 1 : 0.92)), angularInset: interactive ? 1.5 : 1)
                .cornerRadius(interactive ? 3 : 2)
                .foregroundStyle(pie.ink(slice, scheme))
                .opacity(emphasis.map { 0.35 + 0.65 * $0 } ?? (selected == nil || on ? 1 : 0.35))
                .accessibilityLabel(slice.name)
                .accessibilityValue(StudyPie.percent(pie.share(slice)))
        }
        .chartLegend(.hidden)
        .animation(reduceMotion || focusTurn != nil ? nil : .easeInOut(duration: 0.22), value: selected)
    }
}

private struct StudyDonut: View {
    let pie: StudyPie
    @Binding var selected: String?
    /// How far the donut is turned clockwise. The gallery tile never turns.
    var rotation: Binding<Angle> = .constant(.zero)
    @Binding var coast: Task<Void, Never>?
    /// False where tapping the picked slice can't open it, so the middle shows no chevron.
    var opens = true
    /// Nil on the gallery tile, which only draws the pie.
    var tapPicked: ((String) -> Void)?
    /// Where the finger is round the ring, while it's down.
    @State private var fingerTurn: Double?
    /// True once the finger has moved far enough to spin rather than tap.
    @State private var spinning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ringPicks = 0
    @State private var landings = 0
    @State private var caught = false
    @State private var impact: UIImpactFeedbackGenerator?

    var body: some View {
        DonutMarks(pie: pie, selected: selected,
                   focusTurn: !reduceMotion && (spinning || coast != nil) ? -rotation.wrappedValue.degrees / 360 : nil,
                   interactive: tapPicked != nil)
        .equatable()
        // Only the ring turns. The middle stays upright.
        .rotationEffect(rotation.wrappedValue)
        .overlay {
            GeometryReader { geometry in
                if tapPicked != nil {
                    let radius = min(geometry.size.width, geometry.size.height) / 2
                    let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
                    let seams = pie.seamTurns
                    middle.frame(width: radius).position(center)
                    Color.clear
                        .contentShape(Ring(center: center, inner: radius * 0.5, outer: radius * 1.05), eoFill: true)
                        .gesture(spinOrTap(center: center, seams: seams))
                }
            }
        }
        .sensoryFeedback(.selection, trigger: ringPicks)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.5), trigger: landings)
        .onDisappear { coast?.cancel(); coast = nil }
        .onChange(of: pie) { coast?.cancel(); coast = nil }
        .onChange(of: reduceMotion) { if reduceMotion { coast?.cancel(); coast = nil } }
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
                    if impact == nil { impact = UIImpactFeedbackGenerator(style: .rigid) }
                    impact?.prepare()
                    caught = coast != nil
                    coast?.cancel()
                    coast = nil
                    fingerTurn = PieTurn.turn(of: drag.startLocation, from: center)
                }
                if hypot(drag.translation.width, drag.translation.height) >= 10 { spinning = true }
                guard spinning, let last = fingerTurn else { return }
                let now = PieTurn.turn(of: drag.location, from: center)
                _ = advance(by: PieTurn.step(from: last, to: now) * 360, seams: seams)
                fingerTurn = now
            }
            .onEnded { drag in
                defer { fingerTurn = nil; spinning = false; caught = false }
                if spinning {
                    if let last = fingerTurn {
                        let end = PieTurn.turn(of: drag.location, from: center)
                        _ = advance(by: PieTurn.step(from: last, to: end) * 360, seams: seams)
                    }
                    coast(from: PieTurn.spinSpeed(of: drag.velocity, at: drag.location, from: center), seams: seams)
                } else if !caught, let name = pie.slice(atTurn: PieTurn.turn(of: drag.location, from: center),
                                               rotatedBy: rotation.wrappedValue)?.name {
                    ringPicks += 1
                    if name == selected { tapPicked?(name) } else { selected = name }
                }
            }
    }

    private func advance(by degrees: Double, seams: [Double]) -> Int {
        let start = rotation.wrappedValue.degrees
        let end = start + degrees
        let hits = PieTurn.crossings(from: start / 360, to: end / 360, seams: seams)
        let angle = Angle.degrees(end)
        rotation.wrappedValue = angle
        let name = pie.slice(atTurn: 0, rotatedBy: angle)?.name
        if selected != name { selected = name }
        // Submit every logical crossing outside the SwiftUI render cycle. UIKit may
        // merge simultaneous impacts; don't queue stale ticks after the wheel stops.
        for _ in 0..<hits { impact?.impactOccurred(intensity: 0.9) }
        if hits > 0 { impact?.prepare() }
        return hits
    }

    /// Lets the donut keep turning after a flick, slowing to a stop within about one more turn.
    private func coast(from speed: Double, seams: [Double]) {
        let initial = PieTurn.releaseSpeed(speed, reduceMotion: reduceMotion)
        guard initial != 0 else { landings += 1; return }
        coast = Task { @MainActor in
            var speed = initial
            let clock = ContinuousClock()
            var last = clock.now
            while abs(speed) > 4, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(8))
                guard !Task.isCancelled else { return }
                let now = clock.now
                let seconds = min((now - last) / .seconds(1), 1.0 / 30)
                last = now
                let hits = advance(by: speed * seconds, seams: seams)
                speed = PieTurn.remainingSpeed(speed, seconds: seconds, hits: hits)
            }
            guard !Task.isCancelled else { return }
            coast = nil
            landings += 1
        }
    }
}

/// The angle math behind spinning a donut. Turns go clockwise from twelve o'clock, 0 to 1 for a full circle.
enum PieTurn {
    /// A narrow smooth band either side of the wedge edge, even for a sliver at the wrap.
    static func focus(at turn: Double, start: Double, width: Double) -> Double {
        guard width > 0 else { return 0 }
        guard width < 1 else { return 1 }
        let band = min(0.016, width / 2)
        let inside = width / 2 - abs(step(from: start + width / 2, to: turn))
        let t = min(1, max(0, 0.5 + inside / (2 * band)))
        return t * t * (3 - 2 * t)
    }

    static func releaseSpeed(_ speed: Double, reduceMotion: Bool) -> Double {
        guard !reduceMotion, abs(speed) >= 65 else { return 0 }
        let gain = 0.45 + 0.9 * min(abs(speed) / 800, 1)
        return min(max(speed * gain, -1400), 1400)
    }

    static func remainingSpeed(_ speed: Double, seconds: Double, hits: Int) -> Double {
        speed * exp(-seconds / 0.42) * pow(0.87, Double(hits))
    }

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

    /// A wedge owns its leading edge. Use the same half-open interval in both
    /// directions so stopping or reversing exactly on a seam matches the pick.
    static func crossings(from start: Double, to end: Double, seams: [Double]) -> Int {
        seams.reduce(0) { hits, seam in
            let before = start + seam
            let after = end + seam
            return hits + Int(abs(ceil(after) - ceil(before)))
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