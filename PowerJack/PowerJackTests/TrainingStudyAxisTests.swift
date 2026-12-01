import Foundation
import Testing

@testable import PowerJack

/// Every chart built from three years of imported history keeps its axes inside the chosen dates.
extension TrainingStudyTests {
    @Test("Date axes, buckets and ticks stay inside the chosen range for every chart and view")
    func axesStayInRange() throws {
        let history = try ChartAxisFixture.history()
        for period in ChartRange.allCases {
            let options = StudyOptions(range: period)
            let chosen = period.interval(today: history.today, calendar: history.calendar)
                ?? DateInterval(start: history.calendar.startOfDay(for: history.firstDate), end: history.endOfToday)
            for study in TrainingStudy.allCases {
                let source = history.result(for: study, options: options)
                if let range = source.xRange {
                    #expect(range.start >= chosen.start && range.end <= chosen.end, "\(study.caption) \(period.label)")
                }
                if let timeline = source.timeline {
                    let labels = timeline.buckets.map(\.label)
                    #expect(Set(labels).count == labels.count, "\(study.caption) \(period.label) repeats a bucket")
                    #expect(timeline.buckets.allSatisfy { $0.interval.start >= chosen.start && $0.interval.end <= chosen.end },
                            "\(study.caption) \(period.label) has a bucket outside the range")
                }
                for style in source.availablePresentations {
                    for transpose in source.supportsTranspose ? [false, true] : [false] {
                        check(source.presented(as: style, transpose: transpose), in: chosen, period: period)
                    }
                }
            }
        }
    }

    private func check(_ study: StudyResult, in chosen: DateInterval, period: ChartRange) {
        let name = "\(study.id.caption) \(period.label) \(study.presentation)"
        switch study.figure {
        case .traces(let series, true), .liftPanels(let series):
            let domain = study.dateDomain(for: series)
            #expect(domain.start >= chosen.start && domain.end <= chosen.end, "\(name) date axis")
            let ticks = StudyAxisPlan.timeTicks(in: domain)
            #expect(ticks.allSatisfy { domain.contains($0.date) }, "\(name) tick outside its axis")
            #expect(Set(ticks.map(\.label)).count == ticks.count, "\(name) repeats a tick label")
            let shown = series.map { $0.inside(domain) }
            #expect(shown.allSatisfy { $0.points.allSatisfy { domain.contains(Date(timeIntervalSince1970: $0.x)) } })
            let values = shown.flatMap { $0.points.map(\.y) }
            wholeTicks(study, values, bars: shown.contains { $0.style == .bars }, name)
        case .bars(let bars):
            if let timeline = study.timeline {
                #expect(!study.legendLabels.contains { timeline.interval(for: $0) != nil }, "\(name) lists weeks in its legend")
            }
            #expect(study.legendLabels.count <= StudyAxisPlan.maximumSeries, "\(name) has too many series")
            wholeTicks(study, bars.map(\.value), bars: true, name)
        default:
            break
        }
    }

    private func wholeTicks(_ study: StudyResult, _ values: [Double], bars: Bool, _ name: String) {
        guard values.allSatisfy({ $0 == $0.rounded() }) else { return }
        let axis = study.valueAxis(values, bars: bars)
        if !study.yLabel.contains("(") {
            #expect(axis.ticks.allSatisfy { $0 == $0.rounded() }, "\(name) has fractional count ticks")
        }
        if let high = values.max() { #expect(axis.domain.upperBound >= high, "\(name) cuts off its top") }
    }

    @Test("Weekly charts over all of a three-year history group by month and say so")
    func longHistoryGroupsByMonth() throws {
        let history = try ChartAxisFixture.history()
        var options = StudyOptions(range: .all)
        for study in [TrainingStudy.weeklySets, .workouts] {
            let result = history.result(for: study, options: options)
            let timeline = try #require(result.timeline, "\(study.caption)")
            #expect(timeline.unit == .month)
            #expect(result.displayTitle.lowercased().contains("monthly"), "\(result.displayTitle)")
            let marks = timeline.buckets.count * 4
            #expect(marks < StudyAxisPlan.maximumMarks)
        }
        options.range = .yearToDate
        #expect(history.result(for: .weeklySets, options: options).timeline?.unit == .weekOfYear)
    }

    @Test("The first week of YTD starts on January 1 and a week shows each of its days")
    func bucketsAreTrimmed() throws {
        let history = try ChartAxisFixture.history()
        var options = StudyOptions(range: .yearToDate)
        let year = history.result(for: .weeklySets, options: options)
        guard case .bars(let weeks) = year.figure else {
            Issue.record("Expected weekly sets")
            return
        }
        #expect(weeks.first?.label == "Jan 1")
        #expect(year.timeline?.buckets.first?.interval.start == history.calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))

        options.range = .week
        let days = history.result(for: .weeklySets, options: options)
        #expect(days.timeline?.buckets.map(\.label) == ["Nov 17", "Nov 18", "Nov 19", "Nov 20", "Nov 21", "Nov 22", "Nov 23"])

        options.range = .yearToDate
        let months = history.result(for: .repsOverTime, options: options)
        #expect(months.timeline?.buckets.first?.label == "Jan")
        #expect(months.timeline?.buckets.last?.label == "Nov")
    }
}
