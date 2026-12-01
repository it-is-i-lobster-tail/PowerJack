import Foundation

extension StudyHistory {
    func result(for id: TrainingStudy, options: StudyOptions = StudyOptions()) -> StudyResult {
        let history = configured(for: options)
        var result = history.makeResult(for: id)
        result.title = history.chartTitle(for: id)
        result.xRange = history.chartRange
        if let timeline = result.timeline, timeline.unit == .month || timeline.unit == .quarter,
           [.weeklySets, .workouts].contains(id) {
            result.title = Self.grouped(result.title ?? StudyTitle(full: id.genericName, caption: id.genericName), timeline)
        }
        if !history.originalPeriod && !result.scope.contains(history.rangeLabel) {
            result.scope += " · " + history.rangeLabel
        }
        return result
    }

    /// Long ranges group by month or quarter, and the title says so.
    private static func grouped(_ title: StudyTitle, _ timeline: StudyTimeline) -> StudyTitle {
        let word = timeline.adjective.capitalized
        func rename(_ text: String) -> String {
            text.hasPrefix("Weekly ") ? word + text.dropFirst("Weekly".count) : text + " · " + timeline.adjective
        }
        return StudyTitle(full: rename(title.full), caption: rename(title.caption))
    }

    private func makeResult(for id: TrainingStudy) -> StudyResult {
        switch id {
        case .weeklySets: weeklySets(id)
        case .repRanges: repRanges(id)
        case .workouts: workoutsPerWeek(id)
        case .changes: repChanges(id)
        case .muscleVolume: muscleVolume(id)
        case .strength, .records, .totalLifted: strength(id)
        case .bands: bandProgress(id)
        }
    }

    func table(_ id: TrainingStudy, _ scope: String, _ columns: [String], _ rows: [[String]], _ summary: String = "")
        -> StudyResult
    {
        let data = StudyTable(columns: columns, rows: rows)
        return StudyResult(id: id, scope: scope, figure: rows.isEmpty ? nil : .table(data), summary: summary)
    }

    func bars(
        _ id: TrainingStudy, _ scope: String, _ x: String, _ y: String, _ data: [StudyBar],
        summary: String = "", detail: StudyTable? = nil
    ) -> StudyResult {
        StudyResult(
            id: id, scope: scope, figure: data.isEmpty ? nil : .bars(data),
            xLabel: x, yLabel: y, summary: summary, detail: detail)
    }

    func traces(
        _ id: TrainingStudy, _ scope: String, _ x: String, _ y: String, _ series: [StudySeries],
        dates: Bool = false, summary: String = "", detail: StudyTable? = nil
    ) -> StudyResult {
        let visible = series.filter { !$0.points.isEmpty }
        return StudyResult(
            id: id, scope: scope, figure: visible.isEmpty ? nil : .traces(visible, dates: dates),
            xLabel: x, yLabel: y, summary: summary, detail: detail)
    }

    func estimatePoints(_ slots: [StudySession]) -> [StudyPoint] {
        Dictionary(grouping: slots, by: \.workout).values.compactMap { appearances in
            guard let date = appearances.first?.date,
                let best = ProgramExerciseHistory.MaxEstimate.best(in: appearances.compactMap(\.best))
            else { return nil }
            return StudyPoint(date.timeIntervalSince1970, weight(best.tenthsPounds))
        }.sorted { $0.x < $1.x }
    }

    /// The muscles chosen, or every muscle; how the chart names them; and whether each gets its own color.
    var chosenMuscles: (muscles: [Muscle], name: String, each: Bool) {
        let muscles = self.muscles(Muscle.allCases)
        let chosen = !options.muscles.isEmpty || !options.exerciseKeys.isEmpty
        return (muscles, chosen ? muscleLabel(Muscle.allCases, "") : "All muscles", chosen && muscles.count > 1)
    }

    /// Within the chosen dates, or the last `days` days when none are chosen.
    func recentOrChosen(_ date: Date, days: Int) -> Bool {
        originalPeriod ? date <= today && self.days(date, today) < days : includes(date)
    }
}

extension StudyHistory {
    /// Completed working sets each week, each counted once for its lift's main muscle.
    fileprivate func weeklySets(_ id: TrainingStudy) -> StudyResult {
        let (muscles, name, each) = chosenMuscles
        let timeline = weeklyTimeline(series: each ? muscles.count : 1)
        let matching = sessions.filter {
            includes($0.date) && $0.date <= today && exerciseMatches($0) && !$0.done.isEmpty
                && $0.primary.map(muscles.contains) == true
        }
        let byBucket = Dictionary(grouping: matching) { timeline.bucket(containing: $0.date)?.label }
        var data: [StudyBar] = []
        var rows: [[String]] = []
        for bucket in timeline.buckets {
            let week = byBucket[bucket.label] ?? []
            let groups: [(String, [StudySession])] = each
                ? muscles.map { muscle in (muscle.rawValue.capitalized, week.filter { $0.primary == muscle }) }
                : [("", week)]
            for (group, sessions) in groups {
                data.append(StudyBar(label: bucket.label, value: Double(sessions.flatMap(\.done).count), group: group))
            }
            rows.append([bucket.label, String(week.flatMap(\.done).count)])
        }
        let total = matching.flatMap(\.done).count
        let average = Double(total) / Double(max(1, timeline.buckets.count))
        let noun = timeline.noun.lowercased()
        var result = bars(id, "\(name) · \(weeksLabel)", timeline.noun, "Working sets", matching.isEmpty ? [] : data,
                          summary: "\(total) working sets, \(average.studyNumber) a \(noun) on average.",
                          detail: StudyTable(columns: [timeline.noun, "Working sets"], rows: rows.reversed()))
        result.timeline = timeline
        result.headline = "\(average.studyNumber) a \(noun)"
        result.subject = "\(name) · \(weeksLabel)"
        return result
    }

    /// Each muscle's working sets split by rep range, as shares.
    fileprivate func repRanges(_ id: TrainingStudy) -> StudyResult {
        let chosen = chosenMuscles
        let ranges: [(name: String, reps: ClosedRange<Int>)] = [("1–5", 1...5), ("6–10", 6...10), ("11–15", 11...15),
                                                                 ("16+", 16...Int.max)]
        let matching = sessions.filter {
            recentOrChosen($0.date, days: 91) && exerciseMatches($0) && !$0.done.isEmpty
                && $0.primary.map(chosen.muscles.contains) == true
        }
        let byMuscle = Dictionary(grouping: matching) { $0.primary ?? .chest }
        func sets(_ muscle: Muscle) -> Int { byMuscle[muscle]?.flatMap(\.done).count ?? 0 }
        // Without a choice, the six muscles with the most sets.
        let ranked = byMuscle.keys.sorted { (sets($0), $1.rawValue) > (sets($1), $0.rawValue) }
        let shown = options.muscles.isEmpty && options.exerciseKeys.isEmpty ? Array(ranked.prefix(6)) : ranked
        var data: [StudyBar] = []
        var rows: [[String]] = []
        var totals = Array(repeating: 0, count: ranges.count)
        for muscle in shown {
            let reps = (byMuscle[muscle] ?? []).flatMap(\.done).compactMap(\.reps)
            guard !reps.isEmpty else { continue }
            let counts = ranges.map { range in reps.filter(range.reps.contains).count }
            for (index, count) in counts.enumerated() {
                totals[index] += count
                data.append(StudyBar(label: muscle.rawValue.capitalized, value: 100 * Double(count) / Double(reps.count),
                                     group: ranges[index].name + " reps"))
            }
            rows.append([muscle.rawValue.capitalized] + counts.map(String.init))
        }
        let all = max(1, totals.reduce(0, +))
        let top = totals.indices.max { totals[$0] < totals[$1] } ?? 0
        let span = originalPeriod ? "last 3 months" : rangeLabel
        var result = bars(id, "\(chosen.name) · \(span)", "Share of sets (%)", "Muscle", data,
                          summary: zip(ranges, totals).map { "\($0.name) reps: \($1) sets" }.joined(separator: " · "),
                          detail: StudyTable(columns: ["Muscle"] + ranges.map(\.name), rows: rows))
        result.horizontalCategories = true
        result.headline = "\(100 * totals[top] / all)% \(ranges[top].name) reps"
        result.subject = "\(chosen.name) · \(span)"
        return result
    }

    /// Workouts finished each week.
    fileprivate func workoutsPerWeek(_ id: TrainingStudy) -> StudyResult {
        let timeline = weeklyTimeline()
        let trained = sessions.filter { includes($0.date) && $0.date <= today && !$0.done.isEmpty }
        let byBucket = Dictionary(grouping: trained) { timeline.bucket(containing: $0.date)?.label }
        let counts = timeline.buckets.map { Set((byBucket[$0.label] ?? []).map(\.workout)).count }
        let data = zip(timeline.buckets, counts).map { StudyBar(label: $0.label, value: Double($1)) }
        let total = counts.reduce(0, +)
        let average = Double(total) / Double(max(1, counts.count))
        let noun = timeline.noun.lowercased()
        var result = bars(id, "All workouts · \(weeksLabel)", timeline.noun, "Workouts", trained.isEmpty ? [] : data,
                          summary: "\(total) workouts, \(average.studyNumber) a \(noun) on average.",
                          detail: StudyTable(columns: [timeline.noun, "Workouts"],
                                             rows: zip(timeline.buckets, counts).map { [$0.label, String($1)] }.reversed()))
        result.timeline = timeline
        result.headline = "\(average.studyNumber) a \(noun)"
        result.subject = "All workouts · \(weeksLabel)"
        return result
    }

    /// Reps per lift in the chosen period against the equally long period before it.
    fileprivate func repChanges(_ id: TrainingStudy) -> StudyResult {
        let windows = comparisonWindows
        guard windows.current.duration > 0 else { return StudyResult(id: id, scope: rangeLabel) }
        let chosen = chosenMuscles
        let grouped = Dictionary(
            grouping: sessions.filter {
                $0.date >= windows.previous.start && $0.date < windows.current.end && exerciseMatches($0)
                    && $0.primary.map(chosen.muscles.contains) == true && !$0.done.isEmpty
            }, by: \.name)
        var data: [StudyBar] = []
        for (name, group) in grouped {
            var delta = 0
            for session in group {
                let reps = session.done.compactMap(\.reps).reduce(0, +)
                delta += session.date >= windows.current.start ? reps : -reps
            }
            data.append(StudyBar(label: name, value: Double(delta)))
        }
        // The lifts that moved most, largest gain first.
        let limit = options.exerciseKeys.isEmpty ? 10 : data.count
        let shown = data.sorted { (abs($0.value), $1.label) > (abs($1.value), $0.label) }.prefix(limit)
            .sorted { $0.value == $1.value ? $0.label < $1.label : $0.value > $1.value }
        let length = days(windows.current.start, windows.current.end)
        let net = Int(data.reduce(0) { $0 + $1.value })
        var result = bars(
            id, "\(chosen.name) · last \(length) days vs the \(length) before", "Change in reps", "Lift", Array(shown),
            summary: "Reps in the last \(length) days minus reps in the \(length) days before. New and dropped lifts count.")
        result.horizontalCategories = true
        result.headline = "\(net >= 0 ? "+" : "")\(net.formatted()) reps"
        result.subject = "\(chosen.name) · last \(length) days"
        return result
    }

    /// The muscle groups the chart splits into when no muscle or lift is chosen.
    static let muscleGroups: [(name: String, muscles: [Muscle])] = [
        ("Chest", [.chest]), ("Back", [.back]), ("Shoulders", [.shoulders]),
        ("Arms", [.biceps, .triceps, .forearms]), ("Core", [.abs, .obliques]), ("Legs", legs),
    ]

    static let noWeightNote = "No weight logged in these dates, so there's no weight lifted chart."

    /// Reps, working sets and weight lifted in the chosen dates, each split between muscle groups,
    /// or between the chosen muscles. Each set counts once, for its lift's main muscle.
    fileprivate func muscleVolume(_ id: TrainingStudy) -> StudyResult {
        let chosen = !options.muscles.isEmpty || !options.exerciseKeys.isEmpty
        let parts: [(name: String, muscles: [Muscle])] = chosen
            ? Muscle.displayOrder.filter(muscles(Muscle.allCases).contains).map { ($0.rawValue.capitalized, [$0]) }
            : Self.muscleGroups
        let matches = sessions.filter {
            inYear($0.date) && exerciseMatches($0) && !$0.done.isEmpty
                && $0.primary.map { muscle in parts.contains { $0.muscles.contains(muscle) } } == true
        }
        var reps: [Int] = []
        var sets: [Int] = []
        var tenths: [Int] = []
        for part in parts {
            let own = matches.filter { $0.primary.map(part.muscles.contains) == true }
            reps.append(own.flatMap(\.done).compactMap(\.reps).reduce(0, +))
            sets.append(own.flatMap(\.done).count)
            tenths.append(own.reduce(0) { $0 + TotalLifted.tenths($1) })
        }
        func pie(_ title: String, _ values: [Int], total: String, text: (Int) -> String) -> StudyPie {
            let slices = parts.indices.filter { values[$0] > 0 }
                .map { StudyPie.Slice(name: parts[$0].name, value: Double(values[$0]), text: text(values[$0]), color: $0) }
                .sorted { ($0.value, $1.name) > ($1.value, $0.name) }
            return StudyPie(title: title, slices: slices, totalText: total)
        }
        let lifted = tenths.reduce(0, +)
        var pies = [pie("Reps", reps, total: reps.reduce(0, +).formatted()) { $0.formatted() },
                    pie("Sets", sets, total: sets.reduce(0, +).formatted()) { $0.formatted() }]
        if lifted > 0 {
            pies.append(pie("Weight lifted", tenths, total: TotalLifted.compact(lifted, unit)) { TotalLifted.exact($0, unit) })
        }

        let name = chosen ? muscleLabel(Muscle.allCases, "") : "All muscles"
        let span = originalPeriod ? "this year" : rangeLabel
        let note = lifted > 0 ? nil : Self.noWeightNote
        var result = StudyResult(id: id, scope: "\(name) · \(span)", figure: matches.isEmpty ? nil : .pies(pies, note: note))
        let totalReps = reps.reduce(0, +)
        let totalSets = sets.reduce(0, +)
        result.summary = "\(totalReps.formatted()) reps in \(totalSets.formatted()) working sets"
            + (lifted > 0 ? ", \(TotalLifted.exact(lifted, unit)) lifted." : ".")
        if let top = pies.first, let slice = top.slices.first {
            result.headline = "\(slice.name) \(StudyPie.percent(top.share(slice)))"
        }
        result.subject = "Most reps · \(span)"
        return result
    }
}
