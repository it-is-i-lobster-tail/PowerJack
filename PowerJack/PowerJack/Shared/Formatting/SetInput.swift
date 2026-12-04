//
//  SetInput.swift
//  PowerJack
//

import Foundation

/// What a set's weight and reps boxes accept as they're typed in, and the text they show for a logged value.
enum SetInput {
    /// Keeps typed reps to whole numbers from 0 to `WorkoutSet.maxReps`; anything else keeps `previous`.
    static func repsInput(_ text: String, previous: String) -> String {
        let digits = text.filter(\.isNumber)
        guard !digits.isEmpty else { return "" }
        guard digits.count <= String(WorkoutSet.maxReps).count,
              let reps = Int(digits), reps <= WorkoutSet.maxReps
        else { return previous }
        return digits
    }

    /// Keeps typed time to digits, with the colon it's shown with, up to `WorkoutSet.maxReps` (4:10);
    /// anything else keeps `previous`. Read like a microwave: "130" is 1:30 (see `HoldTime`).
    static func timeInput(_ text: String, previous: String) -> String {
        guard text.allSatisfy({ $0.isNumber || $0 == ":" }), text.filter({ $0 == ":" }).count <= 1 else { return previous }
        let digits = text.filter(\.isNumber)
        guard !digits.isEmpty else { return "" }
        guard String(digits.drop { $0 == "0" }).count <= 3,
              let seconds = HoldTime.seconds(typed: digits),
              seconds <= HoldTime.seconds(reps: WorkoutSet.maxReps)
        else { return previous }
        return text
    }

    /// The reps in a reps or time box: "9", or "0:45" and "45" for a timed set, rounded to the nearest 5 seconds.
    static func enteredReps(_ text: String, timed: Bool) -> Int? {
        timed ? HoldTime.reps(typed: text.filter(\.isNumber)) : Int(text)
    }

    /// Keeps typed weight from 0 to the heaviest weight a set can log in `unit`, to one decimal;
    /// anything else keeps `previous`. A digit typed after a lone 0 replaces it, so "0" then "2" reads "2".
    static func weightInput(_ text: String, previous: String, unit: WeightUnit = .pounds) -> String {
        let parts = text.split(omittingEmptySubsequences: false) { $0 == "." || $0 == "," }
        guard parts.count <= 2,
              parts.allSatisfy({ $0.allSatisfy(\.isNumber) }),
              parts[0].count <= String(Int(unit.maxEntry)).count,
              parts.count == 1 || parts[1].count <= 1
        else { return previous }

        let value = Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
        guard value <= unit.maxEntry else { return previous }
        if text.count > 1, text.first == "0", text.dropFirst().first?.isNumber == true {
            return String(text.dropFirst())
        }
        return text
    }

    static func text(forReps reps: Int?, timed: Bool) -> String {
        reps.map { HoldTime.repsText($0, timed: timed) } ?? ""
    }

    static func text(forWeight tenthsPounds: Int?, in unit: WeightUnit) -> String {
        tenthsPounds.map(unit.format(tenthsPounds:)) ?? ""
    }
}
