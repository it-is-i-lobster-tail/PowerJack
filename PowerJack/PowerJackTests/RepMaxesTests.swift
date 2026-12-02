//
//  RepMaxesTests.swift
//  PowerJackTests
//
//  The header pill's sheet: best weight for each rep count, with estimates from the one-rep max.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
@Suite(.serialized)
struct RepMaxesTests {
    @Test("A set counts for every rep count up to its reps, and the rest are estimated from the max")
    func bestAndEstimated() {
        let maxes = RepMaxes(sets: [(225, 5), (185, 8), (200, 3)], oneRepMax: 270, repRange: 1...10)
        #expect(maxes.rows.map(\.reps) == Array(1...10))
        #expect(maxes.rows.prefix(8).map(\.pounds) == [225, 225, 225, 225, 225, 185, 185, 185])
        #expect(maxes.rows.prefix(8).allSatisfy { !$0.isEstimated })
        // 270 ÷ (1 + 9/30) = 207.7 and 270 ÷ (1 + 10/30) = 202.5, but never above the 8-rep best.
        #expect(maxes.rows.suffix(2).map(\.pounds) == [185, 185])
        #expect(maxes.rows.suffix(2).allSatisfy { $0.isEstimated })
        #expect(maxes.oneRepMax == 270)
    }

    @Test("Estimates round to the nearest 5 lb")
    func estimatesRound() {
        let maxes = RepMaxes(sets: [], oneRepMax: 300, repRange: 1...5)
        // 300, 300/1.0667 = 281.3, 300/1.1 = 272.7, 300/1.1333 = 264.7, 300/1.1667 = 257.1
        #expect(maxes.rows.map(\.pounds) == [300, 280, 275, 265, 255])
        #expect(maxes.rows.allSatisfy { $0.isEstimated })
        #expect(maxes.hasEstimates)
    }

    @Test("With no recent max the best set ever sets it, and the max is never below the heaviest lift")
    func fallbackMax() {
        #expect(RepMaxes(sets: [(200, 5)], oneRepMax: nil, repRange: 1...5).oneRepMax == 235)
        #expect(RepMaxes(sets: [(320, 1)], oneRepMax: 300, repRange: 1...3).oneRepMax == 320)
    }

    @Test("Only the rep range shows, though counts below it still cap the estimates")
    func onlyRepRange() {
        let maxes = RepMaxes(sets: [(185, 8)], oneRepMax: 270, repRange: 8...12)
        #expect(maxes.rows.map(\.reps) == Array(8...12))
        #expect(maxes.rows.first == RepMaxes.Row(reps: 8, pounds: 185, isEstimated: false))
        #expect(maxes.rows.dropFirst().allSatisfy { $0.isEstimated && $0.pounds <= 185 })
        #expect(maxes.oneRepMax == 270)
    }

    @Test("Nothing logged shows no rows")
    func empty() {
        let maxes = RepMaxes(sets: [], oneRepMax: nil, repRange: 1...12)
        #expect(maxes.oneRepMax == nil)
        #expect(maxes.rows.isEmpty)
    }

    @Test("Imported sets from the last 180 days count, and reps-only exercises have no rep maxes")
    func importedSets() throws {
        let container = PowerJackSeed.makeInMemoryContainer()
        let context = container.mainContext
        try ExerciseCatalog.seed(in: context)
        let deadlift = try #require(try context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.catalogID == "barbell-deadlift" })).first)
        let set = ImportedSet()
        set.exerciseKey = try #require(deadlift.syncKey)
        set.trainingDay = Self.day(daysAgo: 30)
        let old = ImportedSet()
        old.exerciseKey = set.exerciseKey
        old.trainingDay = Self.day(daysAgo: 200)
        old.reps = 3
        old.weightTenthsPounds = 4050
        context.insert(old)
        set.reps = 3
        set.weightTenthsPounds = 3150
        context.insert(set)

        let maxes = RepMaxes(for: deadlift, unit: .pounds)
        #expect(maxes.rows.map(\.reps) == Array(deadlift.repRange))
        #expect(maxes.rows.allSatisfy { $0.reps <= 3 ? ($0.pounds == 315 && !$0.isEstimated) : $0.isEstimated })
        #expect(maxes.oneRepMax == 345)
        #expect(RepMaxes.applies(to: deadlift))

        let pushUp = try #require(try context.fetch(FetchDescriptor<Exercise>()).first { $0.repsOnly })
        #expect(!RepMaxes.applies(to: pushUp))
    }

    private static func day(daysAgo: Int) -> String {
        let date = Date.now.addingTimeInterval(-Double(daysAgo) * 86_400)
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
