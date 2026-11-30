import Foundation

/// A chart's name, in title case.
struct StudyTitle: Equatable {
    let full: String
    let caption: String

    init(full: String, caption: String) {
        self.full = full.chartTitleCased
        self.caption = caption.chartTitleCased
    }
}

extension String {
    private static let smallWords: Set<String> = [
        "a", "an", "and", "as", "at", "by", "for", "from", "in", "of", "on", "or", "per", "the", "to", "vs",
        "with", "across", "after", "between", "versus",
    ]
    private static let units: Set<String> = ["lb", "lbs", "kg", "min"]

    /// Chart names in title case: every word starts with a capital except small words such as "of" and
    /// "the" after the first word. Numbers, units and words with capitals inside, such as "1RM", stay as written.
    var chartTitleCased: String {
        var result = ""
        var word = ""
        var isFirst = true
        func flush() {
            guard !word.isEmpty else { return }
            let lower = word.lowercased()
            let keeps = word.contains(where: \.isNumber) || Self.units.contains(lower)
                || word.dropFirst().contains(where: \.isUppercase) || (!isFirst && Self.smallWords.contains(lower))
            result += keeps ? word : word.prefix(1).uppercased() + word.dropFirst()
            word = ""
            isFirst = false
        }
        for character in self {
            if character.isLetter || character.isNumber || character == "'" || character == "’" {
                word.append(character)
            } else {
                flush()
                result.append(character)
            }
        }
        flush()
        return result
    }
}

extension StudyHistory {
    /// One name for the query, shared by the gallery, draft preview, detail and full-screen chart.
    func chartTitle(for id: TrainingStudy) -> StudyTitle? {
        let exerciseNames = options.exerciseKeys.map(exerciseName(for:))
        let muscles = options.muscles.map(\.rawValue)
        let parameters = id.parameters.compactMap { key, _ -> (StudyParameter, Int)? in
            guard let value = options.parameters[key],
                originalPeriod || (key != .weeks && key != .comparisonDays)
            else { return nil }
            return (key, value)
        }
        let dates: (full: String, short: String)?
        switch options.period {
        case .original: dates = nil
        case .all: dates = ("All history", "All history")
        case .year(let year): dates = (String(year), String(year))
        case .range, .recent: dates = (rangeLabel, rangeLabel)
        case .day:
            dates = (rangeLabel, selectedRange?.start.formatted(.dateTime.month(.abbreviated).day().year()) ?? rangeLabel)
        case .month(let year, _):
            if let date = selectedRange?.start {
                let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
                dates = (date.formatted(style.month(.wide).year()), date.formatted(style.month(.abbreviated).year()))
            } else { dates = (String(year), String(year)) }
        }
        guard dates != nil || !exerciseNames.isEmpty || !muscles.isEmpty || options.secondExercise != nil
            || !parameters.isEmpty else { return nil }

        let metric = id.titleMetric(period: options.period)
        var subjects: [String] = []
        var shortSubjects: [String] = []
        if let focus = options.searchFocus, focus.describes(options) {
            subjects = [focus.name]
            shortSubjects = subjects
        } else {
            if !exerciseNames.isEmpty {
                subjects.append(exerciseNames.formatted(.list(type: .and)))
                shortSubjects.append(shortList(exerciseNames))
            }
            if !muscles.isEmpty {
                subjects.append(muscles.formatted(.list(type: .and)))
                shortSubjects.append(shortList(muscles))
            }
            if subjects.isEmpty && !metric.subject.isEmpty {
                subjects = [metric.subject]
                shortSubjects = [metric.subject]
            }
        }

        let focus = subjects.joined(separator: " · ")
        var headline = metric.full
        if !focus.isEmpty { headline += " for " + focus }
        if !parameters.isEmpty {
            headline += " · " + parameters.map { titleParameter($0.0, value: $0.1, study: id) }.joined(separator: ", ")
        }
        if let dates {
            headline += " · " + dates.full
        }
        if options.showsFullSearchTitle == true {
            return StudyTitle(full: headline, caption: headline)
        }
        if headline.split(whereSeparator: \.isWhitespace).count <= 6 { return StudyTitle(full: headline, caption: headline) }

        // Reserve room for the metric and the actual date before fitting a long exercise or muscle list.
        var compactMetric = metric.short
        if let (key, value) = parameters.first {
            switch key {
            case .reps: compactMetric = "\(value)-rep " + compactMetric
            case .load: compactMetric += " " + loadText(value).replacingOccurrences(of: " ", with: "")
            case .sets: compactMetric = "\(value)-set " + compactMetric
            case .goalReps: compactMetric = "\(value.formatted())-rep goal"
            case .sessions: compactMetric = "\(value)-session " + compactMetric
            case .gapDays, .comparisonDays: compactMetric = "\(value)-day " + compactMetric
            case .minutes: compactMetric = "\(value)-minute " + compactMetric
            case .lookback: compactMetric = "\(value)-session " + compactMetric
            case .weeks: compactMetric = "\(value)-week " + compactMetric
            }
        }
        let shortDate = dates?.short ?? ""
        let reserved = (compactMetric + " " + shortDate).split(whereSeparator: \.isWhitespace).count
        let room = max(0, 6 - reserved)
        var shortFocus = shortSubjects.joined(separator: "/")
        if shortFocus.split(whereSeparator: \.isWhitespace).count > room {
            shortFocus = shortSubjects.map(compactExercise).joined(separator: "/")
        }
        if shortFocus.split(whereSeparator: \.isWhitespace).count > room {
            if shortSubjects.count == 2 && room >= 2 {
                shortFocus = shortSubjects.compactMap { $0.split(separator: " ").last }.joined(separator: "/")
            } else {
                shortFocus = shortFocus.split(whereSeparator: \.isWhitespace).suffix(room).joined(separator: " ")
            }
        }
        var caption = compactMetric
        if !shortFocus.isEmpty {
            let focusWords = shortFocus.split(whereSeparator: \.isWhitespace).count
            caption += (reserved + focusWords < 6 ? " for " : ", ") + shortFocus
        }
        if !shortDate.isEmpty { caption += ", " + shortDate }
        return StudyTitle(full: headline, caption: caption.prefix(1).uppercased() + caption.dropFirst())
    }

    private func shortList(_ names: [String]) -> String {
        if names.count == 1 { return names[0] }
        let firstTwo = names.prefix(2).map(compactExercise).joined(separator: "/")
        return names.count == 2 ? firstTwo : firstTwo + "+\(names.count - 2)"
    }

    private func compactExercise(_ name: String) -> String {
        let equipment = ["barbell", "dumbbell", "machine", "cable", "kettlebell", "bodyweight"]
        let words = name.components(separatedBy: " (")[0].split(whereSeparator: \.isWhitespace)
        if words.count > 1, let first = words.first, equipment.contains(first.lowercased()) {
            return words.dropFirst().joined(separator: " ")
        }
        return words.joined(separator: " ")
    }

    private func titleParameter(_ key: StudyParameter, value: Int, study: TrainingStudy) -> String {
        let plural = value == 1 ? "" : "s"
        return switch key {
        case .load: loadText(value)
        case .reps: "\(value) rep\(plural)"
        case .sets: "\(value) working set\(plural)"
        case .sessions: "\(value) session\(plural)"
        case .gapDays: "\(value)-day break"
        case .minutes: "\(value)-minute budget"
        case .goalReps: "\(value.formatted())-rep goal"
        case .lookback: "\(value)-session baseline"
        case .comparisonDays: "\(value)-day periods"
        case .weeks: "\(value) week\(plural)"
        }
    }
}

extension TrainingStudy {
    /// The gallery's fixed name for the chart.
    var genericName: String { caption }

    /// The chart's measure, its short form, and what it shows when nothing is chosen.
    fileprivate func titleMetric(period: StudyPeriod) -> (full: String, short: String, subject: String) {
        switch self {
        case .strength: ("Strength", "est. max", "top lifts")
        case .weeklySets: ("Weekly sets", "weekly sets", "all muscles")
        case .records: ("Records", "records", "")
        case .repRanges: ("Rep ranges", "rep ranges", "all muscles")
        case .workouts: ("Workouts per week", "workouts", "")
        case .totalLifted: ("Total lifted", "total lifted", "all lifts")
        case .changes: ("Rep changes", "rep changes", "all lifts")
        case .repsOverTime:
            period.usesDailyBuckets ? ("Daily reps", "daily reps", "arms") : ("Monthly reps", "monthly reps", "arms")
        case .bands: ("Bands used over time", "band progress", "band exercises")
        }
    }
}
