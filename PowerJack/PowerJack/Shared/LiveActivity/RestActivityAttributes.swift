//
//  RestActivityAttributes.swift
//  PowerJack
//
//  The workout Live Activity shown in the Dynamic Island and on the Lock Screen:
//  the current set, its weight and reps, and the rest before it.
//  Compiled into the widget extension too, along with everything else in this file.
//  The watch app shares the set text, so the Live Activity parts are iPhone only.
//

#if os(iOS)
import ActivityKit
import AppIntents
#endif
import Foundation

#if os(iOS)
nonisolated struct RestActivityAttributes: ActivityAttributes, Hashable {
    typealias ContentState = WorkoutActivityState

    /// e.g. "Day 2 · Week 1". A different workout gets its own activity.
    var workoutTitle: String

    /// Opens PowerJack on the current exercise of the active workout.
    static let currentExerciseURL = URL(string: "powerjack://workout/current")!
}
#endif

/// Every set of the current exercise and, between sets, the rest before the next one.
nonisolated struct WorkoutActivityState: Codable, Hashable {
    var exerciseName: String
    /// e.g. "Warmup 1 of 2" or "Set 2 of 3". Warmups are numbered apart from working sets, as in the app.
    var setText: String
    /// `order` of the set's exercise and of the current set, so a check completes the set that was shown.
    var exerciseOrder: Int
    var setOrder: Int
    /// The workout's sync ID, so a check never lands on another workout's set at the same positions.
    /// Optional, so activities started by an older version still read.
    var workoutID: String?
    var sets: [ActivitySet]
    var repsOnly: Bool
    /// The current set can be checked off as entered without opening the app.
    var canCompleteAtTarget: Bool
    /// `nil` when no rest is running, e.g. at the start of a workout or of a new exercise.
    var rest: ClosedRange<Date>?
    var heartRateBPM: Int?
    /// Every set is done and the workout waits on Review to be finished. Optional, so activities from older versions still read.
    var allSetsDone: Bool? = nil

    /// Shown once the last set is done, until the workout is finished or discarded. A tap opens Review.
    static func allSetsDone(workoutID: String?) -> WorkoutActivityState {
        WorkoutActivityState(
            exerciseName: "All sets done",
            setText: "Tap to review",
            exerciseOrder: 0,
            setOrder: 0,
            workoutID: workoutID,
            sets: [],
            repsOnly: false,
            canCompleteAtTarget: false,
            allSetsDone: true
        )
    }

    var compactSetText: String {
        setText
            .replacingOccurrences(of: "Warmup ", with: "Warmup Set ", options: .anchored)
            .replacingOccurrences(of: " of ", with: "/")
    }

    /// The sets the Live Activity shows as chips, at most `size`: the one before the current set,
    /// the current one and the ones after. `before` and `after` count the sets left off each side.
    func chipWindow(size: Int = 4) -> (before: Int, sets: ArraySlice<ActivitySet>, after: Int) {
        guard sets.count > size else { return (0, sets[...], 0) }
        let current = sets.firstIndex { $0.progress == .current } ?? sets.count - 1
        let start = min(max(0, current - 1), sets.count - size)
        return (start, sets[start..<(start + size)], sets.count - start - size)
    }

    /// The unit said once beside the chips: "lb" or "kg", or `nil` when no chip shows a weight
    /// ("BW" and "–" chips need none).
    func chipUnitText(for chips: ArraySlice<ActivitySet>) -> String? {
        guard !repsOnly else { return nil }
        return chips.first { ($0.weightTenthsPounds ?? 0) != 0 }?.unitText
    }

    /// The Dynamic Island's short name for the current set: "Set 2", or "W1" for a warmup.
    /// Numbered as in the app, so warmups don't count toward a working set's number.
    var shortSetText: String {
        guard let current = sets.first(where: { $0.progress == .current }) else { return "" }
        return current.label.hasPrefix("W") ? current.label : "Set \(current.label)"
    }

    /// "Warmup 1 of 2" or "Set 1 of 2". Shared with the in-app rest island so both read the same.
    static func setText(number: Int, count: Int, isWarmup: Bool) -> String {
        "\(isWarmup ? "Warmup" : "Set") \(number) of \(count)"
    }
}

/// One set as the Live Activity shows it: what was logged once done, what's entered until then.
nonisolated struct ActivitySet: Codable, Hashable {
    enum Progress: String, Codable {
        case done, skipped, current, upcoming
    }

    /// "W1" for a warmup, "1" for a working set.
    var label: String
    var progress: Progress
    /// `nil` when there is nothing to show yet, e.g. no target in week 1.
    var reps: Int?
    var weightTenthsPounds: Int?
    /// Shows the weight in kilograms. Weights are always stored in tenths of a pound.
    var usesKilograms: Bool?
    /// A band set's band name, shown in the weight's place. Optional, so activities from older versions still read.
    var band: String? = nil
    /// A timed hold's reps show as time, such as 0:45. Optional, so activities from older versions still read.
    var timed: Bool? = nil

    var repsText: String {
        reps.map { HoldTime.repsText($0, timed: timed == true) } ?? "–"
    }

    func weightText(repsOnly: Bool) -> String {
        if let band { return band }
        if repsOnly { return "BW" }
        guard let weightTenthsPounds else { return "–" }
        return Self.weight(tenthsPounds: weightTenthsPounds, inKilograms: usesKilograms == true)
    }

    /// "lb" or "kg".
    var unitText: String { usesKilograms == true ? "kg" : "lb" }

    /// e.g. "225 lb", "102.5 kg", "BW" or "–".
    func weightWithUnit(repsOnly: Bool) -> String {
        let weight = weightText(repsOnly: repsOnly)
        if let band { return "\(band) band" }
        guard !repsOnly, let weightTenthsPounds, weightTenthsPounds != 0 else { return weight }
        return "\(weight) \(unitText)"
    }

    /// e.g. "225" or "102.5", as `WeightUnit.format` writes it. `WeightUnit` isn't compiled into the widget,
    /// so the conversion lives here too (`SharedHelperTests` keeps the two in step).
    /// Only loadable bodyweight keeps a weight of 0, so 0 is "BW": bodyweight alone.
    static func weight(tenthsPounds: Int, inKilograms: Bool) -> String {
        if tenthsPounds == 0 { return "BW" }
        let pounds = Double(tenthsPounds) / 10
        let weight = inKilograms ? pounds * 0.45359237 : pounds
        return weight.formatted(.number.precision(.fractionLength(0...1)).grouping(.never))
    }
}

#if os(iOS)
/// The check button: logs the shown set at the weight and reps entered.
/// Live Activity intents run in the app, so `perform()` lives in CompleteSetIntent+App.swift;
/// the widget's copy only lets it build the button.
struct CompleteSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Complete Set"
    static let isDiscoverable = false

    @Parameter(title: "Exercise")
    var exerciseOrder: Int

    @Parameter(title: "Set")
    var setOrder: Int

    /// Missing on buttons of activities started by an older version.
    @Parameter(title: "Workout")
    var workoutID: String?

    init() {}

    init(exerciseOrder: Int, setOrder: Int, workoutID: String? = nil) {
        self.exerciseOrder = exerciseOrder
        self.setOrder = setOrder
        self.workoutID = workoutID
    }
}
#endif
