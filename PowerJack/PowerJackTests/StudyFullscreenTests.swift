import SwiftUI
import Testing

@testable import PowerJack

@MainActor
struct StudyFullscreenTests {
    @Test("A full-screen table shows only the table, scrolling to every row and column")
    func tableViewport() async throws {
        let table = StudyTable(
            columns: (1...8).map { "Column \($0)" },
            rows: (1...44).map { row in (1...8).map { "\(row), \($0)" } })
        let result = StudyResult(id: .weeklySets, scope: "Rep records", figure: .table(table))
        let screen = try await HostedView(StudyFullscreenView(study: result, title: "Rep records"))
        defer { screen.close() }

        #expect(screen.contains("Rep records"))
        #expect(screen.contains("Share chart"))
        #expect(screen.contains("Close"))
        let wide = try #require(screen.horizontalScrollViews.first)
        #expect(wide.contentSize.width >= StudyTableView.contentWidth(columns: table.columns.count) - 1)
        #expect(wide.pinchGestureRecognizer == nil || wide.maximumZoomScale <= wide.minimumZoomScale)
        await screen.scrollToBottom()
        #expect(screen.contains("44, 1"))
    }

    @Test("A full-screen date chart shows its title and tap readout")
    func singleTrace() async throws {
        let day = 86_400.0
        let workouts = StudySeries(name: "Workouts", points: (0..<20).map { .init(1_750_000_000 + Double($0) * 7 * day, 3 + Double($0 % 3)) })
        var chart = StudyResult(id: .workouts, scope: "All lifts", figure: .traces([workouts], dates: true), xLabel: "Date", yLabel: "Workouts")
        chart.summary = "Summary text"
        let screen = try await HostedView(StudyFullscreenView(study: chart, title: "Workouts · Last 6 months"))
        defer { screen.close() }
        #expect(screen.contains("Workouts · Last 6 months"))
        #expect(screen.contains("Selected workout"))
        #expect(!screen.contains("Summary text"))
    }
}
