//
//  AgeGateTests.swift
//  PowerJackTests
//
//  PowerJack is for adults: where the law requires it, the screens open only once iOS says the
//  lifter is 18 or older, and the training data loads the same whatever the answer.
//

import DeclaredAgeRange
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import PowerJack

@MainActor
struct AgeGateTests {
    /// Gives each answer in turn and counts the questions.
    private final class FakeAgeCheck: AgeChecking {
        let law: AgeRequirement
        var answers: [AgeCheck]
        var lawChecks = 0
        var asked = 0

        init(law: AgeRequirement = .eligible(requiresAgeRange: true), _ answers: AgeCheck...) {
            self.law = law
            self.answers = answers
        }

        func requirement() async -> AgeRequirement {
            lawChecks += 1
            return law
        }

        func ask(minimumAge: Int) async -> AgeCheck {
            #expect(minimumAge == 18)
            asked += 1
            return answers.count > 1 ? answers.removeFirst() : answers[0]
        }
    }

    private struct CheckFailed: Error {}

    private func freshDefaults() -> UserDefaults {
        let name = "AgeGateTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    // MARK: Rules

    @Test("18 or older opens the app; under 18, declining or no answer keep it covered")
    func decisions() {
        #expect(AgeGateDecision.state(for: .adult) == .allowed)
        #expect(AgeGateDecision.state(for: .minor) == .blocked(.underage))
        #expect(AgeGateDecision.state(for: .declined) == .blocked(.declined))
        #expect(AgeGateDecision.state(for: .unavailable) == .blocked(.unavailable))
    }

    @Test("Try Again shows only where asking again can change the answer")
    func tryAgain() {
        #expect(!AgeBlockReason.underage.canTryAgain)
        #expect(AgeBlockReason.declined.canTryAgain)
        #expect(AgeBlockReason.unavailable.canTryAgain)
    }

    @Test("Age is asked only where the law requires it")
    func whenToAsk() {
        #expect(!AgeGateDecision.mustAsk(.notEligible))
        #expect(!AgeGateDecision.mustAsk(.unknown))
        #expect(!AgeGateDecision.mustAsk(.eligible(requiresAgeRange: false)))
        #expect(AgeGateDecision.mustAsk(.eligible(requiresAgeRange: true)))
    }

    // MARK: Reading the requirement from iOS

    @Test("Not eligible doesn't look up the required features")
    func readNotEligible() async {
        let requirement = await AgeRequirement.read(eligible: { false }, requiredFeatures: {
            Issue.record("Features read while not eligible")
            return []
        })
        #expect(requirement == .notEligible)
    }

    @Test("Eligible reads whether Declared Age Range is among the required features")
    func readEligible() async {
        let required = await AgeRequirement.read(eligible: { true }, requiredFeatures: { [.declaredAgeRangeRequired] })
        #expect(required == .eligible(requiresAgeRange: true))
        let other = await AgeRequirement.read(
            eligible: { true }, requiredFeatures: { [.significantAppChangeRequiresParentalConsent] }
        )
        #expect(other == .eligible(requiresAgeRange: false))
    }

    @Test("A check that throws counts as unknown")
    func readThrows() async {
        #expect(await AgeRequirement.read(eligible: { throw CheckFailed() }, requiredFeatures: { [] }) == .unknown)
        #expect(await AgeRequirement.read(eligible: { true }, requiredFeatures: { throw CheckFailed() }) == .unknown)
    }

    @Test("A check that hangs counts as unknown once the timeout passes")
    func readTimesOut() async {
        let started = ContinuousClock.now
        let requirement = await AgeRequirement.read(timeout: .milliseconds(200), eligible: {
            try await Task.sleep(for: .seconds(30))
            return true
        }, requiredFeatures: { [.declaredAgeRangeRequired] })
        #expect(requirement == .unknown)
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    // MARK: The gate

    @Test("Where the law doesn't require it, the app stays open, nothing is asked and nothing is saved")
    func notRequired() async {
        for law in [AgeRequirement.notEligible, .unknown, .eligible(requiresAgeRange: false)] {
            let defaults = freshDefaults()
            let fake = FakeAgeCheck(law: law, .minor)
            let gate = AgeGate(defaults: defaults)
            await gate.check(with: fake)
            #expect(gate.state == .allowed)
            #expect(fake.asked == 0)
            #expect(defaults.object(forKey: AgeGate.passedKey) == nil)
        }
    }

    @Test("A yes is remembered, so the next launch opens without checking again")
    func passIsRemembered() async {
        let defaults = freshDefaults()
        await AgeGate(defaults: defaults).check(with: FakeAgeCheck(.adult))
        #expect(defaults.bool(forKey: AgeGate.passedKey))

        let fake = FakeAgeCheck(.unavailable)
        let next = AgeGate(defaults: defaults)
        await next.check(with: fake)
        #expect(next.state == .allowed)
        #expect(fake.lawChecks == 0)
        #expect(fake.asked == 0)
    }

    @Test("Declining, under 18 and no answer are never remembered")
    func blocksAreNotRemembered() async {
        for answer in [AgeCheck.minor, .declined, .unavailable] {
            let defaults = freshDefaults()
            let gate = AgeGate(defaults: defaults)
            await gate.check(with: FakeAgeCheck(answer))
            #expect(gate.state == AgeGateDecision.state(for: answer))
            #expect(defaults.object(forKey: AgeGate.passedKey) == nil)
        }
    }

    @Test("Try Again after declining asks once more and opens on a yes")
    func retryAfterDeclining() async {
        let fake = FakeAgeCheck(.declined, .adult)
        let gate = AgeGate(defaults: freshDefaults())
        await gate.check(with: fake)
        #expect(gate.state == .blocked(.declined))
        await gate.check(with: fake)
        #expect(gate.state == .allowed)
        #expect(fake.asked == 2)
        #expect(fake.lawChecks == 1)
    }

    @Test("Unit tests and previews never ask iOS")
    func testsSkipTheSheet() {
        #expect(AgeGate.fixedAnswer == .adult)
    }

    @Test("The gate covers the screens without touching the store, and opens them on a yes")
    func storeIsUntouched() async throws {
        let store = PowerJackStore(inMemory: true)
        let container = try #require(store.container)
        let context = container.mainContext
        context.insert(Exercise(
            exerciseName: "Age Gate Press", exerciseEquipment: .barbell, primaryMuscleFocus: .chest, userCreated: true
        ))
        try context.save()
        let exercisesBefore = try context.fetchCount(FetchDescriptor<Exercise>())

        let fake = FakeAgeCheck(.declined, .adult)
        let screen = try await HostedView(
            AgeGated(gate: AgeGate(defaults: freshDefaults()), checker: fake) {
                PowerJackAppContent()
            }
            .environment(store)
        )
        defer { screen.close() }

        #expect(await screen.waitUntil { screen.contains("PowerJack is for adults") }, "\(screen.labels)")
        #expect(!screen.contains("My Programs"), "\(screen.labels)")
        #expect(store.container === container)
        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == exercisesBefore)

        #expect(await screen.tap("Try Again"), "\(screen.labels)")
        #expect(await screen.waitUntil { screen.contains("My Programs") }, "\(screen.labels)")
        #expect(store.container === container)
        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == exercisesBefore)
        #expect(fake.asked == 2)
    }

    @Test("Under 18 shows no Try Again")
    func underageHasNoButton() async throws {
        let screen = try await HostedView(
            AgeGated(gate: AgeGate(defaults: freshDefaults()), checker: FakeAgeCheck(.minor)) { Text("App") }
        )
        defer { screen.close() }
        #expect(await screen.waitUntil { screen.contains("You must be 18 or older to use PowerJack.") }, "\(screen.labels)")
        #expect(!screen.contains("Try Again"))
        #expect(!screen.contains("App"))
    }
}
