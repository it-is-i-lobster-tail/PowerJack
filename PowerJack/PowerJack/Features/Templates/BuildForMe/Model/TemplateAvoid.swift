//
//  TemplateAvoid.swift
//  PowerJack
//
//  What the lifter's note says to leave out, read by the model into the app's own fixed lists:
//  equipment, setups, movement patterns, joint movements and listed lifts. Each reading must quote
//  the note, so the model can't invent a limit. Code turns it into a hard candidate filter, so
//  neither the model nor the builder's fill and repair can add an avoided lift back.
//

import Foundation

struct TemplateAvoid: Hashable, Sendable {
    var equipment: Set<Equipment> = []
    var setups: Set<ExerciseFilters.Setup> = []
    var patterns: Set<MovementPattern> = []
    /// Joint movement keys, such as "shoulder.flexion", that a lift may not do as a main action.
    var movements: Set<String> = []
    /// Lifts named one by one, by ID, with their names for the summary.
    var lifts: [String: String] = [:]

    /// Everything a note can leave out, each named by its kind: "move.overheadPress",
    /// "equipment.machine", "setup.bench", "joint.shoulder.flexion", or "lift" for a listed lift.
    static let values = MovementPattern.allCases.map { "move.\($0.rawValue)" }
        + ExerciseFilters.equipmentNames.map { "equipment.\($0)" }
        + ExerciseFilters.setupNames.map { "setup.\($0)" }
        + ExerciseFilters.movementKeys.map { "joint.\($0)" }
        + ["lift"]

    /// The model's reading of `note`, keeping only items whose words are in the note and values
    /// from the app's lists. `listed` is the numbered list of lifts the items' numbers point into.
    init(_ items: [ModelAvoidItem], note: String, listed: [BuilderExercise]) {
        let note = note.lowercased()
        for item in items {
            let words = item.words.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).lowercased()
            guard words.count >= 3, note.contains(words) else { continue }
            // The value must also share a word with the note's words, so "pull-up bar" can't become a barbell.
            let parts = item.value.split(separator: ".", maxSplits: 1).map(String.init)
            let name = parts.count == 2 ? parts[1] : ""
            switch parts.first {
            case "move":
                if let pattern = MovementPattern(rawValue: name), Self.shareAWord(words, Self.label(pattern)) { patterns.insert(pattern) }
            case "equipment":
                if let kind = Equipment(rawValue: name), Self.shareAWord(words, kind.displayName) { equipment.insert(kind) }
            case "setup":
                if let setup = ExerciseFilters.Setup(rawValue: name), Self.shareAWord(words, setup.displayName) { setups.insert(setup) }
            case "joint":
                if ExerciseFilters.movementKeys.contains(name),
                   Self.shareAWord(words, ExerciseFilters.label(name) + " " + name.replacingOccurrences(of: ".", with: " ")) {
                    movements.insert(name)
                }
            case "lift":
                if let number = item.lift, listed.indices.contains(number - 1), Self.shareAWord(words, listed[number - 1].name) {
                    lifts[listed[number - 1].id] = listed[number - 1].name
                }
            default: break
            }
        }
        // Leaving out bodyweight leaves out weighted bodyweight work, as search reads it.
        if equipment.contains(.bodyweight) { equipment.insert(.loadableBodyweight) }
    }

    /// True when the two share a word of 4 or more letters, read by its first 5, so "lunges" meets
    /// "lunge" and "pressing" meets "press".
    static func shareAWord(_ first: String, _ second: String) -> Bool {
        func stems(_ text: String) -> Set<String> {
            Set(text.lowercased().split { !$0.isLetter }.filter { $0.count >= 4 }.map { String($0.prefix(5)) })
        }
        return !stems(first).isDisjoint(with: stems(second))
    }

    /// Words a note uses to rule something out. A note without any is only asked for its wishes.
    private static let limitWords = ["no", "not", "never", "avoid", "without", "skip", "hate", "hates", "hurt", "hurts",
                                     "pain", "injury", "injured", "sore", "cranky", "bad", "can't", "cannot", "don't",
                                     "dont", "cant", "nothing", "none", "only", "lack", "except"]

    /// True when the note has words that rule something out, so it's worth reading for limits.
    static func mightRuleOut(_ note: String) -> Bool {
        let words = Set(note.lowercased().split { !$0.isLetter && $0 != "'" }.map(String.init))
        return !words.isDisjoint(with: limitWords)
    }

    init() {}

    var isEmpty: Bool {
        equipment.isEmpty && setups.isEmpty && patterns.isEmpty && movements.isEmpty && lifts.isEmpty
    }

    func excludes(_ exercise: BuilderExercise) -> Bool {
        equipment.contains(exercise.equipment)
            || !setups.isDisjoint(with: exercise.setups)
            || exercise.pattern.map(patterns.contains) == true
            || !movements.isDisjoint(with: exercise.mainMovements)
            || lifts[exercise.id] != nil
    }

    /// "no overhead press, no machine, no Walking Lunge"
    var summary: String {
        let parts = patterns.map { Self.label($0) }.sorted()
            + movements.map(ExerciseFilters.label).sorted()
            + equipment.subtracting([.loadableBodyweight]).map { $0.displayName.lowercased() }.sorted()
            + setups.map(\.displayName).sorted()
            + lifts.values.sorted()
        return parts.map { "no \($0)" }.joined(separator: ", ")
    }

    /// "overheadPress" as "overhead press".
    private static func label(_ pattern: MovementPattern) -> String {
        pattern.rawValue.replacing(/([a-z])([A-Z])/) { "\($0.1) \($0.2.lowercased())" }.lowercased()
    }
}
