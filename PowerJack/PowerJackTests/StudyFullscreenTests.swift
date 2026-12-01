import SwiftUI
import Testing

@testable import PowerJack

@MainActor
struct StudyFullscreenTests {
    @Test("The records guide reads the heaviest set at a rep count from the table")
    func recordsExample() async throws {
        let table = StudyTable(columns: ["Reps", "Best load", "First lifted"], rows: [["5", "275 lb", "Nov 4, 26"]])
        let study = StudyResult(id: .records, scope: "Squat", figure: .table(table))
        let screen = try await HostedView(StudyReadingGuide(study: study))
        defer { screen.close() }
        try #require(await screen.tap("How to Read"))
        #expect(screen.contains("Your heaviest set of 5 reps was 275 lb, first lifted on Nov 4, 26."))
    }

    @Test("A full-screen table shows only the table, scrolling to every row and column")
    func tableViewport() async throws {
        let table = StudyTable(
            columns: (1...8).map { "Column \($0)" },
            rows: (1...44).map { row in (1...8).map { "\(row), \($0)" } })
        let result = StudyResult(id: .records, scope: "Rep records", figure: .table(table))
        let screen = try await HostedView(StudyFullscreenView(study: result, title: "Rep records"))
        defer { screen.close() }

        #expect(screen.contains("Rep records"))
        #expect(screen.contains("Share chart"))
        #expect(screen.contains("Close"))
        #expect(!screen.contains("How to Read"))
        let wide = try #require(screen.horizontalScrollViews.first)
        #expect(wide.contentSize.width >= StudyTableView.contentWidth(columns: table.columns.count) - 1)
        #expect(wide.pinchGestureRecognizer == nil || wide.maximumZoomScale <= wide.minimumZoomScale)
        await screen.scrollToBottom()
        #expect(screen.contains("44, 1"))
    }

    @Test("A full-screen lift panel shows that one lift with its tap readout and no guide")
    func singlePanel() async throws {
        let day = 86_400.0
        let squat = StudySeries(name: "Front Squat", points: (0..<20).map { .init(1_750_000_000 + Double($0) * 7 * day, 100 + Double($0)) })
        var panel = StudyResult(id: .strength, scope: "Legs", figure: .liftPanels([squat]), xLabel: "Date", yLabel: "Estimated max")
        panel.summary = "Summary text"
        let screen = try await HostedView(StudyFullscreenView(study: panel, title: "Front Squat · Estimated max"))
        defer { screen.close() }
        #expect(screen.contains("Front Squat · Estimated max"))
        #expect(screen.contains("Selected workout"))
        #expect(!screen.contains("How to Read"))
        #expect(!screen.contains("Summary text"))
    }
}
