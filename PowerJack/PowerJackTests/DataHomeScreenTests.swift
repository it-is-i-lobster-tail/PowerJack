import Foundation
import SwiftData
import SwiftUI
import Testing

@testable import PowerJack

/// The Data tab opens on its summary cards, and "More charts" still reaches every chart.
@MainActor
@Suite(.serialized)
struct DataHomeScreenTests {
    @Test("The Data home shows its cards and More charts opens the chart gallery")
    func homeAndGallery() async throws {
        let store = PowerJackStore(inMemory: true)
        let container = try #require(store.container)
        try SimulatorTrainingHistory.populate(in: container.mainContext)
        StudyHistory.forget()

        let screen = try await HostedView(ProgramDataView().modelContainer(container))
        defer { screen.close() }

        #expect(await screen.waitUntil(timeout: .seconds(10)) { screen.label(startingWith: "Strength.") != nil },
                "\(screen.labels)")
        let muscleNames = Set(Muscle.allCases.map { $0.rawValue.capitalized })
        #expect(screen.labels.contains { muscleNames.contains($0) }, "\(screen.labels)")
        #expect(screen.label(startingWith: "This week,") != nil, "\(screen.labels)")
        #expect(screen.contains("More charts"), "\(screen.labels)")

        #expect(await screen.tap("More charts", settleFor: .milliseconds(800)), "\(screen.labels)")
        let gallery = TrainingStudy.strength.genericName
        #expect(await screen.waitUntil(timeout: .seconds(10)) { screen.contains(gallery) }, "\(screen.labels)")

        #expect(await screen.goBack())
        let strength = try #require(screen.label(startingWith: "Strength."))
        #expect(await screen.tap(strength, settleFor: .milliseconds(800)))
        #expect(await screen.waitUntil { screen.label(startingWith: "Estimated max") != nil }, "\(screen.labels)")

        #expect(await screen.goBack())
        let muscle = try #require(screen.labels.first { muscleNames.contains($0) })
        #expect(await screen.tap(muscle, settleFor: .milliseconds(800)))
        #expect(await screen.waitUntil { screen.labels.contains { $0.contains("Usual week") } }, "\(screen.labels)")
    }
}
