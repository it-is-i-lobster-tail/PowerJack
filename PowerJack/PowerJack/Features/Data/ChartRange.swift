import SwiftUI

/// How far back a chart looks. Every range ends today, so it keeps meaning "recent" on later days.
/// Saved by its raw value.
enum ChartRange: String, Codable, CaseIterable, Identifiable {
    case week, month, threeMonths, yearToDate, all

    var id: Self { self }

    var label: String {
        switch self {
        case .week: "Last week"
        case .month: "Last month"
        case .threeMonths: "Last 3 months"
        case .yearToDate: "YTD"
        case .all: "All history"
        }
    }

    /// "3M", for the segmented bar on chart pages. VoiceOver reads `label`.
    var shortLabel: String {
        switch self {
        case .week: "1W"
        case .month: "1M"
        case .threeMonths: "3M"
        case .yearToDate: "YTD"
        case .all: "All"
        }
    }

    /// Whole days through the end of today: the last 7 days, from the day after the same date one or
    /// three months ago, or from January 1. Nil for all history.
    func interval(today: Date, calendar: Calendar) -> DateInterval? {
        let start = calendar.startOfDay(for: today)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let first: Date
        switch self {
        case .week:
            first = calendar.date(byAdding: .day, value: -6, to: start) ?? start
        case .month, .threeMonths:
            let back = calendar.date(byAdding: .month, value: self == .month ? -1 : -3, to: start) ?? start
            first = calendar.date(byAdding: .day, value: 1, to: back) ?? back
        case .yearToDate:
            first = calendar.dateInterval(of: .year, for: start)?.start ?? start
        case .all:
            return nil
        }
        return DateInterval(start: first, end: end)
    }

    /// The equally long span just before this one: the week or months before, or the same dates
    /// last year. Nil for all history, which has nothing before it.
    func previousInterval(today: Date, calendar: Calendar) -> DateInterval? {
        let back: DateComponents
        switch self {
        case .week: back = DateComponents(day: -7)
        case .month: back = DateComponents(month: -1)
        case .threeMonths: back = DateComponents(month: -3)
        case .yearToDate: back = DateComponents(year: -1)
        case .all: return nil
        }
        return calendar.date(byAdding: back, to: today).flatMap { interval(today: $0, calendar: calendar) }
    }

    /// "the last month", for a sentence.
    var phrase: String {
        switch self {
        case .yearToDate: "this year so far"
        case .all: "all history"
        default: "the " + label.lowercased()
        }
    }

    /// "the month before", for a comparison with the span before.
    var before: String {
        switch self {
        case .week: "the week before"
        case .month: "the month before"
        case .threeMonths: "the 3 months before"
        case .yearToDate: "the same dates last year"
        case .all: ""
        }
    }

    /// Saves the one range the muscle and lift pages share, so drilling from a muscle into one of
    /// its lifts keeps the range, and changing it on either page changes both.
    static let pageStorageKey = "data.pageRange"
    static let pageDefault = ChartRange.threeMonths

    /// The smallest range that reaches back to `date`, such as YTD for "since March".
    static func covering(_ date: Date, today: Date, calendar: Calendar) -> ChartRange {
        let start = { (range: ChartRange) in range.interval(today: today, calendar: calendar)?.start ?? .distantPast }
        return allCases.filter { start($0) <= date }.max { start($0) < start($1) } ?? .all
    }
}

/// The one range picker every chart uses: a segmented bar of short labels on chart pages
/// (see `ChartPage`), or a menu inside a form.
struct ChartRangePicker: View {
    @Binding var range: ChartRange
    var choices = ChartRange.allCases
    var segmented = false

    var body: some View {
        if segmented {
            Picker("Range", selection: $range) {
                ForEach(choices) { Text($0.shortLabel).tag($0).accessibilityLabel($0.label) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("data.control.period")
        } else {
            Picker("Range", selection: $range) {
                ForEach(choices) { Text($0.label).tag($0) }
            }
            .accessibilityIdentifier("data.control.period")
        }
    }
}
