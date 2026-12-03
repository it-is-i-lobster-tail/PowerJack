import Foundation
import Testing
import UIKit

@testable import PowerJack

struct ChartRangeTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test("The five ranges, in order, with their labels")
    func labels() {
        #expect(ChartRange.allCases.map(\.label) == ["Last week", "Last month", "Last 3 months", "YTD", "All history"])
        #expect(TrainingStudy.changes.ranges == [.week, .month, .threeMonths, .yearToDate])
        #expect(TrainingStudy.allCases.filter { $0 != .changes }.allSatisfy { $0.ranges == ChartRange.allCases })
    }

    @Test("Each range is whole days through the end of today")
    func intervals() throws {
        let today = date(2026, 11, 28, hour: 20)
        let tomorrow = date(2026, 11, 29)
        let expected: [(ChartRange, Date)] = [
            (.week, date(2026, 11, 22)), (.month, date(2026, 10, 29)), (.threeMonths, date(2026, 8, 29)),
            (.yearToDate, date(2026, 1, 1)),
        ]
        for (range, start) in expected {
            let interval = try #require(range.interval(today: today, calendar: calendar))
            #expect(interval.start == start, "\(range)")
            #expect(interval.end == tomorrow, "\(range)")
        }
        let week = try #require(ChartRange.week.interval(today: today, calendar: calendar))
        #expect(calendar.dateComponents([.day], from: week.start, to: week.end).day == 7)
        #expect(ChartRange.all.interval(today: today, calendar: calendar) == nil)
    }

    @Test("Months start the day after the same date one or three months back, even at month ends")
    func monthEnds() {
        let cases: [(range: ChartRange, today: Date, start: Date)] = [
            // May 31 back three months clamps to February 28, so the range opens March 1.
            (.threeMonths, date(2026, 5, 31), date(2026, 3, 1)),
            (.threeMonths, date(2024, 5, 31), date(2024, 3, 1)),
            (.threeMonths, date(2026, 3, 31), date(2026, 1, 1)),
            (.threeMonths, date(2026, 1, 15), date(2025, 10, 16)),
            (.month, date(2026, 3, 31), date(2026, 3, 1)),
            (.month, date(2026, 1, 15), date(2025, 12, 16)),
        ]
        for (range, today, start) in cases {
            #expect(range.interval(today: today, calendar: calendar)?.start == start, "\(range) \(today)")
        }
    }

    @Test("Every range starts and ends at midnight across a daylight saving change")
    func daylightSaving() {
        for today in [date(2026, 3, 10, hour: 12), date(2026, 11, 3, hour: 1)] {
            for range in ChartRange.allCases {
                guard let interval = range.interval(today: today, calendar: calendar) else { continue }
                for edge in [interval.start, interval.end] {
                    let parts = calendar.dateComponents([.hour, .minute], from: edge)
                    #expect(parts.hour == 0 && parts.minute == 0, "\(range) \(today)")
                }
            }
        }
        let spring = ChartRange.week.interval(today: date(2026, 3, 10, hour: 12), calendar: calendar)!
        #expect(calendar.dateComponents([.day], from: spring.start, to: spring.end).day == 7)
        #expect(StudyTimeline.unit(forWeekly: spring) == .day)
    }

    @Test("The span before ends where the range starts; YTD compares with the same dates last year")
    func previous() throws {
        for today in [date(2026, 11, 28), date(2026, 3, 31), date(2028, 2, 29)] {
            for range in ChartRange.allCases where range != .yearToDate && range != .all {
                let current = try #require(range.interval(today: today, calendar: calendar))
                let before = try #require(range.previousInterval(today: today, calendar: calendar))
                #expect(before.end == current.start, "\(range) \(today)")
                #expect(before.start < before.end)
            }
        }
        let ytd = try #require(ChartRange.yearToDate.previousInterval(today: date(2026, 11, 28, hour: 9), calendar: calendar))
        #expect(ytd.start == date(2025, 1, 1) && ytd.end == date(2025, 11, 29))
        #expect(ChartRange.month.previousInterval(today: date(2026, 11, 28), calendar: calendar)?.start == date(2026, 9, 29))
        #expect(ChartRange.all.previousInterval(today: date(2026, 11, 28), calendar: calendar) == nil)
    }

    @Test("Other dates snap to the smallest range that reaches back to them")
    func covering() {
        let today = date(2026, 11, 28)
        let cases: [(Date, ChartRange)] = [
            (date(2026, 11, 25), .week), (date(2026, 11, 1), .month), (date(2026, 9, 1), .threeMonths),
            (date(2026, 3, 1), .yearToDate), (date(2025, 12, 31), .all),
        ]
        for (start, range) in cases {
            #expect(ChartRange.covering(start, today: today, calendar: calendar) == range, "\(start)")
        }
        // Early in the year YTD is smaller than 3 months, so a date in January picks it.
        #expect(ChartRange.covering(date(2026, 1, 5), today: date(2026, 2, 10), calendar: calendar) == .yearToDate)
        #expect(ChartRange.covering(date(2025, 12, 20), today: date(2026, 2, 10), calendar: calendar) == .threeMonths)
    }

    @Test("Each chart opens on its own default range, and picking it again clears the choice")
    func defaults() {
        let expected: [TrainingStudy: ChartRange] = [
            .strength: .all, .weeklySets: .threeMonths, .records: .all, .repRanges: .threeMonths,
            .workouts: .threeMonths, .totalLifted: .yearToDate, .changes: .month, .muscleVolume: .yearToDate,
        ]
        for study in TrainingStudy.allCases {
            #expect(study.defaultRange == expected[study], "\(study)")
            var options = StudyOptions()
            #expect(options.range(for: study) == study.defaultRange)
            options.setRange(.week, for: study)
            #expect(options.range(for: study) == .week)
            options.setRange(study.defaultRange, for: study)
            #expect(options == StudyOptions())
        }
        #expect(StudyOptions(range: .all).range(for: .changes) == .month, "Changes has nothing before all history")
    }

    // MARK: - Saved views from earlier versions

    /// Every dates choice as earlier versions encoded it, with the range it opens on now. Nil is the chart's default.
    private static var oldPeriods: [(json: String, range: ChartRange?)] {
        let year = Calendar.current.component(.year, from: .now)
        return [
            (#"{"original":{}}"#, nil),
            (#"{"all":{}}"#, .all),
            (#"{"recent":{"_0":"fourWeeks"}}"#, .month),
            (#"{"recent":{"_0":"threeMonths"}}"#, .threeMonths),
            (#"{"year":{"_0":\#(year)}}"#, .yearToDate),
            (#"{"year":{"_0":2024}}"#, nil),
            (#"{"month":{"month":3,"year":2026}}"#, nil),
            (#"{"day":{"day":20,"month":11,"year":2026}}"#, nil),
            (#"{"range":{"end":800864000,"start":800000000}}"#, nil),
        ]
    }

    private static func oldOptions(_ period: String) -> String {
        #"{"period":\#(period),"muscles":["quads"],"exerciseKeys":["catalog:barbell-back-squat"],"#
            + #""secondExercise":"catalog:barbell-bench-press","transpose":true,"presentation":"bar","#
            + #""parameters":["weeks",8,"comparisonDays",21],"searchFocus":{"name":"Legs","muscles":["quads"],"exercises":[]},"#
            + #""showsFullSearchTitle":true}"#
    }

    private func expectKept(_ options: StudyOptions, range: ChartRange?, _ comment: String) {
        #expect(options.range == range, "\(comment)")
        #expect(options.muscles == [.quads], "\(comment)")
        #expect(options.exerciseKeys == [StudyHistory.squat], "\(comment)")
        #expect(options.secondExercise == StudyHistory.bench, "\(comment)")
        #expect(options.transpose && options.presentation == .bar, "\(comment)")
        #expect(options.searchFocus?.name == "Legs" && options.showsFullSearchTitle == true, "\(comment)")
    }

    @Test("Saved chart views from earlier versions keep every choice, with the old dates mapped to a range",
          arguments: [TrainingStudy.weeklySets, .muscleVolume])
    func oldSavedViews(_ study: TrainingStudy) {
        for (period, range) in Self.oldPeriods {
            let saved = SavedStudyViews(data: Data(#"{"\#(study.rawValue)":\#(Self.oldOptions(period))}"#.utf8))
            #expect(saved.has(study))
            expectKept(saved[study], range: range, period)
        }
    }

    @Test("Favorites from earlier versions keep every choice, with the old dates mapped to a range",
          arguments: [TrainingStudy.strength, .muscleVolume])
    func oldFavorites(_ study: TrainingStudy) {
        for (period, range) in Self.oldPeriods {
            let json = #"{"version":1,"charts":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","study":\#(study.rawValue),"name":"Legs","#
                + #""options":\#(Self.oldOptions(period))}]}"#
            let favorites = FavoriteCharts(data: Data(json.utf8))
            #expect(favorites.charts.count == 1, "\(period)")
            if let favorite = favorites.charts.first {
                #expect(favorite.study == study && favorite.name == "Legs")
                expectKept(favorite.options, range: range, period)
            }
        }
    }

    @Test("A range saves as its name under the old key, an unknown name reads as the default, and none saves nothing")
    func newEncoding() throws {
        let options = StudyOptions(range: .yearToDate, muscles: [.quads])
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(options)) as? [String: Any])
        #expect(object["period"] as? String == "yearToDate")
        #expect(try JSONDecoder().decode(StudyOptions.self, from: JSONEncoder().encode(options)) == options)
        let plain = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(StudyOptions())) as? [String: Any])
        #expect(plain["period"] == nil)
        let unknown = try JSONDecoder().decode(StudyOptions.self, from: Data(#"{"period":"fortnight","muscles":["quads"]}"#.utf8))
        #expect(unknown.range == nil && unknown.muscles == [.quads])

        let data = try SavedStudyViews(data: Data(#"{"1":\#(Self.oldOptions(#"{"all":{}}"#))}"#.utf8))
            .saving(StudyOptions(range: .week), for: .changes)
        let restored = SavedStudyViews(data: data)
        #expect(restored[.changes].range == .week)
        #expect(restored[.weeklySets].range == .all)

        // Muscle Volume keeps the raw value 2 that Reps Over Time saved under.
        #expect(TrainingStudy.muscleVolume.rawValue == 2)
        let volume = try SavedStudyViews(data: data).saving(StudyOptions(range: .month, muscles: [.quads]), for: .muscleVolume)
        let reopened = SavedStudyViews(data: volume)
        #expect(reopened[.muscleVolume] == StudyOptions(range: .month, muscles: [.quads]))
        let entries = try #require(try JSONSerialization.jsonObject(with: volume) as? [String: Any])
        #expect((entries["2"] as? [String: Any])?["period"] as? String == "month")
        let favorite = try FavoriteCharts(data: Data()).toggling(.muscleVolume, options: StudyOptions(range: .week), name: "Volume")
        #expect(FavoriteCharts(data: favorite).charts.first?.options.range == .week)
    }

    // MARK: - Charts

    @MainActor
    @Test("Charts stay inside their range, counting days over a week and weeks over a month or 3 months")
    func historyUsesRanges() throws {
        let history = try ChartAxisFixture.history()
        let units: [ChartRange: Calendar.Component] = [.week: .day, .month: .weekOfYear, .threeMonths: .weekOfYear]
        for (range, unit) in units {
            let chosen = try #require(range.interval(today: history.today, calendar: history.calendar))
            let weekly = history.result(for: .workouts, options: StudyOptions(range: range))
            #expect(weekly.xRange == chosen)
            #expect(weekly.timeline?.unit == unit, "\(range)")
            #expect(weekly.timeline?.buckets.first?.interval.start == chosen.start)
            let sets = history.result(for: .weeklySets, options: StudyOptions(range: range))
            if range != TrainingStudy.weeklySets.defaultRange {
                #expect(sets.displayTitle.hasSuffix(range.label.chartTitleCased), "\(sets.displayTitle)")
            }
            let goal = history.result(for: .strength, options: StudyOptions(range: range))
            if case .traces(let series, true) = goal.figure {
                #expect(goal.dateDomain(for: series) == chosen)
            }
        }
        // A chart on its own default range keeps its plain name.
        #expect(history.result(for: .weeklySets).title == nil)
        #expect(history.result(for: .weeklySets).scope.hasSuffix("Last 3 months"))
    }

    @MainActor
    @Test("Changes compares the range with the equally long span before it")
    func changes() throws {
        let history = try ChartAxisFixture.history()
        let month = history.result(for: .changes)
        #expect(month.scope == "All muscles · Last month vs the month before")
        #expect(month.summary.hasPrefix("Reps in the last month minus reps in the month before."))
        let week = history.result(for: .changes, options: StudyOptions(range: .week))
        #expect(week.scope == "All muscles · Last week vs the week before")
        let ytd = history.result(for: .changes, options: StudyOptions(range: .yearToDate))
        #expect(ytd.scope == "All muscles · YTD vs the same dates last year")
        #expect(history.result(for: .changes, options: StudyOptions(range: .all)).scope == month.scope)
    }

    @MainActor
    @Test("Muscle Volume counts only its range and names it")
    func muscleVolume() throws {
        let history = try ChartAxisFixture.history()
        for range in ChartRange.allCases {
            let result = history.result(for: .muscleVolume, options: StudyOptions(range: range))
            #expect(result.scope == "All muscles · \(range.label)", "\(range)")
            #expect(result.subject == "Most reps · \(range.label)")
            let interval = range.interval(today: history.today, calendar: history.calendar)
            let expected = history.sessions.filter { session in
                session.primary != nil && session.date <= history.today && interval.map { $0.contains(session.date) } != false
            }.flatMap(\.done).compactMap(\.reps).reduce(0, +)
            #expect(result.pie("Reps")?.total == Double(expected), "\(range)")
        }
        #expect(history.result(for: .muscleVolume).title == nil, "YTD is its default, so the title stays plain")
        #expect(history.result(for: .muscleVolume, options: StudyOptions(range: .month)).displayTitle == "Muscle Volume for All Muscles · Last Month")
    }

    @MainActor
    @Test("Weekly charts over a week count and say each day")
    func dailyBuckets() throws {
        let history = try ChartAxisFixture.history()
        let weekly = history.result(for: .workouts, options: StudyOptions(range: .week))
        #expect(weekly.explanation.hasPrefix("How many workouts you finished each day"))
        #expect(weekly.displayTitle.contains("Daily"), "\(weekly.displayTitle)")
        #expect(history.result(for: .workouts).explanation.hasPrefix("How many workouts you finished each week"))
    }
}

struct StudyMatrixTests {
    @Test("Dark mode cells start at a quarter fill, light at an eighth, and both top out together")
    func cellOpacity() {
        #expect(StudyMatrix.opacity(0, dark: true) == 0.25)
        #expect(StudyMatrix.opacity(0, dark: false) == 0.12)
        #expect(StudyMatrix.opacity(1, dark: true) == StudyMatrix.opacity(1, dark: false))
        #expect(StudyMatrix.opacity(0.1, dark: true) > StudyMatrix.opacity(0.1, dark: false))
    }

    @Test("The name column wraps 30 character names onto two lines beside every rep range column")
    func nameColumnWidth() {
        let font = UIFont.systemFont(
            ofSize: UIFont.preferredFont(
                forTextStyle: .caption1, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)
            ).pointSize,
            weight: .medium)
        // "Dumbbell Bulgarian Split Squat" and "Smith Machine Romanian Deadlift" break at these words.
        for line in ["Dumbbell Bulgarian", "Split Squat", "Smith Machine", "Romanian Deadlift"] {
            #expect((line as NSString).size(withAttributes: [.font: font]).width <= StudyMatrix.labelWidth)
        }
        // Five rep range columns and the gap still fit on a 402 pt wide phone with 16 pt margins.
        let cells = ["1–3", "4–6", "7–11", "12–15", "16+"].map(StudyMatrix.width(for:)).reduce(0, +) + 4 * 3
        #expect(StudyMatrix.labelWidth + 8 + cells <= 402 - 32)
    }

    @Test("A heatmap opens on its first column with data")
    func firstColumn() {
        #expect(StudyMatrix.firstDataColumn([[nil, nil, 3, nil], [nil, 0, nil, nil]]) == 1)
        #expect(StudyMatrix.firstDataColumn([[nil, nil], [nil, nil]]) == nil)
        #expect(StudyMatrix.firstDataColumn([[2]]) == 0)
    }
}
