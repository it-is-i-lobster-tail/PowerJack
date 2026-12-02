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
        let maxes = RepMaxes(sets: [(225, 5), (185, 8), (200, 3)], oneRepMax: 270, topReps: 10)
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
        let maxes = RepMaxes(sets: [], oneRepMax: 300, topReps: 5)
        // 300, 300/1.0667 = 281.3, 300/1.1 = 272.7, 300/1.1333 = 264.7, 300/1.1667 = 257.1
        #expect(maxes.rows.map(\.pounds) == [300, 280, 275, 265, 255])
        #expect(maxes.rows.allSatisfy { $0.isEstimated })
        #expect(maxes.hasEstimates)
    }

    @Test("With no recent max the best set ever sets it, and the max is never below the heaviest lift")
    func fallbackMax() {
        #expect(RepMaxes(sets: [(200, 5)], oneRepMax: nil, topReps: 5).oneRepMax == 235)
        #expect(RepMaxes(sets: [(320, 1)], oneRepMax: 300, topReps: 3).oneRepMax == 320)
    }

    @Test("Nothing logged shows no rows")
    func empty() {
        let maxes = RepMaxes(sets: [], oneRepMax: nil, topReps: 12)
        #expect(maxes.oneRepMax == nil)
        #expect(maxes.rows.isEmpty)
    }

    @Test("Imported sets count, and reps-only exercises have no rep maxes")
    func importedSets() throws {
        let container = PowerJackSeed.makeInMemoryContainer()
        let context = container.mainContext
        try ExerciseCatalog.seed(in: context)
        let deadlift = try #require(try context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.catalogID == "barbell-deadlift" })).first)
        let set = ImportedSet()
        set.exerciseKey = try #require(deadlift.syncKey)
        set.trainingDay = "2020-01-01"
        set.reps = 3
        set.weightTenthsPounds = 3150
        context.insert(set)

        let maxes = RepMaxes(for: deadlift, unit: .pounds)
        #expect(maxes.rows.first == RepMaxes.Row(reps: 1, pounds: 315, isEstimated: false))
        #expect(maxes.rows[2] == RepMaxes.Row(reps: 3, pounds: 315, isEstimated: false))
        #expect(maxes.rows[3].isEstimated)
        #expect(RepMaxes.applies(to: deadlift))

        let pushUp = try #require(try context.fetch(FetchDescriptor<Exercise>()).first { $0.repsOnly })
        #expect(!RepMaxes.applies(to: pushUp))
    }
}
