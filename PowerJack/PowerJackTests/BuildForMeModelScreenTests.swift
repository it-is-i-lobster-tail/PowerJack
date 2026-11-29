//
//  BuildForMeModelScreenTests.swift
//  PowerJackTests
//
//  The Build for Me form with a stand-in model: the "Anything Else?" box shows only when the model
//  is there, its text reaches the prompts but is never stored, and building shows each day.
//

import Foundation
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import PowerJack

@MainActor
@Suite(.serialized)
struct BuildForMeModelScreenTests {
    private let container: ModelContainer

    init() throws {
        container = PowerJackSeed.makeInMemoryContainer()
        try ExerciseCatalog.seed(in: container.mainContext)
        UserDefaults.standard.removeObject(forKey: TemplateType.selectionKey)
        UserDefaults.standard.removeObject(forKey: EquipmentChoice.storageKey)
    }

    /// Plans the standard split and picks the first three lines of each list.
    private func standIn(dayDelay: Duration = .zero) -> StandInTemplateModel {
        let model = StandInTemplateModel()
        model.week = { _ in ModelWeekPlan(name: "Mine", days: []) }
        model.day = { _ in
            if dayDelay > .zero { try await Task.sleep(for: dayDelay) }
            return [1, 2, 3]
        }
        return model
    }

    private func form(_ model: any TemplateModel) async throws -> HostedView {
        try await HostedView(
            NavigationStack { BuildForMeView(type: .hypertrophy, onSave: {}) }
                .modelContainer(container)
                .environment(\.templateModel, model)
        )
    }

    @Test("The Anything Else box shows only when the model is available, and the form prewarms it")
    func boxOnlyWithModel() async throws {
        let model = standIn()
        let with = try await form(model)
        #expect(with.contains("Anything else"), "\(with.labels)")
        #expect(model.prewarmed)
        with.close()

        let without = try await form(MissingTemplateModel())
        defer { without.close() }
        #expect(!without.contains("Anything else"), "\(without.labels)")
    }

    @Test("The note reaches the model but is never stored, in settings or the template")
    func noteNeverStored() async throws {
        let model = standIn()
        let screen = try await form(model)
        defer { screen.close() }
        let marker = "Zebraquokka"
        // The box grows with its text, so it's a text view rather than a field.
        let box = try #require(Self.textView(in: screen.window))
        box.becomeFirstResponder()
        box.insertText("\(marker) wants more upper chest and no overhead pressing")
        await screen.settle()
        #expect(screen.contains("9 of 50 words"), "\(screen.labels)")

        await screen.dismissKeyboard()
        #expect(await screen.tap("Build", settleFor: .milliseconds(800)), "\(screen.labels)")
        #expect(await screen.waitUntil(timeout: .seconds(10)) { screen.contains("Save Template") }, "\(screen.labels)")
        await screen.tap("Save Template", settleFor: .milliseconds(800))

        #expect(model.prompts.contains { $0.prompt.contains(marker) })
        let saved = try container.mainContext.fetch(FetchDescriptor<TemplateProgram>())
        #expect(saved.count == 1)
        #expect(saved.allSatisfy { !$0.templateName.contains(marker) })
        let stored = UserDefaults.standard.dictionaryRepresentation().values.map { "\($0)" }
        #expect(!stored.contains { $0.contains(marker) })
    }

    private static func textView(in view: UIView) -> UITextView? {
        if let textView = view as? UITextView, textView.isEditable { return textView }
        return view.subviews.lazy.compactMap { textView(in: $0) }.first
    }

    @Test("The review says what the note ruled out, or that it couldn't all be kept")
    func noteLineOnReview() async throws {
        let note = "No overhead pressing. No " + Equipment.allCases.map(\.displayName).joined(separator: ", no ")
        for (reading, expected) in [
            ([ModelAvoidItem(words: "overhead pressing", value: "move.overheadPress")], "From your note: no overhead press"),
            (Equipment.allCases.map { ModelAvoidItem(words: $0.displayName, value: "equipment.\($0.rawValue)") }, "Your note rules out too much"),
        ] {
            let model = standIn()
            model.avoid = { _ in reading }
            let screen = try await form(model)
            let box = try #require(Self.textView(in: screen.window))
            box.becomeFirstResponder()
            box.insertText(note)
            await screen.dismissKeyboard()
            #expect(await screen.tap("Build", settleFor: .milliseconds(800)), "\(screen.labels)")
            #expect(await screen.waitUntil(timeout: .seconds(10)) { screen.label(startingWith: expected) != nil }, "\(screen.labels)")
            screen.close()
        }
    }

    @Test("Building shows which day the model is picking, with Cancel")
    func dayProgress() async throws {
        let screen = try await form(standIn(dayDelay: .milliseconds(400)))
        defer { screen.close() }
        #expect(await screen.tap("Build", settleFor: .milliseconds(100)), "\(screen.labels)")
        #expect(await screen.waitUntil(timeout: .seconds(5)) { screen.contains("Day 2 of 4") }, "\(screen.labels)")
        #expect(screen.contains("Cancel"))
        await screen.tap("Cancel", settleFor: .milliseconds(500))
        #expect(await screen.waitUntil { screen.contains("Build") && !screen.contains("Cancel") }, "\(screen.labels)")
        #expect(!screen.contains("Save Template"))
    }
}
