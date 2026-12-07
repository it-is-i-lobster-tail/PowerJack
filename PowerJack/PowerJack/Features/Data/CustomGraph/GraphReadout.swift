import SwiftUI

extension CustomGraph {
    var metricLabel: String {
        settings.measureLabel
    }

    var valueAxisTitle: String {
        let symbol = settings.metric.axisUnit(unit)
        return symbol.isEmpty ? metricLabel : "\(metricLabel) (\(symbol))"
    }

    var alongAxisTitle: String {
        let axis = settings.axis
        if axis == .date { return bucket == .day ? "Day" : bucket == .weekOfYear ? "Week starting" : "Month" }
        if axis == .eachSetReps { return "Reps per set" }
        let suffix = axis.metric?.axisUnit(unit) ?? (axis.isWeight ? unit.symbol : "")
        return suffix.isEmpty ? axis.label : "\(axis.label) (\(suffix))"
    }

    /// Midnight at a bucket boundary can still be the previous day or year in the device's time zone.
    func dateAxisLabel(_ date: Date) -> (period: String, year: String) {
        var format = Date.FormatStyle.dateTime
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        let period = bucket == .month ? format.month(.abbreviated) : format.month(.abbreviated).day()
        return (date.formatted(period), date.formatted(format.year()))
    }

    func valueText(_ raw: Double) -> String {
        valueText(raw, metric: settings.metric)
    }

    private func valueText(_ raw: Double, metric: GraphMetric) -> String {
        let amount = metric.shown(raw, unit: unit)
        let noun: String = switch metric {
        case .workouts: amount == 1 ? "workout" : "workouts"
        case .sets: amount == 1 ? "set" : "sets"
        case .reps, .maximumReps, .averageReps: amount == 1 ? "rep" : "reps"
        case .setTime: "min"
        default: unit.symbol
        }
        if metric == .setTime, amount < 1 {
            return "\(raw.formatted(.number.precision(.fractionLength(0...1)))) sec"
        }
        let number: String
        if metric == .averageReps, amount != 0, abs(amount) < 1 {
            number = amount.formatted(.number.precision(.significantDigits(1...2)))
        } else if metric == .averageReps || metric == .setTime || (metric.isWeight && unit == .kilograms) {
            number = amount.formatted(.number.precision(.fractionLength(0...2)))
        } else {
            number = amount.studyNumber
        }
        return "\(number) \(noun)"
    }

    func place(_ point: Point) -> String {
        if let date = point.date {
            return periodLabel(date) + (point.partialPeriod ? " (partial)" : "")
        }
        if settings.axis == .eachSetReps || settings.axis == .reps { return "\(label(point)) \(point.number == 1 ? "rep" : "reps")" }
        if let along = settings.axis.metric, let raw = point.number { return valueText(raw, metric: along) }
        return label(point)
    }

    var coverage: String {
        let sets = matchingSets == scopedSetCount
            ? "\(matchingSets.formatted()) matching \(matchingSets == 1 ? "set" : "sets")"
            : "\(matchingSets.formatted()) of \(scopedSetCount.formatted()) working sets had the needed data"
        return "\(sets) · \(matchingWorkouts.formatted()) \(matchingWorkouts == 1 ? "workout" : "workouts")"
    }

    var emptyReason: String {
        if scopedSetCount == 0 {
            if let filter = settings.setFilter {
                return "No working set matched \(filter.description(unit: unit)) for these exercises and dates."
            }
            return "No working sets were logged for these exercises and dates."
        }
        if settings.axis.metric != nil { return "No workout has data for both selected measures." }
        if settings.metric == .setTime { return "These sets have no usable set-clock times." }
        if settings.metric == .estimatedMax { return "These sets have no estimated one-rep max." }
        if settings.metric.isWeight || settings.axis == .weight { return "These sets have no qualifying external load for this chart." }
        return "These working sets have no data for the selected measures."
    }

    /// Describe an observed mark. A tie is called out, and a workout pair retains its date.
    var highlight: String? {
        let observed = points.filter { $0.observations > 0 }
        guard let peak = observed.max(by: { $0.value < $1.value }) else { return nil }
        let tied = observed.filter { $0.value == peak.value }
        let amount = valueText(peak.value)
        if let association = workoutAssociation { return association }
        if settings.axis.isCategory, settings.metric.adds, measuredValue > 0,
           let leader = categoryTotals.max(by: { $0.value < $1.value }) {
            let leaders = categoryTotals.compactMap { $0.value == leader.value ? $0.key : nil }.sorted()
            if leaders.count == 1 {
                let share = (leader.value / measuredValue).formatted(.percent.precision(.fractionLength(0)))
                let scope = settings.axis != .muscle ? "logged"
                    : settings.metric == .sets ? "counted by muscle" : "assigned to a primary muscle"
                return "\(leader.key) accounts for \(share) of the \(valueText(measuredValue)) \(scope)."
            }
            let names = leaders.count <= 3 ? leaders.formatted(.list(type: .and))
                : "\(leaders.count) \(settings.axis == .lift ? "exercises" : "muscles")"
            return "\(names) tied for the most at \(valueText(leader.value)) each."
        }
        if settings.axis == .eachSetReps, settings.metric == .heaviest {
            let modes = observed.filter { $0.observations == peakObservations }
            if peakObservations > 1, let first = modes.first {
                let description = [first.group, "\(place(first)) at \(valueText(first.value))"].filter { !$0.isEmpty }.joined(separator: " · ")
                if modes.count == 1 { return "You logged \(description) most often (\(peakObservations) sets)." }
                return "\(description) was one of \(modes.count) combinations logged \(peakObservations) times each."
            }
        }
        if let comparison = seriesComparison(observed) { return comparison }
        if settings.axis == .date, groups.isEmpty, observed.count == 1 {
            let period = bucket == .day ? "day" : bucket == .weekOfYear ? "week" : "month"
            return "\(place(peak)) was the only \(period) with a recorded value (\(amount))."
        }
        if tied.count > 1 {
            if groups.isEmpty, settings.axis == .date {
                let periods = bucket == .day ? "days" : bucket == .weekOfYear ? "weeks" : "months"
                if tied.count > 3 { return "\(tied.count) \(periods) tied at the high of \(amount)." }
                let dates = tied.compactMap(\.date)
                var format = Date.FormatStyle.dateTime.month(.abbreviated)
                if bucket != .month { format = format.day() }
                if Set(dates.map { calendar.component(.year, from: $0) }).count > 1 { format = format.year() }
                format.calendar = calendar
                format.timeZone = calendar.timeZone
                let labels = tied.compactMap { point in
                    point.date.map { $0.formatted(format) + (point.partialPeriod ? " (partial)" : "") }
                }.formatted(.list(type: .and))
                let when = bucket == .day ? "on" : bucket == .weekOfYear ? "in the weeks starting" : "in"
                return "The high was \(amount) \(when) \(labels)."
            }
            if groups.isEmpty, settings.axis == .weight, settings.metric.adds {
                let loads = tied.count <= 3 ? tied.map(place).formatted(.list(type: .and)) : "\(tied.count) loads"
                return "\(loads) tied for the most at \(amount) each."
            }
            return "\(tied.count) plotted values share the high of \(amount)."
        }
        if settings.axis.metric != nil {
            let date = peak.workoutDate?.formatted(date: .abbreviated, time: .omitted) ?? "Workout"
            return "\(date) · \(amount) with \(place(peak))."
        }
        if settings.axis == .date, groups.isEmpty, !settings.metric.countsActivity,
           let first = observed.first, let last = observed.last, first.date != last.date {
            return "\(valueText(first.value)) in \(place(first)) to \(valueText(last.value)) in \(place(last))."
        }
        let subject = [peak.group.isEmpty ? nil : peak.group, place(peak)].compactMap { $0 }.joined(separator: " · ")
        return "Peak \(amount) · \(subject)"

    }
    /// Compare observed values from the same two periods. A lift's extra earlier or later logs
    /// can't shift its baseline away from the other lift's.
    private func seriesComparison(_ observed: [Point]) -> String? {
        guard settings.axis == .date, groups.count > 1 else { return nil }
        let byDate = Dictionary(grouping: observed, by: \.date)
        let dates = byDate.keys.compactMap { $0 }.sorted()
        guard let latest = dates.last(where: { (byDate[$0]?.count ?? 0) >= 2 }),
              let rows = byDate[latest] else { return nil }
        let compared = rows.sorted {
            $0.value == $1.value ? $0.group < $1.group : $0.value > $1.value
        }.prefix(3)
        let lastLabel = place(compared[0])
        let values = compared.map { "\($0.group) \(valueText($0.value))" }.joined(separator: ", ")
        let noun = settings.grouping == .lift ? "exercises" : "muscles"
        let coverage = rows.count < groups.count ? " · \(rows.count) of \(groups.count) plotted \(noun) logged" : ""
        let leaders = rows.count > compared.count ? "Highest \(compared.count) · " : ""
        let snapshot = "\(lastLabel)\(coverage). \(leaders)\(values)."
        guard !settings.metric.countsActivity, compared.count == groups.count else { return snapshot }

        for date in dates.prefix(while: { $0 < latest }) {
            let starts = byDate[date] ?? []
            let changes = compared.compactMap { end -> String? in
                guard let start = starts.first(where: { $0.group == end.group }), start.value > 0 else { return nil }
                let delta = (end.value - start.value) / start.value
                let percent = delta.formatted(.percent.precision(.fractionLength(0...1)).sign(strategy: .always()))
                return "\(end.group) \(percent)"
            }
            if changes.count == compared.count, let first = starts.first {
                return "\(place(first)) to \(lastLabel) · \(changes.joined(separator: ", "))."
            }
        }
        return snapshot
    }

    /// Pearson's r describes the visible pairs, with one equally weighted observation per workout.
    /// Sparse, constant or split series keep the individual-workout readout instead.
    private var workoutAssociation: String? {
        guard settings.axis.metric != nil, groups.isEmpty, points.count >= 5 else { return nil }
        let pairs = points.compactMap { point in point.number.map { (x: $0, y: point.value) } }
        let count = Double(pairs.count)
        let meanX = pairs.reduce(0) { $0 + $1.x } / count
        let meanY = pairs.reduce(0) { $0 + $1.y } / count
        var xx = 0.0, yy = 0.0, xy = 0.0
        for pair in pairs {
            let dx = pair.x - meanX, dy = pair.y - meanY
            xx += dx * dx
            yy += dy * dy
            xy += dx * dy
        }
        guard xx > 0 && yy > 0 else { return nil }
        let r = min(1, max(-1, xy / sqrt(xx * yy)))
        let value = r.formatted(.number.precision(.fractionLength(2)))
        let countText = pairs.count.formatted()
        if abs(r) < 0.15 { return "Little linear correlation across \(countText) workouts (r = \(value))." }
        guard let along = settings.axis.metric else { return nil }
        func amount(_ metric: GraphMetric, higher: Bool) -> String {
            switch metric {
            case .sets: higher ? "more working sets" : "fewer working sets"
            case .reps: higher ? "more total reps" : "fewer total reps"
            case .weightMoved: higher ? "more weight moved" : "less weight moved"
            case .heaviest: higher ? "heavier top sets" : "lighter top sets"
            case .estimatedMax: higher ? "higher estimated maxes" : "lower estimated maxes"
            case .averageReps: higher ? "more reps per set on average" : "fewer reps per set on average"
            case .maximumReps: higher ? "more reps in the highest-rep set" : "fewer reps in the highest-rep set"
            case .setTime: higher ? "longer average set times" : "shorter average set times"
            case .workouts: higher ? "more workouts" : "fewer workouts"
            }
        }
        return "Workouts with \(amount(along, higher: true)) tended to have \(amount(settings.metric, higher: r > 0)) (correlation r = \(value) across \(countText) workouts)."
    }

}

struct SearchGraphCard: View {
    let result: SearchGraph
    let scope: String
    var identifier = "data.search.graph"
    let open: () -> Void

    var body: some View {
        let graph = result.graph
        VStack(alignment: .leading, spacing: 12) {
            Text(graph.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(scope).font(.subheadline).foregroundStyle(Color.primary.opacity(0.74))
            if graph.isEmpty {
                Label(graph.emptyReason, systemImage: "chart.xyaxis.line")
                    .font(.headline).padding(.vertical, 8)
            } else {
                CustomGraphFigure(graph: graph, preview: true)
                if let highlight = graph.highlight {
                    Text(highlight).font(.subheadline.weight(.semibold))
                }
                Text(graph.coverage).font(.caption).foregroundStyle(Color.primary.opacity(0.74))
                ForEach(graph.notes.filter { !graph.hasPreviewRanking || $0 != graph.categoryLimitNote }, id: \.self) { Text($0).font(.caption).foregroundStyle(Color.primary.opacity(0.74)) }
            }
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    graphActions(graph).fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 0) { graphActions(graph) }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .powerJackGroupedCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder private func graphActions(_ graph: CustomGraph) -> some View {
        if !graph.isEmpty { GraphValues(graph: graph) }
        Button(action: open) {
            Label("Open in Custom Graph", systemImage: "slider.horizontal.3")
                .frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).foregroundStyle(.tint).font(.subheadline.weight(.semibold))
        .accessibilityHint("Opens \(graph.title) in the graph editor.")
        .accessibilityIdentifier(identifier == "data.search.graph" ? "data.search.openGraph" : identifier + ".open")
    }
}

extension CustomGraph {
    fileprivate var hasPreviewRanking: Bool {
        settings.axis.isCategory && settings.style == .bar && groups.isEmpty
    }

    func observationText(_ point: Point) -> String {
        var details: [String] = []
        if settings.metric != .sets || settings.axis == .eachSetReps {
            details.append(point.observations == 1 ? "1 set" : "\(point.observations.formatted()) sets")
        }
        if let date = point.workoutDate { details.append(date.formatted(date: .abbreviated, time: .omitted)) }
        return details.joined(separator: " · ")
    }
}

/// A selected date shows every visible series for that date. Coincident workout points keep their count.
struct GraphPointDetail: View {
    let graph: CustomGraph
    let point: CustomGraph.Point

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let date = point.date, !graph.groups.isEmpty {
                Text(graph.place(point)).font(.subheadline.weight(.semibold))
                ForEach(graph.groups, id: \.self) { group in
                    let match = graph.points.first { $0.date == date && $0.group == group }
                    Text("\(group) · \(match.map { graph.valueText($0.value) } ?? "No recorded value")")
                        .font(.footnote).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text([point.group, graph.place(point), graph.valueText(point.value)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline.weight(.semibold))
                let coincident = point.workout == nil ? 0 : graph.points.filter {
                    $0.number == point.number && $0.value == point.value && $0.group == point.group
                }.count
                let detail = coincident > 1 ? "\(coincident) workouts share these values" : graph.observationText(point)
                if !detail.isEmpty { Text(detail).font(.footnote) }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("data.graph.selectedPoint")
    }
}

/// The table uses a native List so a long workout log can be inspected without laying out every row.
struct GraphValues: View {
    let graph: CustomGraph
    @State private var presented = false

    var body: some View {
        Button {
            presented = true
        } label: {
            Label("Plotted values", systemImage: "tablecells")
                .frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).foregroundStyle(.tint).font(.subheadline.weight(.semibold))
        .accessibilityValue("\(graph.points.count) values")
        .accessibilityIdentifier("data.graph.values")
        .sheet(isPresented: $presented) { GraphValuesSheet(graph: graph) }
    }
}

private struct GraphValuesSheet: View {
    let graph: CustomGraph
    @State private var group: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let points = group.map { selected in graph.points.filter { $0.group == selected } } ?? graph.points
        NavigationStack {
            List {
                Section {
                    Text(graph.title).font(.headline)
                    Text(graph.coverage).font(.subheadline)
                    if !graph.groups.isEmpty {
                        Picker("Series", selection: $group) {
                            Text("All series").tag(nil as String?)
                            ForEach(graph.groups, id: \.self) { Text($0).tag(Optional($0)) }
                        }
                    }
                }
                Section {
                    ForEach(points) { point in
                        VStack(alignment: .leading, spacing: 4) {
                            if group == nil && !point.group.isEmpty { Text(point.group).font(.caption.weight(.semibold)) }
                            LabeledContent(graph.place(point)) {
                                Text(graph.valueText(point.value)).monospacedDigit().foregroundStyle(.primary)
                            }
                            let detail = graph.observationText(point)
                            if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Color.primary.opacity(0.74)) }
                        }
                        .padding(.vertical, 2)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel([point.group, graph.place(point), graph.valueText(point.value),
                                             graph.observationText(point)].filter { !$0.isEmpty }.joined(separator: ", "))
                    }
                } header: {
                    Text("\(graph.alongAxisTitle) · \(graph.valueAxisTitle) · \(points.count.formatted()) values")
                        .textCase(nil)
                }
            }
            .navigationTitle("Plotted values").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDragIndicator(.visible)
    }
}
