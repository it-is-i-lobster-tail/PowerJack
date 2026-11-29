//
//  StudyBands.swift
//  PowerJack
//
//  The Data tab's band chart: each logged band set by date, on a scale of the lift's own bands,
//  lightest at the bottom. Band exercises have no weight, so the estimated max and volume load charts skip them.
//

import Charts
import Foundation
import SwiftUI

extension StudyHistory {
    /// A band set's band. Saved and imported rows that carry only a name match the band by name.
    func band(of set: StudySet) -> StudyBand? {
        if let id = set.band { return bands.first { $0.id == id } }
        guard let name = set.bandName else { return nil }
        return bands.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            ?? StudyBand(id: UUID(), name: name, color: BandColor.gray.rawValue, rank: -1, category: "")
    }

    func bandProgress(_ id: TrainingStudy) -> StudyResult {
        let fallback = sessions.last { $0.usesBands && !$0.done.isEmpty }?.key ?? ""
        let key = focusKey(fallback)
        let lift = sessions.filter { $0.key == key && $0.usesBands && includes($0.date) }
        let name = exerciseName(for: key)
        var points: [StudyBandChart.Point] = []
        var category: String?
        // Saved names no band list has any more sit below the list, in the order they first show up.
        var strays: [StudyBand] = []
        var rows: [[String]] = []
        for session in lift {
            var logged: [String] = []
            for set in session.done {
                guard var band = band(of: set) else { continue }
                if band.rank < 0 {
                    if let stray = strays.first(where: { $0.name == band.name }) {
                        band = stray
                    } else {
                        band.rank = -1 - strays.count
                        strays.append(band)
                    }
                } else if category == nil {
                    category = band.category
                }
                points.append(.init(date: session.date, rank: band.rank, reps: set.reps))
                logged.append("● \(band.name) × \(set.reps.map(String.init) ?? "–")")
            }
            if !logged.isEmpty { rows.append([day(session.date), logged.joined(separator: ", ")]) }
        }
        let list = category.map { category in bands.filter { $0.category == category } } ?? []
        var result = StudyResult(
            id: id, scope: name.isEmpty ? "Band exercises" : "\(name) · bands",
            figure: points.isEmpty ? nil : .bandSets(StudyBandChart(bands: strays.reversed() + list, points: points)),
            xLabel: "Date", yLabel: "Band",
            summary: rows.last.map { "On \($0[0]): \($0[1])." } ?? "",
            detail: rows.isEmpty ? nil : StudyTable(columns: ["Date", "Sets"], rows: rows.reversed()))
        result.emptyReason = "Log sets of an exercise that uses bands to see this chart."
        return result
    }
}

/// Logged band sets over time. Each band is a row, named on the axis and drawn in its own color.
struct StudyBandChartView: View {
    let chart: StudyBandChart
    let compact: Bool

    var body: some View {
        Chart(Array(chart.points.enumerated()), id: \.offset) { _, point in
            mark(point)
        }
        .chartYScale(domain: domain)
        .chartYAxis { yAxis }
        .chartXScale(domain: dates.start...dates.end)
        .chartXAxis {
            if !compact {
                let ticks = StudyAxisPlan.timeTicks(in: dates)
                StudyXAxisMarks.time(ticks.map(\.date), ticks: ticks)
            }
        }
    }

    /// From the first logged day through the end of the last one.
    private var dates: DateInterval {
        let calendar = Calendar.current
        let first = calendar.startOfDay(for: chart.points.map(\.date).min() ?? .now)
        let last = calendar.startOfDay(for: chart.points.map(\.date).max() ?? .now)
        return DateInterval(start: first, end: calendar.date(byAdding: .day, value: 1, to: last) ?? last)
    }

    private func mark(_ point: StudyBandChart.Point) -> some ChartContent {
        let date = point.date.formatted(date: .abbreviated, time: .omitted)
        let reps = point.reps.map { ", \($0) reps" } ?? ""
        return PointMark(x: .value("Date", point.date), y: .value("Band", point.rank))
            .foregroundStyle(color(point.rank))
            .symbolSize(compact ? 30 : 60)
            .accessibilityLabel(date)
            .accessibilityValue(name(point.rank) + reps)
    }

    @AxisContentBuilder private var yAxis: some AxisContent {
        AxisMarks(position: .leading, values: ranks) { value in
            AxisGridLine()
            if !compact {
                AxisValueLabel {
                    Text(value.as(Int.self).map(name) ?? "")
                }
            }
        }
    }

    private var ranks: [Int] { chart.bands.map(\.rank).sorted() }
    private var domain: ClosedRange<Double> {
        Double(ranks.first ?? 0) - 0.5 ... Double(ranks.last ?? 0) + 0.5
    }

    private func band(_ rank: Int) -> StudyBand? { chart.bands.first { $0.rank == rank } }
    private func name(_ rank: Int) -> String { band(rank)?.name ?? "" }
    private func color(_ rank: Int) -> Color { (band(rank)?.bandColor ?? .gray).color }
}
