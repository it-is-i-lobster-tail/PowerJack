//
//  StandInTemplateModel.swift
//  PowerJackTests
//
//  A stand-in for the on-device model, so Build for Me's model layer runs in CI. Each answer is
//  a closure over the prompt, and every prompt is recorded.
//

import Foundation
@testable import PowerJack

@MainActor
final class StandInTemplateModel: TemplateModel {
    var isAvailable = true
    var contextSize = 4_096
    var counts: ((String) -> Int?) = { _ in nil }
    var week: (String) async throws -> ModelWeekPlan = { _ in ModelWeekPlan(name: "", days: []) }
    var day: (String) async throws -> [Int] = { _ in [] }
    var weekPicks: (String) async throws -> [[Int]] = { _ in [] }
    var avoid: (String) async throws -> [ModelAvoidItem] = { _ in [] }

    private(set) var prompts: [(kind: String, prompt: String)] = []
    private(set) var prewarmed = false

    func prewarm() { prewarmed = true }

    func tokenCount(_ prompt: String) async -> Int? { counts(prompt) }

    func planWeek(_ prompt: String) async throws -> ModelWeekPlan {
        prompts.append(("week", prompt))
        return try await week(prompt)
    }

    func readAvoid(_ prompt: String) async throws -> [ModelAvoidItem] {
        prompts.append(("note limits", prompt))
        return try await avoid(prompt)
    }

    func pickDay(_ prompt: String) async throws -> [Int] {
        prompts.append(("day", prompt))
        return try await day(prompt)
    }

    func pickWeek(_ prompt: String) async throws -> [[Int]] {
        prompts.append(("week picks", prompt))
        return try await weekPicks(prompt)
    }

    /// The numbered list in a prompt: each line's main muscle.
    static func listMuscles(_ prompt: String) -> [String] {
        prompt.split(separator: "\n").compactMap { line in
            guard let dot = line.firstIndex(of: "."), Int(line[..<dot]) != nil else { return nil }
            let parts = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            return parts.count >= 3 ? parts[2] : nil
        }
    }
}

/// A model that isn't there, as on a phone without Apple Intelligence.
@MainActor
final class MissingTemplateModel: TemplateModel {
    var isAvailable: Bool { false }
    var contextSize: Int { 4_096 }
    func prewarm() {}
    func tokenCount(_ prompt: String) async -> Int? { nil }
    func planWeek(_ prompt: String) async throws -> ModelWeekPlan { throw CancellationError() }
    func readAvoid(_ prompt: String) async throws -> [ModelAvoidItem] { throw CancellationError() }
    func pickDay(_ prompt: String) async throws -> [Int] { throw CancellationError() }
    func pickWeek(_ prompt: String) async throws -> [[Int]] { throw CancellationError() }
}
