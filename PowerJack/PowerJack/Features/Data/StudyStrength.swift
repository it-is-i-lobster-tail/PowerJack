import Foundation

extension StudyHistory {
    /// What the Weight Moved chart counts for the chosen lifts, muscles and dates.
    struct LiftedTotals {
        let range: DateInterval
        /// Counted sessions in the range.
        let sessions: [StudySession]
        let total: Int
        /// Against the equally long span just before, in percent.
        let change: Int?
        let subject: String
        let span: String
        var topLifts: [(name: String, tenths: Int, share: Double)] { TotalLifted.topLifts(sessions) }
    }

    /// The totals over the chart's range.
    func liftedTotals() -> LiftedTotals {
        let (muscles, muscleName, _) = chosenMuscles
        let counted = sessions.filter {
            $0.date <= today && exerciseMatches($0) && $0.primary.map(muscles.contains) == true && EstimatedMax.estimates($0)
        }
        let range = span
        let inRange = counted.filter { $0.date >= range.start && $0.date < range.end }
        let total = TotalLifted.tenths(inRange, from: range.start, to: range.end)
        let previousStart = range.start.addingTimeInterval(-range.duration)
        let previous = TotalLifted.tenths(counted, from: previousStart, to: range.start)
        // A change only means something when the history covers all of the span before.
        let covered = previousStart >= calendar.startOfDay(for: firstDate)
        let subject = !options.exerciseKeys.isEmpty
            ? options.exerciseKeys.map { shortName(exerciseName(for: $0)) }.formatted(.list(type: .and))
            : options.muscles.isEmpty ? "All lifts" : muscleName
        return LiftedTotals(range: range, sessions: inRange, total: total,
                            change: covered ? TotalLifted.percentChange(total, from: previous) : nil, subject: subject,
                            span: rangeLabel)
    }

    /// Weight × reps over every counted working set, by month for YTD, otherwise by the weekly charts' buckets.
    func totalLifted(_ id: TrainingStudy) -> StudyResult {
        let totals = liftedTotals()
        let grain: Calendar.Component = self.range == .yearToDate ? .month : StudyTimeline.unit(forWeekly: selectedRange ?? totals.range)
        let timeline = StudyTimeline(range: totals.range, unit: grain, calendar: calendar)
        let byBucket = Dictionary(grouping: totals.sessions) { timeline.bucket(containing: $0.date)?.label }
        let data = timeline.buckets.map { bucket in
            StudyBar(label: bucket.label,
                     value: unit.value(fromTenthsPounds: (byBucket[bucket.label] ?? []).reduce(0) { $0 + TotalLifted.tenths($1) }))
        }
        var summary = "\(TotalLifted.exact(totals.total, unit)) \(totals.span)"
        if let change = totals.change { summary += ", \(change >= 0 ? "up" : "down") \(abs(change))% on the span before" }
        var result = bars(id, "\(totals.subject) · \(totals.span)", timeline.noun, "Weight moved (\(unit.symbol))",
                          totals.total > 0 ? data : [], summary: summary + ".",
                          detail: StudyTable(columns: ["Lift", "Weight moved", "Share"],
                                             rows: totals.topLifts.map {
                                                 [$0.name, TotalLifted.exact($0.tenths, unit),
                                                  $0.share.formatted(.percent.precision(.fractionLength(0)))]
                                             }))
        result.timeline = timeline
        result.headline = TotalLifted.compact(totals.total, unit)
        result.subject = "\(totals.subject) · \(totals.span)"
        return result
    }

    /// "Back Squat" from "Barbell Back Squat".
    func shortName(_ name: String) -> String {
        let equipment = ["barbell", "dumbbell", "machine", "cable", "kettlebell", "bodyweight"]
        let words = name.components(separatedBy: " (")[0].split(whereSeparator: \.isWhitespace)
        if words.count > 1, let first = words.first, equipment.contains(first.lowercased()) {
            return words.dropFirst().joined(separator: " ")
        }
        return words.joined(separator: " ")
    }
}
