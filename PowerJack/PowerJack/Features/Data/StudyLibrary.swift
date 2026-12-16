import Foundation

extension StudyHistory {
    func result(for id: TrainingStudy, options: StudyOptions = StudyOptions()) -> StudyResult {
        let history = configured(for: options, study: id)
        var result = history.makeResult(for: id)
        result.title = result.title ?? history.chartTitle(for: id)
        result.xRange = history.chartRange
        if let timeline = result.timeline, timeline.unit != .weekOfYear,
           [.weeklySets, .workouts].contains(id) {
            result.title = Self.grouped(result.title ?? StudyTitle(full: id.genericName, caption: id.genericName), timeline)
        }
        if history.range != id.defaultRange && !result.scope.contains(history.rangeLabel) {
            result.scope += " · " + history.rangeLabel
        }
        return result
    }

    /// A week groups by day and long ranges by month or quarter, and the title says so.
    private static func grouped(_ title: StudyTitle, _ timeline: StudyTimeline) -> StudyTitle {
        let word = timeline.adjective.capitalized
        func rename(_ text: String) -> String {
            text.hasPrefix("Weekly ") ? word + text.dropFirst("Weekly".count) : text + " · " + timeline.adjective
        }
        return StudyTitle(full: rename(title.full), caption: rename(title.caption))
    }

    private func makeResult(for id: TrainingStudy) -> StudyResult {
        if let focus = options.searchFocus, focus.byExercise == true, focus.describes(options),
           id == .weeklySets || id == .muscleVolume {
            return exerciseVolume(id, focus: focus)
        }
        return switch id {
        case .weeklySets: weeklySets(id)
        case .repRanges: repRanges(id)
        case .workouts: workoutsPerWeek(id)
        case .changes: repChanges(id)
        case .muscleVolume: muscleVolume(id)
        case .totalLifted: totalLifted(id)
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
}

extension StudyHistory {
    private func exerciseVolume(_ id: TrainingStudy, focus: StudySearchFocus) -> StudyResult {
        let sets = id == .weeklySets
        // Sets count the lifts that assist the muscle too, at their share. Reps count main-muscle lifts only.
        let matches = sessions.filter { session in
            includes(session.date) && session.date <= today
                && (sets ? session.sets(for: focus.muscles) > 0 : session.primary.map(focus.muscles.contains) == true)
        }
        let pie = liftPie(matches, title: sets ? "Total sets" : "Reps") { session in
            if sets { return session.sets(for: focus.muscles) }
            return session.timed ? 0 : Double(session.done.compactMap(\.reps).reduce(0, +))
        }
        let title = focus.name + (sets ? " sets per week by exercise" : " reps by exercise")
        var result = StudyResult(id: id, scope: rangeLabel, figure: pie.slices.isEmpty ? nil : .pies([pie], note: nil))
        result.title = StudyTitle(full: title, caption: title)
        result.groupsVolumeByExercise = true
        result.setVolumeWeeks = volumeWeeks
        result.subject = rangeLabel
        result.headline = sets ? "\((pie.total / volumeWeeks).studyNumber) sets/week" : "\(pie.totalText) reps"
        return result
    }

    private var volumeWeeks: Double { max(1, Double(days(span.start, span.end)) / 7) }

    /// Each muscle's working sets per week, averaged over the chosen dates, and the sets' split between
    /// muscles. A set counts whole for its lift's main muscle and in part for each muscle it assists.
    fileprivate func weeklySets(_ id: TrainingStudy) -> StudyResult {
        let parts = mainMuscleParts
        let muscles = parts.flatMap(\.muscles)
        let matches = sessions.filter {
            includes($0.date) && $0.date <= today && exerciseMatches($0) && $0.sets(for: muscles) > 0
        }
        let pie = musclePie("Total sets", .count, parts: parts, straightToLifts: true, matches,
                            credit: { $0.sets(for: $1) })
        // A history shorter than a week still counts as one week, so a first workout isn't multiplied up.
        let weeks = volumeWeeks
        let rows = DataSummary.setsByMuscle(matches).compactMap { muscle, sets -> SetVolumeRow? in
            guard let group = parts.first(where: { $0.muscles.contains(muscle) })?.name else { return nil }
            return SetVolumeRow(muscle: muscle, perWeek: sets / weeks, group: group)
        }
        .sorted { ($0.perWeek, $1.muscle.rawValue) > ($1.perWeek, $0.muscle.rawValue) }

        let filtered = !options.muscles.isEmpty || !options.exerciseKeys.isEmpty
        let name = filtered ? muscleLabel(Muscle.allCases, "") : "All muscles"
        var result = StudyResult(id: id, scope: "\(name) · \(rangeLabel)", figure: rows.isEmpty ? nil : .pies([pie], note: nil))
        result.setVolumeRows = rows
        result.setVolumeWeeks = weeks
        result.setVolumeLifts = Dictionary(uniqueKeysWithValues: parts.map { part in
            (part.name, liftPie(matches.filter { $0.sets(for: part.muscles) > 0 }) { $0.sets(for: part.muscles) })
        })
        result.summary = "\(pie.totalText) working sets, \((pie.total / weeks).studyNumber) a week."
        if filtered {
            if let top = rows.first {
                result.headline = "\(top.muscle.rawValue.capitalized) \(top.perWeek.studyNumber) a week"
            }
            result.subject = "Most sets · \(rangeLabel)"
        } else {
            if !rows.isEmpty {
                let perWeek = (pie.total / weeks).studyNumber
                result.headline = "\(perWeek) \(perWeek == "1" ? "set" : "sets") a week"
            }
            result.subject = "Average · \(rangeLabel)"
        }
        return result
    }

    /// Each muscle's reps: its share of all reps, its change from the span before, and its working sets
    /// split by rep range.
    fileprivate func repRanges(_ id: TrainingStudy) -> StudyResult {
        let chosen = chosenMuscles
        let ranges = RepRangeSplit.ranges
        let parts = mainMuscleParts
        let shown = repRangeRows(parts: parts, dots: true)
        var data: [StudyBar] = []
        for row in shown {
            for index in ranges.indices {
                data.append(StudyBar(label: row.name, value: 100 * row.split.fractions[index],
                                     group: ranges[index].name + " reps"))
            }
        }
        let rows = shown.map { row in
            [row.name, row.share.map(StudyPie.percent) ?? "", row.change.map(String.init) ?? ""]
                + row.split.counts.map(String.init)
        }
        let total = shown.reduce(0) { $0 + $1.reps }
        let comparing = comparisonWindows != nil
        var result = bars(id, "\(chosen.name) · \(rangeLabel)", "Share of sets (%)", "Muscle", data,
                          summary: "\(total.formatted()) reps"
                            + (comparing ? ", changes against \(range.before)." : "."),
                          detail: StudyTable(columns: ["Muscle", "Share", "Change"] + ranges.map(\.name), rows: rows))
        result.horizontalCategories = true
        if let top = shown.first, let share = top.share {
            result.headline = "\(top.name) \(StudyPie.percent(share)) of reps"
        }
        result.subject = "Most reps · \(rangeLabel)"
        result.repRangeRows = shown
        // A hold's reps are seconds, so holds stay out, the same as in the rows.
        let pie = mainMusclePie("All reps", .count, repRangeSessions(muscles: parts.flatMap(\.muscles))) {
            $0.done.compactMap(\.reps).reduce(0, +)
        }
        result.repsPie = pie.slices.isEmpty ? nil : pie
        return result
    }

    /// Workouts finished in each bucket.
    fileprivate func workoutsPerWeek(_ id: TrainingStudy) -> StudyResult {
        let timeline = weeklyTimeline()
        let trained = sessions.filter { includes($0.date) && $0.date <= today && !$0.done.isEmpty }
        let byBucket = Dictionary(grouping: trained) { timeline.bucket(containing: $0.date)?.label }
        let counts = timeline.buckets.map { Set((byBucket[$0.label] ?? []).map(\.workout)).count }
        let data = zip(timeline.buckets, counts).map { StudyBar(label: $0.label, value: Double($1)) }
        let total = counts.reduce(0, +)
        let average = Double(total) / Double(max(1, counts.count))
        let noun = timeline.noun.lowercased()
        var result = bars(id, "All workouts · \(rangeLabel)", timeline.noun, "Workouts", trained.isEmpty ? [] : data,
                          summary: "\(total) workouts, \(average.studyNumber) a \(noun) on average.",
                          detail: StudyTable(columns: [timeline.noun, "Workouts"],
                                             rows: zip(timeline.buckets, counts).map { [$0.label, String($1)] }.reversed()))
        result.timeline = timeline
        result.headline = "\(average.studyNumber) a \(noun)"
        result.subject = "All workouts · \(rangeLabel)"
        return result
    }

    /// Reps per lift in the chosen range against the equally long span before it.
    fileprivate func repChanges(_ id: TrainingStudy) -> StudyResult {
        guard let windows = comparisonWindows else { return StudyResult(id: id, scope: rangeLabel) }
        let chosen = chosenMuscles
        let grouped = Dictionary(
            // A hold's reps are seconds, so holds stay out of rep counts.
            grouping: sessions.filter {
                !$0.timed && $0.date >= windows.previous.start && $0.date < windows.current.end && exerciseMatches($0)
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
        let net = Int(data.reduce(0) { $0 + $1.value })
        var result = bars(
            id, "\(chosen.name) · \(rangeLabel) vs \(range.before)", "Change in reps", "Lift", Array(shown),
            summary: "Reps in \(range.phrase) minus reps in \(range.before). New and dropped lifts count.")
        result.horizontalCategories = true
        result.headline = "\(net >= 0 ? "+" : "")\(net.formatted()) reps"
        result.subject = "\(chosen.name) · \(rangeLabel)"
        return result
    }

    /// The muscle groups the chart splits into when no muscle or lift is chosen.
    static let muscleGroups: [(name: String, muscles: [Muscle])] = [
        ("Chest", [.chest]), ("Back", [.back]), ("Shoulders", [.shoulders]),
        ("Arms", [.biceps, .triceps, .forearms]), ("Core", [.abs, .obliques]), ("Legs", legs),
    ]

    /// Every main muscle on its own, with abs and obliques together as Core. A muscle's place is its pie color,
    /// so the eight that usually take the most work come first and get the eight most different colors.
    static let mainMuscles: [(name: String, muscles: [Muscle])] = [
        ("Chest", [.chest]), ("Shoulders", [.shoulders]), ("Back", [.back]), ("Biceps", [.biceps]),
        ("Triceps", [.triceps]), ("Hamstrings", [.hamstrings]), ("Glutes", [.glutes]), ("Quads", [.quads]),
        ("Adductors", [.adductors]), ("Core", [.abs, .obliques]), ("Calves", [.calves]), ("Forearms", [.forearms]),
    ]

    /// What a muscle donut splits into: each chosen muscle, or the muscle groups when nothing is chosen.
    var muscleParts: [(name: String, muscles: [Muscle])] {
        guard !options.muscles.isEmpty || !options.exerciseKeys.isEmpty else { return Self.muscleGroups }
        return Muscle.displayOrder.filter(muscles(Muscle.allCases).contains).map { ($0.rawValue.capitalized, [$0]) }
    }

    /// What Time spent, Total sets and Weight Moved split into: each chosen muscle, or every main muscle.
    var mainMuscleParts: [(name: String, muscles: [Muscle])] {
        options.muscles.isEmpty && options.exerciseKeys.isEmpty ? Self.mainMuscles : muscleParts
    }

    /// One total split between `mainMuscleParts`, each slice opening straight to its lifts.
    func mainMusclePie(_ title: String, _ measure: StudyPie.Measure, _ sessions: [StudySession],
                       value: (StudySession) -> Int) -> StudyPie {
        musclePie(title, measure, parts: mainMuscleParts, straightToLifts: true, sessions, value: value)
    }

    /// Weight × reps in `sessions`, split between muscles each set's lift works most. Nil when nothing had weight.
    func liftedByMuscle(_ sessions: [StudySession]) -> StudyPie? {
        let pie = mainMusclePie("By muscle", .weight(unit), sessions) { TotalLifted.tenths($0) }
        return pie.total > 0 ? pie : nil
    }

    func weightMovedSlice(for name: String, options: StudyOptions) -> OpenedSlice? {
        let scoped = configured(for: options, study: .totalLifted)
        let totals = scoped.liftedTotals()
        let breakdown = scoped.musclePie("By exercise", .weight(unit), parts: [(name, options.muscles)],
                                         straightToLifts: true, totals.sessions) { TotalLifted.tenths($0) }
        guard let slice = breakdown.slices.first else { return nil }
        // Historical exercise IDs can share a displayed name. Give each name one row and band.
        let exercises = Dictionary(grouping: slice.parts, by: \.name).map { name, slices in
            let value = slices.reduce(0) { $0 + $1.value }
            return StudyPie.Slice(name: name, value: value, text: breakdown.measure.exact(value))
        }.sorted { ($0.value, $0.name) > ($1.value, $1.name) }
        let pie = StudyPie(title: breakdown.title, slices: exercises.enumerated().map { index, exercise in
            var exercise = exercise
            exercise.color = index
            return exercise
        }, measure: breakdown.measure)
        let sessions = totals.sessions.filter { $0.primary.map(options.muscles.contains) == true }
        // A lift's slice is named after its first set, so group the same way.
        let sessionsByName = Dictionary(grouping: Dictionary(grouping: sessions, by: \.key).values) { $0[0].name }
        let trend = weightMovedTrend(pie, range: totals.range) { sessionsByName[$0.name, default: []].flatMap { $0 } }
        return OpenedSlice(name: name, pie: pie, weightTrend: trend)
    }

    /// The page a "By muscle" slice opens to: the muscle's lifts with their weight over time, as a search for it shows.
    /// Nil for "Other", which opens to its muscles.
    func weightMovedSlice(opening slice: StudyPie.Slice, options: StudyOptions) -> OpenedSlice? {
        let parts = configured(for: options, study: .totalLifted).mainMuscleParts
        guard let part = parts.first(where: { $0.name == slice.name }) else { return nil }
        var options = options
        options.muscles = part.muscles
        return weightMovedSlice(for: slice.name, options: options)
    }

    /// Weight Moved's "By muscle" pie piling up over the range, one band per drawn muscle.
    func liftedByMuscleTrend(_ pie: StudyPie, _ totals: LiftedTotals) -> WeightMovedTrend {
        let muscles = Dictionary(mainMuscleParts.map { ($0.name, $0.muscles) }) { first, _ in first }
        return weightMovedTrend(pie, range: totals.range) { slice in
            totals.sessions.filter { $0.primary.map(muscles[slice.name, default: []].contains) == true }
        }
    }

    /// Each drawn slice's weight added up over `range`, so the stack rises to the pie's total on the last date.
    /// The line starts at zero on the range's first day, and each later point is everything lifted before its bucket ends.
    /// `sessions` gives one slice's sets; "Other" gathers the slices it holds.
    func weightMovedTrend(_ pie: StudyPie, range: DateInterval,
                          sessions: (StudyPie.Slice) -> [StudySession]) -> WeightMovedTrend {
        let grain = StudyTimeline.unit(forWeekly: range, series: pie.drawn.count)
        let ends = StudyTimeline(range: range, unit: grain, calendar: calendar).buckets.map { min($0.interval.end, range.end) }
        let series = pie.drawn.map { slice in
            let leaves = slice.name == StudyPie.other ? slice.parts : [slice]
            let sets = leaves.flatMap(sessions)
            let values = ends.indices.map { index in
                // The last point takes every set, so the stack always ends on the total.
                let counted = index == ends.count - 1 ? sets : sets.filter { $0.date < ends[index] }
                return unit.value(fromTenthsPounds: counted.reduce(0) { $0 + TotalLifted.tenths($1) })
            }
            return WeightMovedTrend.Series(slice: slice, values: [0] + values)
        }
        return WeightMovedTrend(dates: [range.start] + ends, range: range, unit: unit, series: series)
    }

    /// Reps in the chosen dates, split between muscle groups, or between the chosen muscles.
    /// Each set counts once, for its lift's main muscle. Set Volume splits the sets.
    fileprivate func muscleVolume(_ id: TrainingStudy) -> StudyResult {
        let chosen = !options.muscles.isEmpty || !options.exerciseKeys.isEmpty
        let parts = muscleParts
        let matches = sessions.filter {
            includes($0.date) && $0.date <= today && exerciseMatches($0) && !$0.done.isEmpty
                && $0.primary.map { muscle in parts.contains { $0.muscles.contains(muscle) } } == true
        }
        // A hold's reps are seconds, so holds count as sets but not as reps.
        let reps = musclePie("Reps", .count, parts: parts, matches) { $0.timed ? 0 : $0.done.compactMap(\.reps).reduce(0, +) }

        let name = chosen ? muscleLabel(Muscle.allCases, "") : "All muscles"
        var result = StudyResult(id: id, scope: "\(name) · \(rangeLabel)", figure: reps.slices.isEmpty ? nil : .pies([reps], note: nil))
        result.summary = "\(reps.totalText) reps in \(matches.reduce(0) { $0 + $1.done.count }.formatted()) working sets."
        if let slice = reps.slices.first {
            result.headline = "\(slice.name) \(StudyPie.percent(reps.share(slice)))"
        }
        result.subject = "Most reps · \(rangeLabel)"
        return result
    }

    /// One total split between lifts, largest first, each lift with its own color, titled by the group it splits.
    func liftPie(_ sessions: [StudySession], title: String = "Total sets", value: (StudySession) -> Double) -> StudyPie {
        let lifts = Dictionary(grouping: sessions, by: \.key).values.compactMap { lift -> StudyPie.Slice? in
            let total = lift.reduce(0) { $0 + value($1) }
            return total > 0 ? StudyPie.Slice(name: lift[0].name, value: total, text: StudyPie.Measure.count.exact(total)) : nil
        }
        let sorted = lifts.sorted { ($0.value, $1.name) > ($1.value, $0.name) }
        return StudyPie(title: title, slices: sorted.enumerated().map { index, lift in
            var lift = lift
            lift.color = index
            return lift
        })
    }

    /// One total split between `parts`, each part split into its muscles and then its lifts, largest first.
    /// With `straightToLifts`, each part splits into its lifts alone, even a part that holds one lift.
    /// A part keeps its color in every donut. Each session's value goes to its lift's main muscle.
    func musclePie(_ title: String, _ measure: StudyPie.Measure, parts: [(name: String, muscles: [Muscle])],
                   straightToLifts: Bool = false,
                   _ sessions: [StudySession], value: (StudySession) -> Int) -> StudyPie {
        musclePie(title, measure, parts: parts, straightToLifts: straightToLifts, sessions, credit: { session, muscles in
            session.primary.map(muscles.contains) == true ? Double(value(session)) : 0
        })
    }

    /// The same split, where `credit` says how much of a session goes to the given muscles.
    func musclePie(_ title: String, _ measure: StudyPie.Measure, parts: [(name: String, muscles: [Muscle])],
                   straightToLifts: Bool = false, _ sessions: [StudySession],
                   credit: (StudySession, [Muscle]) -> Double) -> StudyPie {
        func slice(_ name: String, _ sessions: [StudySession], muscles: [Muscle], color: Int?, parts: [StudyPie.Slice],
                   skipsLoneSplit: Bool = true) -> StudyPie.Slice? {
            let total = sessions.reduce(0) { $0 + credit($1, muscles) }
            guard total > 0 else { return nil }
            // A split into one slice says nothing, so skip to the level under it: Chest goes straight to its lifts.
            return StudyPie.Slice(name: name, value: total, text: measure.exact(total), color: color,
                                  parts: skipsLoneSplit && parts.count == 1 ? parts[0].parts : parts)
        }
        func largestFirst(_ slices: [StudyPie.Slice]) -> [StudyPie.Slice] {
            slices.sorted { ($0.value, $1.name) > ($1.value, $0.name) }
        }
        func lifts(_ sessions: [StudySession], _ muscles: [Muscle]) -> [StudyPie.Slice] {
            let lifts = Dictionary(grouping: sessions, by: \.key).values.compactMap {
                slice($0[0].name, $0, muscles: muscles, color: nil, parts: [])
            }
            return largestFirst(lifts).enumerated().map { index, lift in
                var lift = lift
                lift.color = index
                return lift
            }
        }
        let slices = parts.enumerated().compactMap { index, part in
            let own = sessions.filter { credit($0, part.muscles) > 0 }
            if straightToLifts {
                return slice(part.name, own, muscles: part.muscles, color: index, parts: lifts(own, part.muscles),
                             skipsLoneSplit: false)
            }
            let split = part.muscles.count == 1 ? lifts(own, part.muscles) : part.muscles.enumerated().compactMap { index, muscle in
                let mine = own.filter { credit($0, [muscle]) > 0 }
                return slice(muscle.rawValue.capitalized, mine, muscles: [muscle], color: index, parts: lifts(mine, [muscle]))
            }
            return slice(part.name, own, muscles: part.muscles, color: index, parts: largestFirst(split))
        }
        return StudyPie(title: title, slices: largestFirst(slices), measure: measure)
    }
}
