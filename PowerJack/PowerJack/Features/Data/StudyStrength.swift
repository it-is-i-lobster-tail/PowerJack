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
        let charted = Self.chartsStrength
        let chosen: [String]
        if !options.exerciseKeys.isEmpty {
            chosen = options.exerciseKeys
        } else if !options.muscles.isEmpty {
            chosen = Array(mostTrainedLifts { charted($0) && $0.primary.map(options.muscles.contains) == true }.prefix(4))
        } else {
            chosen = Array(mostTrainedLifts(where: charted).prefix(3))
        }
        let keys = Self.ordered(chosen, by: liftRank)
        var series: [StudySeries] = []
        var rows: [[String]] = []
        var weighted = 0
        for key in keys {
            // All of the lift's history, so the all-time best and the trend's first weeks see days before the range.
            let history = sessions.filter { $0.key == key && charted($0) && !$0.done.isEmpty }
            guard let name = history.last?.name, history.contains(where: { includes($0.date) }) else { continue }
            let byDay = Dictionary(grouping: history) { calendar.startOfDay(for: $0.date) }
            if history.contains(where: { EstimatedMax.estimates($0) }) {
                weighted += 1
                // Each day's best set, as a one-rep max in tenths of a pound.
                var days: [(date: Date, set: StudySet, tenths: Int)] = []
                for (_, sessions) in byDay {
                    let sets = sessions.filter { EstimatedMax.estimates($0) }.flatMap { session in
                        session.done.compactMap { set in Self.oneRepMax(set).map { (session.date, set, $0) } }
                    }
                    // A real single wins a tie, so a lifted max shows as lifted.
                    guard let best = sets.max(by: { ($0.2, $0.1.reps == 1 ? 1 : 0) < ($1.2, $1.1.reps == 1 ? 1 : 0) })
                    else { continue }
                    days.append(best)
                }
                days.sort { $0.date < $1.date }
                for entry in days where includes(entry.date) {
                    rows.append([day(entry.date), name, entry.set.load.map(loadText) ?? "—",
                                 entry.set.reps.map(String.init) ?? "—", loadText(entry.tenths)])
                }
                var trace = StudySeries(name: name, points: trend(days.map { ($0.date, weight($0.tenths)) }),
                                        exerciseKey: key)
                if let top = days.max(by: { ($0.tenths, $0.set.reps == 1 ? 1 : 0) < ($1.tenths, $1.set.reps == 1 ? 1 : 0) }) {
                    let lifted = top.set.reps == 1
                    let set = top.set.load.map { "\(unit.format(tenthsPounds: $0)) × \(top.set.reps ?? 0) · " } ?? ""
                    trace.best = StudyBest(
                        lift: name, value: "\(Int(weight(top.tenths).rounded())) \(unit.symbol)",
                        label: lifted ? "Best 1RM, lifted \(longDay(top.date))" : "Best est. 1RM · \(set)\(longDay(top.date))",
                        change: change(trace.points) { "\(Int($0.rounded())) \(unit.symbol)" })
                }
                series.append(trace)
            } else {
                let timed = history.contains(where: \.timed)
                let days = byDay.values.compactMap { sessions -> (date: Date, reps: Int)? in
                    guard let date = sessions.first?.date, let best = sessions.flatMap(\.done).compactMap(\.reps).max()
                    else { return nil }
                    return (date, best)
                }.sorted { $0.date < $1.date }
                for entry in days where includes(entry.date) {
                    rows.append([day(entry.date), name, "—", HoldTime.repsText(entry.reps, timed: timed), "—"])
                }
                let value = { (reps: Int) in Double(timed ? HoldTime.seconds(reps: reps) : reps) }
                let text = { (value: Double) in timed ? HoldTime.text(seconds: Int(value)) : "\(Int(value)) reps" }
                var trace = StudySeries(name: "\(name) · \(timed ? Self.longestHold : Self.bestSetReps)",
                                        points: trend(days.map { ($0.date, value($0.reps)) }), exerciseKey: key,
                                        seconds: timed)
                if let top = days.max(by: { $0.reps < $1.reps }) {
                    trace.best = StudyBest(lift: name, value: text(value(top.reps)),
                                           label: "\(timed ? "Longest hold" : "Best set") · \(longDay(top.date))",
                                           change: change(trace.points) { (timed ? HoldTime.text(seconds: Int($0)) : "\(Int($0)) reps") })
                }
                series.append(trace)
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
            summary: "Each lift's best estimated one-rep max over the 4 weeks before each week.",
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

    /// Sessions the Estimated 1RM chart can draw: an estimate, or reps for a lift without weight.
    static let chartsStrength: (StudySession) -> Bool = { !$0.usesBands && ($0.repsOnly || EstimatedMax.estimates($0)) }

    /// The lifts looked at most first. Ties keep their order, so a page with no looks yet stays as chosen.
    static func ordered(_ keys: [String], by rank: [String: Double]) -> [String] {
        keys.enumerated().sorted { a, b in
            let (x, y) = (rank[a.element] ?? 0, rank[b.element] ?? 0)
            return x != y ? x > y : a.offset < b.offset
        }.map(\.element)
    }

    /// Every lift the Estimated 1RM chart can draw, most-trained first, with its name.
    func strengthChoices() -> [(key: String, name: String)] {
        configured(for: StudyOptions(range: .all), study: .strength)
            .mostTrainedLifts(where: Self.chartsStrength)
            .map { ($0, exerciseName(for: $0)) }
    }

    /// A set's one-rep max in tenths of a pound. A single is the max itself; more reps use the same Epley formula
    /// the planner uses. Any set with weight and reps counts, so every day with a weighted set has a best.
    static func oneRepMax(_ set: StudySet) -> Int? {
        guard let load = set.load, load > 0, let reps = set.reps, reps > 0 else { return nil }
        if reps == 1 { return load }
        guard let pounds = LiftRules.oneRepMax(pounds: Double(load) / 10, reps: reps) else { return nil }
        return Int((pounds * 10).rounded())
    }

    private func longDay(_ date: Date) -> String { date.formatted(.dateTime.month(.abbreviated).day().year()) }

    /// Weeks the trend looks back over, so a light day or deload week doesn't read as a drop.
    static let trendWeeks = 4

    /// One point a week, at the week's start: the best day in the `trendWeeks` weeks up to the week's end.
    /// Only weeks in the chart's range are kept.
    func trend(_ days: [(date: Date, value: Double)]) -> [StudyPoint] {
        guard let first = days.first?.date else { return [] }
        var points: [StudyPoint] = []
        var start = week(first)
        while start <= today {
            let end = offset(start, days: 7)
            let from = offset(end, days: -7 * Self.trendWeeks)
            if includes(start) || includes(offset(end, days: -1)),
               let best = days.filter({ $0.date >= from && $0.date < end }).map(\.value).max() {
                // Never before the range or the lift's first day, so the axis stays inside both.
                points.append(StudyPoint(max(start, selectedRange?.start ?? calendar.startOfDay(for: first)).timeIntervalSince1970,
                                         best))
            }
            start = end
        }
        return points
    }

    /// How much the trend rose or fell across the range, such as "+12 lb · Last 3 months".
    private func change(_ points: [StudyPoint], _ text: (Double) -> String) -> StudyBest.Change? {
        guard let first = points.first, let last = points.last, points.count > 1 else { return nil }
        let delta = last.y - first.y
        let shown = text(abs(delta))
        let amount = shown.hasPrefix("0 ") || shown == "0:00" ? "No change" : (delta > 0 ? "+" : "−") + shown
        return StudyBest.Change(text: "\(amount) · \(rangeLabel)", delta: shown.hasPrefix("0 ") ? 0 : delta)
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
        return short.count <= 2 ? short.joined(separator: " and ") : "\(short.count) exercises"
    }
}
