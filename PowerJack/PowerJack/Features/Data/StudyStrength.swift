import Foundation

extension StudyHistory {
    /// The lifts with the most trained sessions in the chart's dates, most first.
    func mostTrainedLifts(where include: (StudySession) -> Bool) -> [String] {
        var counts: [String: (count: Int, last: Date)] = [:]
        for session in sessions where !session.done.isEmpty && includes(session.date) && include(session) {
            let entry = counts[session.key] ?? (0, .distantPast)
            counts[session.key] = (entry.count + 1, max(entry.last, session.date))
        }
        return counts.sorted { ($0.value.count, $0.value.last, $1.key) > ($1.value.count, $1.value.last, $0.key) }
            .map(\.key)
    }

    func strength(_ id: TrainingStudy) -> StudyResult {
        switch id {
        case .records: records(id)
        case .totalLifted: totalLifted(id)
        default: strengthTrend(id)
        }
    }

    /// Each lift's estimated max over time. A lift without weight shows its best set's reps instead,
    /// and a hold its longest set.
    private func strengthTrend(_ id: TrainingStudy) -> StudyResult {
        let charted: (StudySession) -> Bool = { !$0.usesBands && ($0.repsOnly || EstimatedMax.estimates($0)) }
        let keys: [String]
        if !options.exerciseKeys.isEmpty {
            keys = options.exerciseKeys
        } else if !options.muscles.isEmpty {
            keys = Array(mostTrainedLifts { charted($0) && $0.primary.map(options.muscles.contains) == true }.prefix(4))
        } else {
            keys = Array(mostTrainedLifts(where: charted).prefix(3))
        }
        var series: [StudySeries] = []
        var rows: [[String]] = []
        var weighted = 0
        for key in keys {
            let lift = sessions.filter { $0.key == key && includes($0.date) && charted($0) && !$0.done.isEmpty }
            guard let name = lift.last?.name else { continue }
            // One point a day, from that day's best set, so imported days count the same as workouts.
            let days = Dictionary(grouping: lift) { calendar.startOfDay(for: $0.date) }.values
            if lift.contains(where: { EstimatedMax.estimates($0) }) {
                weighted += 1
                var points: [StudyPoint] = []
                for sessions in days {
                    let sets = sessions.filter { EstimatedMax.estimates($0) }.flatMap { session in
                        session.done.compactMap { set in Self.oneRepMax(set).map { (session.date, set, $0) } }
                    }
                    guard let (date, set, best) = sets.max(by: { $0.2 < $1.2 }) else { continue }
                    points.append(StudyPoint(date.timeIntervalSince1970, weight(best)))
                    rows.append([day(date), name, set.load.map(loadText) ?? "—", set.reps.map(String.init) ?? "—",
                                 loadText(best)])
                }
                series.append(StudySeries(name: name, points: points.sorted { $0.x < $1.x }, exerciseKey: key))
            } else {
                let timed = lift.contains(where: \.timed)
                let points = days.compactMap { workout -> StudyPoint? in
                    guard let date = workout.first?.date, let best = workout.flatMap(\.done).compactMap(\.reps).max()
                    else { return nil }
                    rows.append([day(date), name, "—", HoldTime.repsText(best, timed: timed), "—"])
                    return StudyPoint(date.timeIntervalSince1970, Double(timed ? HoldTime.seconds(reps: best) : best))
                }.sorted { $0.x < $1.x }
                series.append(StudySeries(name: "\(name) · \(timed ? Self.longestHold : Self.bestSetReps)", points: points,
                                          exerciseKey: key, seconds: timed))
            }
        }
        let holds = series.filter(\.seconds).count
        let yLabel = weighted == series.count ? "Estimated 1RM (\(unit.symbol))"
            : holds == series.count ? "Longest hold"
            : weighted == 0 ? (holds == 0 ? "Best set reps" : "Best set reps or longest hold")
            : "Estimated 1RM (\(unit.symbol)) or reps"
        let names = series.map(\.name)
        var result = traces(
            id, names.isEmpty ? "Estimated 1RM" : shortNames(names), "Date", yLabel, series, dates: true,
            summary: "Each lift's estimated one-rep max from its best set each day.",
            detail: StudyTable(columns: ["Date", "Lift", "Load", "Reps", "Estimate"], rows: rows.sorted { $0[0] > $1[0] }))
        if case .traces(let eligible, _) = result.figure { result.figure = .liftPanels(eligible) }
        if let first = series.first, let last = first.points.last {
            let reps = first.name.hasSuffix(Self.bestSetReps)
            result.headline = first.seconds ? HoldTime.text(seconds: Int(last.y))
                : reps ? "\(Int(last.y)) reps" : "\(Int(last.y.rounded())) \(unit.symbol)"
            result.subject = "\(shortName(Self.liftName(first.name))) · "
                + (first.seconds ? Self.longestHold : reps ? "best set" : "est. 1RM")
        }
        return result
    }

    /// A set's one-rep max in tenths of a pound, by the same Epley formula the planner uses. Any set with weight
    /// and reps counts, however many reps or reps left, so every day with a weighted set gets a point.
    static func oneRepMax(_ set: StudySet) -> Int? {
        guard let load = set.load, let reps = set.reps,
              let pounds = LiftRules.oneRepMax(pounds: Double(load) / 10, reps: reps) else { return nil }
        return Int((pounds * 10).rounded())
    }

    private static let bestSetReps = "best set reps"
    private static let longestHold = "longest hold"

    /// A series' lift name, without what it charts.
    private static func liftName(_ series: String) -> String {
        series.replacingOccurrences(of: " · \(bestSetReps)", with: "").replacingOccurrences(of: " · \(longestHold)", with: "")
    }

    /// The heaviest load at each rep count for one lift.
    private func records(_ id: TrainingStudy) -> StudyResult {
        let fallback = mostTrainedLifts { EstimatedMax.estimates($0) }.first ?? StudyHistory.squat
        let lift = focusedLift(fallback).filter { EstimatedMax.estimates($0) }
        let name = focusName(fallback, exerciseName(for: fallback))
        let byReps = Dictionary(
            grouping: lift.flatMap { s in
                s.done.compactMap { set -> (reps: Int, load: Int, date: Date)? in
                    guard let reps = set.reps, let load = set.load, load > 0 else { return nil }
                    return (reps, load, s.date)
                }
            }, by: \.reps)
        let reps = byReps.keys.sorted().filter { $0 <= 20 }
        var rows: [[String]] = []
        var data: [StudyBar] = []
        for count in reps {
            guard let logged = byReps[count], let best = logged.map(\.load).max(),
                  let first = logged.filter({ $0.load == best }).map(\.date).min() else { continue }
            rows.append(["\(count)", loadText(best), day(first)])
            data.append(StudyBar(label: String(count), value: weight(best)))
        }
        var result = bars(id, "\(name) · heaviest set for each rep count", "Reps", "Best load (\(unit.symbol))", data,
                          summary: "The heaviest weight you've lifted for each exact number of reps.",
                          detail: StudyTable(columns: ["Reps", "Best load", "First lifted"], rows: rows))
        if let heaviest = reps.compactMap({ byReps[$0]?.map(\.load).max() }).max() {
            result.headline = loadText(heaviest)
            result.subject = "\(shortName(name)) · heaviest set"
        }
        return result
    }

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
    private func totalLifted(_ id: TrainingStudy) -> StudyResult {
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

    private func shortNames(_ names: [String]) -> String {
        let short = names.map { shortName(Self.liftName($0)) }
        return short.count <= 2 ? short.joined(separator: " and ") : short.prefix(2).joined(separator: ", ") + " +\(short.count - 2)"
    }
}
