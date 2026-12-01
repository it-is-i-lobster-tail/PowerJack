import SwiftUI

struct StudyReadingGuide: View {
    let study: StudyResult

    @State private var isExpanded = false

    var body: some View {
        ControlGroup {
            VStack(alignment: .leading, spacing: 8) {
                Text(study.question ?? study.id.readingCopy(each: study.grain).question)
                    .fontWeight(.semibold)
                    .accessibilityAddTraits(.isHeader)
                Text(study.scope)
                    .foregroundStyle(.secondary)
                if study.figure == nil {
                    Text(study.emptyReason)
                } else {
                    if let example = study.readingExample {
                        Text(example)
                    }
                    if study.question == nil { Text(study.id.readingCopy(each: study.grain).practice) }
                }
                if study.question == nil {
                    DisclosureGroup("How it’s calculated") {
                        Text(study.readingMethod)
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                    }
                }
            }
            .font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
        } label: {
            Text("How to Read")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .controlGroupStyle(ReadingGuideStyle(isExpanded: $isExpanded))
        .padding(.vertical, 4)
        .overlay(alignment: .top) { Divider() }
    }
}

private struct ReadingGuideStyle: ControlGroupStyle {
    @Binding var isExpanded: Bool

    func makeBody(configuration: Configuration) -> some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            configuration.content
        } label: {
            configuration.label
        }
        .accessibilityIdentifier("data.readingGuide")
    }
}

extension TrainingStudy {
    /// How the chart is worked out, in plain words. `grain` names the buckets, such as "month".
    fileprivate func reading(each grain: String) -> String {
        switch self {
        case .strength:
            "Each workout's best set gives an estimated one-rep max from its weight, reps and, when logged, reps left in the tank. Lifts without weight show the most reps in one set."
        case .weeklySets:
            "Completed working sets, warmups left out. Each set counts once, for its lift's main muscle."
        case .records:
            "The heaviest completed working set at each exact rep count, and when you first lifted it."
        case .repRanges:
            "Completed working sets for each muscle, split by their reps: 1–5, 6–10, 11–15 and 16 or more."
        case .workouts:
            "Workouts with at least one completed working set, counted once each, imported ones too."
        case .totalLifted:
            "Weight × reps for every completed working set, added up. Bodyweight, band and warmup sets are left out."
        case .changes:
            "Reps in completed working sets in the chosen period minus reps in the equally long period before it."
        case .repsOverTime:
            "Reps in completed working sets each \(grain). Each set counts once, for its lift's main muscle."
        case .bands:
            "Each dot is a set with the band you logged. Your bands sit lightest at the bottom."
        }
    }

    fileprivate func readingCopy(each grain: String) -> (question: String, practice: String) {
        switch self {
        case .strength:
            ("Am I getting stronger?", "A rising line means the same effort moves more weight. One low day is normal.")
        case .weeklySets:
            ("Is each muscle getting enough work?", "Compare weeks with each other. A run of low weeks is worth a look.")
        case .records:
            ("What's my heaviest set for these reps?", "Gaps between neighbours show rep counts you could push.")
        case .repRanges:
            ("Do I train heavy or light?", "Most programs mix ranges. A muscle stuck in one range may like a change.")
        case .workouts:
            ("How often do I train?", "Steady bars mean a steady habit. Dips line up with travel, illness or rest weeks.")
        case .totalLifted:
            ("How much weight have I moved?", "More weight moved usually means more work done, but heavier isn't always better.")
        case .changes:
            ("Which lifts got more or fewer reps?", "Bars to the right gained reps. A big drop may be a lift you swapped out.")
        case .repsOverTime:
            ("How many reps did I do each \(grain)?", "Compare \(grain)s to see when you trained a muscle more or less.")
        case .bands:
            ("Am I moving up bands?", "Dots climbing over time mean you're using heavier bands.")
        }
    }
}

extension StudyResult {
    fileprivate var readingMethod: String { id.reading(each: grain) }
    /// The bucket the bars count, such as "day" over a short range.
    fileprivate var grain: String { timeline?.noun.lowercased() ?? "month" }

    var readingExample: String? {
        if question != nil {
            guard let table = detail ?? plottedValues, let row = table.rows.first else { return nil }
            return zip(table.columns, row).map { "\($0): \($1)" }.joined(separator: " · ")
        }
        guard let figure = readingFigure ?? figure else { return nil }
        switch figure {
        case .bars(let bars):
            guard let bar = exampleBar(in: bars) else { return nil }
            let axis = horizontalCategories ? xLabel : yLabel
            let measure = axis.components(separatedBy: " (")[0].lowercased()
            let related = bars.filter { $0.label == bar.label && !$0.group.isEmpty }
            if id == .repsOverTime, !related.isEmpty {
                let values = related.map { "\($0.value.studyNumber) reps for \($0.group)" }
                return "For \(bar.label), you logged \(values.formatted(.list(type: .and)))."
            }
            if id == .records {
                return "Your heaviest set of \(bar.label) reps was \(measurement(bar.value, axis: axis))."
            }
            if related.count > 1 {
                let values = related.map { "\($0.group) at \(measurement($0.value, axis: axis))" }
                    .formatted(.list(type: .and))
                return "For \(bar.label), \(measure) breaks down as \(values)."
            }
            return "For \(bar.label), \(bar.group.isEmpty ? measure : bar.group) was \(measurement(bar.value, axis: axis))."
        case .traces(let series, let dates):
            return traceExample(series, dates: dates)
        case .liftPanels(let series):
            guard let lift = series.max(by: { ($0.points.last?.x ?? 0) < ($1.points.last?.x ?? 0) }),
                let point = lift.points.last else { return nil }
            let current = "Your estimated max for \(lift.name) was \(measurement(point.y)) on \(dateLabel(point.x))."
            guard let prior = lift.points.dropLast().last else { return current }
            return "\(current) It was \(measurement(prior.y)) on \(dateLabel(prior.x))."
        case .comparison(let points, _):
            let categories = points.map(\.category).studyUnique
            guard let lift = categories.first(where: { category in points.count { $0.category == category } > 1 })
                ?? categories.first else { return nil }
            let values = points.filter { $0.category == lift }.map {
                "\($0.series): \(measurement($0.value, axis: xLabel))"
            }
            return "For \(lift), \(values.formatted(.list(type: .and)))."
        case .bandSets(let chart):
            guard let last = chart.points.last, let band = chart.bands.first(where: { $0.rank == last.rank }) else { return nil }
            return "On \(last.date.formatted(date: .abbreviated, time: .omitted)), a set used \(band.name)."
        case .attempts(let counts):
            guard let count = counts.max(by: { $0.attempts < $1.attempts }), count.attempts > 0 else { return nil }
            let rate = 100 * Double(count.made) / Double(count.attempts)
            return "\(count.made) of \(count.attempts) opening sets at \(count.label) reached the target (\(rate.studyNumber)%)."
        case .matrix(let columns, let rows, let values):
            for (row, cells) in zip(rows, values).reversed() {
                if let (column, value) = zip(columns, cells).first(where: { ($0.1 ?? 0) > 0 }),
                    let value {
                    return "The cell for \(row) and \(column) shows \(value.studyNumber) working sets."
                }
            }
            for (row, cells) in zip(rows, values).reversed() {
                if let (column, _) = zip(columns, cells).first(where: { $0.1 == 0 }) {
                    return "The cell for \(row) and \(column) shows zero matching sets."
                }
            }
            return nil
        case .table(let table):
            return tableExample(table)
        }
    }

    private func exampleBar(in bars: [StudyBar]) -> StudyBar? {
        switch id {
        case .changes: bars.max { abs($0.value) < abs($1.value) }
        case .repsOverTime, .totalLifted, .weeklySets, .workouts: bars.last(where: { $0.value != 0 }) ?? bars.last
        default: bars.first(where: { $0.value != 0 }) ?? bars.first
        }
    }

    private func traceExample(_ series: [StudySeries], dates: Bool) -> String? {
        guard let track = series.first, let point = track.points.last else { return nil }
        let position = dates ? dateLabel(point.x) : "\(xLabel.lowercased()) \(point.x.studyNumber)"
        return "\(track.name) shows \(measurement(point.y)) at \(position)."
    }

    private func tableExample(_ table: StudyTable) -> String? {
        guard let row = table.rows.first(where: { !$0.dropFirst().allSatisfy { $0 == "—" } }),
            let name = row.first else { return nil }
        if id == .records, row.count == 3 {
            return "Your heaviest set of \(name) reps was \(row[1]), first lifted on \(row[2])."
        }
        let fields = zip(table.columns.dropFirst(), row.dropFirst()).filter { $0.1 != "—" }.prefix(3)
        guard !fields.isEmpty else { return nil }
        return "For \(name), the table shows \(fields.map { "\($0.0.lowercased()): \($0.1)" }.formatted(.list(type: .and)))."
    }

    private func dateLabel(_ timestamp: Double) -> String {
        Date(timeIntervalSince1970: timestamp).formatted(date: .abbreviated, time: .omitted)
    }

    private func measurement(_ value: Double, axis: String? = nil) -> String {
        let label = axis ?? yLabel
        guard label.hasSuffix(")"), let unitStart = label.lastIndex(of: "(") else {
            return value.studyNumber
        }
        let unit = label[label.index(after: unitStart)..<label.index(before: label.endIndex)]
        return unit == "%" ? "\(value.studyNumber)%" : "\(value.studyNumber) \(unit)"
    }

}
