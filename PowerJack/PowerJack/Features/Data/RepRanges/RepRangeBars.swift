import SwiftUI

/// Charts that have already drawn in since launch. Kept in memory only, so a fresh launch draws them again.
enum ChartDrawMemory {
    private static var drawn: Set<String> = []

    static func hasDrawn(_ key: String) -> Bool { drawn.contains(key) }
    static func markDrawn(_ key: String) { drawn.insert(key) }
    static func forget() { drawn.removeAll() }
}

/// The four rep ranges' colors, deep and warm for heavy sets through lighter and cool for high reps.
/// Every color keeps white labels readable in both appearances.
enum RepRangePalette {
    static func color(_ index: Int, scheme: ColorScheme) -> Color {
        let light: [(Double, Double, Double)] = [(0.70, 0.18, 0.16), (0.82, 0.38, 0.13), (0.15, 0.53, 0.55), (0.30, 0.47, 0.80)]
        let dark: [(Double, Double, Double)] = [(0.80, 0.26, 0.22), (0.86, 0.45, 0.18), (0.18, 0.60, 0.62), (0.38, 0.55, 0.88)]
        let (red, green, blue) = (scheme == .dark ? dark : light)[min(max(index, 0), 3)]
        return Color(red: red, green: green, blue: blue)
    }
}

extension EnvironmentValues {
    /// The rep range picked in the legend. Bars keep its pieces bright and fade the rest.
    @Entry var repRangeFocus: Int?
}

/// Each row's sets split across the rep ranges, as one full-width bar.
/// Draws in once per launch: rows fade in top to bottom while each bar grows from the left.
/// Tapping a legend chip highlights that range in every bar.
struct RepRangeBars: View {
    let rows: [RepRangeRow]
    /// The gallery tile: bars only, no names, labels or motion.
    var compact = false
    /// Names this chart for `ChartDrawMemory`. Nil never animates.
    var drawKey: String?
    /// Rows open their link when tapped.
    var opensLinks = true
    var showsLegend = true
    /// The picked range, shared when several charts on one page follow one legend. Nil keeps it to this chart.
    var focus: Binding<Int?>?
    /// The row picked elsewhere, such as in a pie. Other rows fade.
    var pickedRow: String?

    static let rowDelay = 0.06
    static let growDuration = 0.6

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    /// False until the draw-in starts, when each row animates to its full length.
    @State private var drawn: Bool
    @State private var ownFocus: Int?

    init(rows: [RepRangeRow], compact: Bool = false, drawKey: String? = nil, opensLinks: Bool = true,
         showsLegend: Bool = true, focus: Binding<Int?>? = nil, pickedRow: String? = nil) {
        self.pickedRow = pickedRow
        self.rows = rows
        self.compact = compact
        self.drawKey = drawKey
        self.opensLinks = opensLinks
        self.showsLegend = showsLegend
        self.focus = focus
        _drawn = State(initialValue: compact || drawKey.map(ChartDrawMemory.hasDrawn) ?? true)
    }

    var body: some View {
        if compact {
            VStack(spacing: 6) {
                ForEach(rows.prefix(6)) { row in
                    RepRangeBar(split: row.split, height: 12, showsLabels: false, progress: 1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let focus = focus ?? $ownFocus
            VStack(alignment: .leading, spacing: 16) {
                if showsLegend { RepRangeLegend(focus: focus) }
                VStack(spacing: 6) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        rowView(row, index: index)
                            .opacity(pickedRow == nil || pickedRow == row.name ? 1 : 0.35)
                    }
                }
                .animation(.snappy(duration: 0.25), value: pickedRow)
                .environment(\.repRangeFocus, focus.wrappedValue)
            }
            .onAppear(perform: drawIn)
        }
    }

    @ViewBuilder private func rowView(_ row: RepRangeRow, index: Int) -> some View {
        let content = RepRangeRowView(row: row, index: index, drawn: drawn, showsChevron: opensLinks && row.link != nil)
        if opensLinks, let link = row.link {
            Group {
                switch link {
                // A muscle opens its rep-range page. A lift opens its own lift page.
                case .muscle, .group: NavigationLink(value: link) { content }
                case .lift(let key): NavigationLink(value: DataRoute.lift(key)) { content }
                }
            }
            .buttonStyle(RepRangeRowStyle())
        } else {
            content
        }
    }

    private func drawIn() {
        guard !drawn else { return }
        if let drawKey { ChartDrawMemory.markDrawn(drawKey) }
        if reduceMotion {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { drawn = true }
        } else {
            // Each row carries its own delay, so one change starts the whole cascade.
            withAnimation(.easeOut(duration: Self.growDuration)) { drawn = true }
        }
    }
}

/// One row: name and set count above its split bar.
private struct RepRangeRowView: View {
    let row: RepRangeRow
    let index: Int
    let drawn: Bool
    let showsChevron: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private var delay: Double { reduceMotion ? 0 : Double(index) * RepRangeBars.rowDelay }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let dot = row.dot {
                    // The row's slice color in the pie above.
                    Circle().fill(ChartPalette.color(at: dot, scheme: scheme)).frame(width: 10, height: 10)
                }
                Text(row.name).font(.headline).foregroundStyle(.primary).lineLimit(2)
                if let share = row.share {
                    Text(StudyPie.percent(share)).font(.headline).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer(minLength: 8)
                if let change = row.change {
                    RepChangeText(change: change)
                } else if row.share == nil {
                    Text(row.split.total == 1 ? "1 set" : "\(row.split.total) sets")
                        .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            .opacity(drawn ? 1 : 0)
            .animation(.easeOut(duration: 0.25).delay(delay), value: drawn)
            RepRangeBar(split: row.split, height: 28, showsLabels: true, progress: drawn ? 1 : 0, delay: delay)
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.name)
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(showsChevron ? .isButton : [])
    }

    private var accessibilityValue: String {
        let parts = zip(RepRangeSplit.ranges, row.split.percents).filter { $1 > 0 }.map { "\($1)% \($0.name) reps" }
        let share = row.share.map { "\(StudyPie.percent($0)) of reps" }
        let change = row.change.map { RepChangeText.spoken($0) }
        return ([share, change].compactMap { $0 } + ["\(row.split.total) sets"] + parts).joined(separator: ", ")
    }
}

/// Reps gained or lost against the span before, such as "+120": green for a gain, muted for a drop.
struct RepChangeText: View {
    let change: Int
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(change > 0 ? "+\(change.formatted())" : change.formatted())
            .font(.subheadline.weight(change > 0 ? .semibold : .regular)).monospacedDigit()
            .foregroundStyle(change > 0 ? AnyShapeStyle(ChartPalette.primary(scheme)) : AnyShapeStyle(.secondary))
    }

    static func spoken(_ change: Int) -> String {
        change == 0 ? "no change in reps" : "\(abs(change).formatted()) reps \(change > 0 ? "more" : "fewer") than before"
    }
}

/// A full-width capsule split into the rep ranges with small gaps, each share written inside when it fits.
struct RepRangeBar: View {
    let split: RepRangeSplit
    let height: CGFloat
    let showsLabels: Bool
    /// 0 is empty, 1 is full length. The bar grows from the left.
    let progress: Double
    var delay: Double = 0

    @Environment(\.colorScheme) private var scheme
    @Environment(\.repRangeFocus) private var focus
    private static let gap: CGFloat = 2
    /// How much of a piece shows while another range is picked.
    static let fadedOpacity = 0.25
    /// Shares below this have no room for their label.
    private static let labelShare = 12

    var body: some View {
        GeometryReader { proxy in
            let pieces = split.counts.indices.filter { split.counts[$0] > 0 }
            let usable = max(0, proxy.size.width - Self.gap * CGFloat(max(0, pieces.count - 1)))
            HStack(spacing: Self.gap) {
                ForEach(pieces, id: \.self) { index in
                    let percent = split.percents[index]
                    let start = pieces.prefix { $0 != index }.reduce(0) { $0 + split.fractions[$1] }
                    Rectangle()
                        .fill(RepRangePalette.color(index, scheme: scheme))
                        .frame(width: usable * split.fractions[index])
                        .overlay {
                            if showsLabels && percent >= Self.labelShare {
                                Text("\(percent)%")
                                    .font(.caption.weight(.semibold)).monospacedDigit()
                                    .foregroundStyle(.white)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                                    .opacity(progress)
                                    // A label shows once the growing bar reaches the end of its piece.
                                    .animation(.easeOut(duration: 0.2)
                                        .delay(delay + RepRangeBars.growDuration * (start + split.fractions[index]) * 0.8),
                                               value: progress)
                            }
                        }
                        .opacity(focus == nil || focus == index ? 1 : Self.fadedOpacity)
                }
            }
            .animation(.snappy(duration: 0.3), value: focus)
            .frame(width: proxy.size.width, alignment: .leading)
            .mask(alignment: .leading) {
                Capsule().frame(width: max(0, proxy.size.width * progress))
                    .animation(.easeOut(duration: RepRangeBars.growDuration).delay(delay), value: progress)
            }
            .animation(.smooth(duration: 0.45), value: split)
        }
        .frame(height: height)
    }
}

/// The ranges' colors with their names, as small chips.
/// Tapping a chip picks its range, tapping it again clears the pick.
struct RepRangeLegend: View {
    @Binding var focus: Int?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ViewThatFits(in: .horizontal) {
            chips
            ScrollView(.horizontal) { chips }.scrollIndicators(.hidden)
        }
        .sensoryFeedback(.selection, trigger: focus)
    }

    private var chips: some View {
        HStack(spacing: 6) {
            ForEach(RepRangeSplit.ranges.indices, id: \.self) { index in
                let on = focus == index
                let color = RepRangePalette.color(index, scheme: scheme)
                Button {
                    withAnimation(.snappy(duration: 0.3)) { focus = on ? nil : index }
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(color).frame(width: 8, height: 8)
                        Text(RepRangeSplit.ranges[index].name + " reps").font(.caption).lineLimit(1)
                            .fontWeight(on ? .semibold : nil)
                    }
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(on ? AnyShapeStyle(color.opacity(0.22)) : AnyShapeStyle(.quaternary.opacity(0.6)),
                                in: .capsule)
                    .overlay { Capsule().strokeBorder(color, lineWidth: 1).opacity(on ? 1 : 0) }
                    .opacity(focus == nil || on ? 1 : 0.45)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityHint(on ? "Shows every range" : "Highlights this range in every bar")
            }
        }
    }
}

/// A whole-row press highlight with a light tap.
struct RepRangeRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.quaternary)
                    .padding(.horizontal, -10)
                    .opacity(configuration.isPressed ? 1 : 0)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { _, pressed in pressed }
    }
}

#Preview("Rep range bars") {
    let rows = [
        RepRangeRow(name: "Shoulders", split: RepRangeSplit(reps: [5, 5, 8, 8, 8, 10, 12, 12, 15, 20]), link: .muscle(.shoulders)),
        RepRangeRow(name: "Chest", split: RepRangeSplit(reps: [3, 5, 6, 8, 8, 8, 10]), link: .muscle(.chest)),
        RepRangeRow(name: "Calves", split: RepRangeSplit(reps: [12, 15, 20, 20]), link: .muscle(.calves)),
    ]
    NavigationStack {
        ScrollView { RepRangeBars(rows: rows, drawKey: "preview").padding() }
    }
}
