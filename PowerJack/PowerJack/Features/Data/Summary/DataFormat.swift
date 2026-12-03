import SwiftUI

/// Where the Data home's cards lead.
enum DataRoute: Hashable {
    case lift(String)
    case muscle(Muscle)
    case records
    case charts
    /// A saved Custom Graph, or nil for the unsaved one.
    case customGraph(UUID?)
}

/// Words and numbers the Data home and its pages share.
enum DataFormat {
    /// An estimated max in whole units: "315".
    static func estimate(_ tenths: Int, _ unit: WeightUnit) -> String {
        unit.value(fromTenthsPounds: tenths).formatted(.number.precision(.fractionLength(0)).grouping(.never))
    }

    static func load(_ tenths: Int, _ unit: WeightUnit) -> String { unit.format(tenthsPounds: tenths) }

    /// "▲ 15 lb in 8 weeks", "▼ 10 lb in 8 weeks" or "— flat".
    static func change(_ change: MaxChange, span: String, unit: WeightUnit) -> Text {
        if change.isFlat { return Text("— flat").foregroundStyle(.secondary) }
        let amount = "\(estimate(abs(change.delta), unit)) \(unit.symbol) \(span)".trimmingCharacters(in: .whitespaces)
        return change.isUp
            ? Text("▲ \(amount)").foregroundStyle(.green)
            : Text("▼ \(amount)").foregroundStyle(.secondary)
    }

    /// Read aloud without arrows.
    static func spokenChange(_ change: MaxChange, span: String, unit: WeightUnit) -> String {
        if change.isFlat { return "Flat" }
        return "\(change.isUp ? "Up" : "Down") \(estimate(abs(change.delta), unit)) \(unit.name.lowercased()) \(span)"
    }

    static func muscle(_ muscle: Muscle) -> String { muscle.rawValue.capitalized }

    /// "today", "yesterday", "3 days ago", or a date.
    static func relativeDay(_ date: Date, today: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: today)).day ?? 0
        switch days {
        case ..<1: return "today"
        case 1: return "yesterday"
        case 2..<7: return "\(days) days ago"
        default: return shortDate(date, today: today, calendar: calendar)
        }
    }

    /// "Tue" within the last week, otherwise "Nov 3", with the year when it isn't this one.
    static func day(_ date: Date, today: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: today)).day ?? 0
        return days < 7 ? date.formatted(.dateTime.weekday(.abbreviated)) : shortDate(date, today: today, calendar: calendar)
    }

    static func shortDate(_ date: Date, today: Date, calendar: Calendar) -> String {
        calendar.isDate(date, equalTo: today, toGranularity: .year)
            ? date.formatted(.dateTime.month(.abbreviated).day())
            : date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// "275 × 5, 5, 5", or "12, 10, 8 reps" without a load. A hold's read "0:45, 0:45".
    static func sets(_ groups: [(load: Int?, reps: [Int])], unit: WeightUnit, timed: Bool = false) -> String {
        groups.map { group in
            let reps = group.reps.map { HoldTime.repsText($0, timed: timed) }.joined(separator: ", ")
            return group.load.map { "\(load($0, unit)) × \(reps)" } ?? (timed ? reps : "\(reps) reps")
        }
        .joined(separator: " · ")
    }
}
