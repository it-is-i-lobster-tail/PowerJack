import SwiftUI

/// The gallery's first tile, which opens every exercise's strength. Its picture is the most trained exercises.
struct ExercisesTile: View {
    let exercises: [DataSummary.Lift]
    let unit: WeightUnit

    var filter: ExerciseListFilter?
    /// A search's tile names its page, as the page's own title does.
    private var title: String { filter.map { "Exercises · \($0.name)" } ?? "Exercises" }
    private var subtitle: String { filter == nil ? "Est. max for each" : "Most trained first" }

    var body: some View {
        NavigationLink(value: DataRoute.exercises(filter)) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                VStack(spacing: 6) {
                    ForEach(exercises.prefix(5)) { lift in
                        HStack(spacing: 6) {
                            Text(lift.name).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(DataFormat.estimate(lift.now, unit)).monospacedDigit().fontWeight(.semibold)
                        }
                        .font(.caption)
                    }
                    Spacer(minLength: 0)
                }
                .aspectRatio(1.7, contentMode: .fit)
                .padding(.top, 8)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .powerJackGroupedCard()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint("Shows estimated maxes for the listed exercises.")
        .accessibilityIdentifier("data.exercises.tile")
    }
}

/// Every exercise with an estimated max, most trained first. Each row opens the exercise's page.
struct ExercisesPage: View {
    let exercises: [DataSummary.Lift]
    let recordKeys: Set<String>
    let unit: WeightUnit
    let today: Date
    let calendar: Calendar
    var scopeName: String?

    var body: some View {
        List {
            Section {
                ForEach(exercises) { lift in
                    NavigationLink(value: DataRoute.lift(lift.key)) { row(lift) }
                }
            } footer: {
                Text("Change over \(DataSummary.range.phrase).")
            }
        }
        .navigationTitle(scopeName.map { "Exercises · \($0)" } ?? "Exercises")
        .navigationSubtitle("Most trained first")
    }

    private func row(_ lift: DataSummary.Lift) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(lift.name).lineLimit(2)
                if recordKeys.contains(lift.key) {
                    Text("\(Image(systemName: "trophy.fill")) New record")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                } else if lift.trend.isEmpty {
                    Text("Last trained " + DataFormat.relativeDay(lift.lastTrained, today: today, calendar: calendar))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The same width on every row, so the numbers line up whether or not there's a line.
            Group {
                if lift.trend.count > 1 { Sparkline(points: lift.trend) } else { Color.clear }
            }
            .frame(width: 64, height: 30)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(DataFormat.estimate(lift.now, unit)) \(unit.symbol)").font(.headline).monospacedDigit()
                if let change = lift.change {
                    DataFormat.change(change, span: "", unit: unit).font(.caption.weight(.medium))
                }
            }
            .frame(minWidth: 72, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(lift.name), \(DataFormat.estimate(lift.now, unit)) \(unit.name.lowercased()) estimated max"
                            + (lift.change.map { ". " + DataFormat.spokenChange($0, span: DataSummary.range.changeSpan, unit: unit) } ?? "")
                            + (recordKeys.contains(lift.key) ? ". New record" : ""))
    }
}
