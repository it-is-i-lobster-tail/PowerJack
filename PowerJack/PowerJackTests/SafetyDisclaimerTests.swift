//
//  SafetyDisclaimerTests.swift
//  PowerJackTests
//
//  "Before You Lift" shows once, over the first live workout, and acknowledging it changes
//  nothing about the workout or the store.
//

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import PowerJack

@MainActor
@Suite(.serialized)
struct SafetyDisclaimerTests {
    private let container = PowerJackSeed.makeInMemoryContainer()

    private func freshDefaults() -> UserDefaults {
        let name = "SafetyDisclaimerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    // MARK: Rules

    @Test("Tests and previews skip it, so other screen tests aren't covered")
    func skippedInTests() {
        #expect(SafetyDisclaimer.shared.isAcknowledged)
    }

    @Test("Stays on this device: outside the settings that sync to the watch")
    func deviceOnly() {
        #expect(!SafetyDisclaimer.acknowledgedKey.hasPrefix(SettingsSync.keyPrefix))
        #expect(!SafetyDisclaimer.acknowledgedDateKey.hasPrefix(SettingsSync.keyPrefix))
    }

    @Test("Shown only over a live workout that hasn't been acknowledged")
    func whenToShow() throws {
        let workout = try #require(makeProgram().nextWorkout)
        let disclaimer = SafetyDisclaimer(defaults: freshDefaults())
        #expect(!disclaimer.shouldShow(for: workout, isReadOnly: false), "planned")
        workout.startAndCascade()
        #expect(disclaimer.shouldShow(for: workout, isReadOnly: false))
        #expect(!disclaimer.shouldShow(for: workout, isReadOnly: true), "opened from history")
        disclaimer.acknowledge()
        #expect(!disclaimer.shouldShow(for: workout, isReadOnly: false))
    }

    @Test("Acknowledging stores the flag and when, and it's remembered next launch")
    func acknowledgingStores() {
        let defaults = freshDefaults()
        let disclaimer = SafetyDisclaimer(defaults: defaults)
        #expect(!disclaimer.isAcknowledged)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        disclaimer.acknowledge(at: date)
        #expect(disclaimer.isAcknowledged)
        #expect(defaults.bool(forKey: SafetyDisclaimer.acknowledgedKey))
        #expect(defaults.object(forKey: SafetyDisclaimer.acknowledgedDateKey) as? Date == date)
        #expect(SafetyDisclaimer(defaults: defaults).isAcknowledged)
    }

    @Test("A launch that forces it shown or skipped remembers nothing")
    func fixedForLaunch() {
        let shown = SafetyDisclaimer(defaults: nil, isAcknowledged: false)
        shown.acknowledge()
        #expect(shown.isAcknowledged)
        #expect(!SafetyDisclaimer(defaults: nil, isAcknowledged: false).isAcknowledged)
    }

    // MARK: Screen

    @Test("Shows when the first workout starts; I Understand stores it and leaves the workout untouched")
    func showsOnFirstStart() async throws {
        let program = try makeProgram()
        let workout = try #require(program.nextWorkout)
        workout.startAndCascade()
        try container.mainContext.save()
        let before = snapshot(of: workout)
        let defaults = freshDefaults()
        let disclaimer = SafetyDisclaimer(defaults: defaults)

        let screen = try await HostedView(session(program, disclaimer: disclaimer))
        defer { screen.close() }
        #expect(await screen.waitUntil { screen.contains("Before You Lift") }, "\(screen.labels)")
        #expect(screen.contains("Stop right away if you feel pain, dizziness, or shortness of breath."))
        #expect(snapshot(of: workout) == before)
        #expect(!container.mainContext.hasChanges)

        #expect(await screen.tap("I Understand", settleFor: .milliseconds(800)))
        #expect(await screen.waitUntil { !screen.contains("Before You Lift") }, "\(screen.labels)")
        #expect(defaults.bool(forKey: SafetyDisclaimer.acknowledgedKey))
        #expect(snapshot(of: workout) == before)
        #expect(!container.mainContext.hasChanges)
        // The workout underneath is still there to log.
        #expect(screen.contains("Set 1 weight"), "\(screen.labels)")
    }

    @Test("Doesn't show once acknowledged")
    func hiddenOnceAcknowledged() async throws {
        let program = try makeProgram()
        let workout = try #require(program.nextWorkout)
        workout.startAndCascade()
        let defaults = freshDefaults()
        SafetyDisclaimer(defaults: defaults).acknowledge()

        let screen = try await HostedView(session(program, disclaimer: SafetyDisclaimer(defaults: defaults)))
        defer { screen.close() }
        await screen.settle(.milliseconds(800))
        #expect(!screen.contains("Before You Lift"))
        #expect(screen.contains("Set 1 weight"), "\(screen.labels)")
    }

    // MARK: Helpers

    private struct WorkoutSnapshot: Equatable {
        let status: Status
        let startedAt: Date?
        let sets: [String]
    }

    private func snapshot(of workout: Workout) -> WorkoutSnapshot {
        WorkoutSnapshot(
            status: workout.status,
            startedAt: workout.startedAt,
            sets: workout.workoutExercises.flatMap(\.workoutSets).map {
                "\($0.status) \(String(describing: $0.weightTenthsPounds)) \(String(describing: $0.reps))"
            }
        )
    }

    private func session(_ program: Program, disclaimer: SafetyDisclaimer) -> some View {
        let router = ProgramsRouter()
        return NavigationStack {
            ProgramSessionView(program: program)
        }
        .environment(router)
        .environment(\.safetyDisclaimer, disclaimer)
        .modelContainer(container)
    }

    private func makeProgram() throws -> Program {
        let context = container.mainContext
        let exercise = Exercise(
            exerciseName: "Bench",
            exerciseEquipment: .barbell,
            primaryMuscleFocus: .chest,
            minReps: 6,
            maxReps: 12
        )
        context.insert(exercise)
        let template = TemplateProgram(templateName: "Test", workoutsPerWeek: 1, templateMuscleFocus: [.chest])
        template.addTemplateWorkout().addTemplateExercise(exercise: exercise)
        context.insert(template)
        let program = Program(programLengthWeeks: 2, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        try context.save()
        return program
    }
}
