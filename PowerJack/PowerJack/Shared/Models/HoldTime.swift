//
//  HoldTime.swift
//  PowerJack
//
//  Timed sets, such as planks and other holds, store reps like every other set: one rep is 5 seconds.
//  Everything that shows or takes a timed set's reps goes through here, so the engine, sync and
//  storage never need to know about seconds. Compiled into the watch app and the widgets too.
//

import Foundation

nonisolated enum HoldTime {
    static let secondsPerRep = 5

    static func seconds(reps: Int) -> Int { reps * secondsPerRep }

    /// "0:45" for 9 reps.
    static func text(reps: Int) -> String { text(seconds: seconds(reps: reps)) }

    /// "0:45", "1:30" or "4:10".
    static func text(seconds: Int) -> String {
        let seconds = max(0, seconds)
        let remainder = seconds % 60
        return "\(seconds / 60):\(remainder < 10 ? "0" : "")\(remainder)"
    }

    /// "0:25–2:30" for 5–30 reps.
    static func text(range: ClosedRange<Int>) -> String {
        "\(text(reps: range.lowerBound))–\(text(reps: range.upperBound))"
    }

    /// The reps text for a set: "0:45" when timed, else "9".
    static func repsText(_ reps: Int, timed: Bool) -> String {
        timed ? text(reps: reps) : "\(reps)"
    }

    /// "0:45" when timed, else "9 reps" or "1 rep".
    static func countText(_ reps: Int, timed: Bool) -> String {
        timed ? text(reps: reps) : reps == 1 ? "1 rep" : "\(reps) reps"
    }

    /// The nearest rep on the 5 second grid: 0:47 is 9 reps (0:45), 0:48 is 10 (0:50).
    static func reps(nearest seconds: Int) -> Int {
        (max(0, seconds) + secondsPerRep / 2) / secondsPerRep
    }

    /// A hold stopped early logs only what was held, rounded down: 0:49 is 9 reps (0:45).
    static func reps(held seconds: TimeInterval) -> Int {
        Int(max(0, seconds)) / secondsPerRep
    }

    /// Time typed like a microwave: "130" is 1:30, "45" is 0:45 and "90" is 1:30. Nil when there are no digits.
    static func seconds(typed digits: String) -> Int? {
        guard !digits.isEmpty, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber),
              let value = Int(digits) else { return nil }
        return value / 100 * 60 + value % 100
    }

    /// Typed time as reps, rounded to the nearest 5 seconds. Nil when there are no digits.
    static func reps(typed digits: String) -> Int? {
        seconds(typed: digits).map(reps(nearest:))
    }

    /// The digits that type `reps` back: 18 reps (1:30) is "130", 9 (0:45) is "45".
    static func typedDigits(reps: Int) -> String {
        let seconds = seconds(reps: reps)
        return seconds < 60 ? "\(seconds)" : "\(seconds / 60)\(seconds % 60 < 10 ? "0" : "")\(seconds % 60)"
    }
}
