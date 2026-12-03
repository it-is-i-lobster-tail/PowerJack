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
        // A page of several lift graphs names each graph, so its title doesn't list them all.
        let listsGraphs = id == .strength && options.exerciseKeys.count > 2
        let exerciseNames = listsGraphs ? [] : options.exerciseKeys.map(exerciseName(for:))
        let muscles = options.muscles.map(\.rawValue)
        // The chart's own default range goes unsaid.
        let dates = range == id.defaultRange ? nil : rangeLabel
        guard dates != nil || !exerciseNames.isEmpty || !muscles.isEmpty || options.secondExercise != nil
        else { return nil }

        let metric = id.titleMetric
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
        if let dates {
            headline += " · " + dates
        }
        if options.showsFullSearchTitle == true {
            return StudyTitle(full: headline, caption: headline)
        }
        if headline.split(whereSeparator: \.isWhitespace).count <= 6 { return StudyTitle(full: headline, caption: headline) }

        // Reserve room for the metric and the range before fitting a long exercise or muscle list.
        let compactMetric = metric.short
        let shortDate = dates ?? ""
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
}

extension TrainingStudy {
    /// The gallery's fixed name for the chart.
    var genericName: String { caption }

    /// The chart's measure, its short form, and what it shows when nothing is chosen.
    fileprivate var titleMetric: (full: String, short: String, subject: String) {
        switch self {
        case .strength: ("Estimated 1RM", "est. 1RM", "")
        case .weeklySets: ("Set volume", "set volume", "all muscles")
        case .records: ("Records", "records", "")
        case .repRanges: ("Reps by muscle", "reps by muscle", "all muscles")
        case .workouts: ("Workouts per week", "workouts", "")
        case .totalLifted: ("Weight moved", "weight moved", "all lifts")
        case .changes: ("Rep changes", "rep changes", "all lifts")
        case .muscleVolume: ("Muscle volume", "muscle volume", "all muscles")
        }
    }
}
