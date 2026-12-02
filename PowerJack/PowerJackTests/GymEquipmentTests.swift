//
//  GymEquipmentTests.swift
//  PowerJackTests
//
//  Equipment turned off in Settings: what an exercise needs, the builder's request, and the
//  exercise picker, which never suggests those lifts and lists them last in search.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
@Suite(.serialized)
struct GymEquipmentTests {
    private let container: ModelContainer

    init() throws {
        container = PowerJackSeed.makeInMemoryContainer()
        try ExerciseCatalog.seed(in: container.mainContext)
    }

    private func exercise(_ id: String) throws -> Exercise {
        try #require(try container.mainContext.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.catalogID == id })).first)
    }

    @Test("An exercise needs its type, its named piece and any bench it uses")
    func offItems() throws {
        var gym = EquipmentChoice()
        gym.toggle(piece: "Belt Squat")
        gym.toggle(.bench)
        #expect(gym.offItems(for: try exercise("belt-squat")) == [.piece("Belt Squat")])
        #expect(gym.offItems(for: try exercise("barbell-bench-press")) == [.setup(.bench)])
        #expect(gym.allows(try exercise("barbell-back-squat")))

        gym.toggle(.machine)
        #expect(gym.offItems(for: try exercise("belt-squat")) == [.kind(.machine), .piece("Belt Squat")])
    }

    @Test("Leg press turned off stays off with machines on, and an allowed lift comes back")
    func request() throws {
        var choices = BuildForMeChoices(type: .hypertrophy)
        choices.equipment.toggle(.legPress)
        choices.equipment.toggle(piece: "Belt Squat")
        let legPress = BuilderExercise(try exercise("leg-press"))
        let beltSquat = BuilderExercise(try exercise("belt-squat"))
        #expect(!choices.request.allows(legPress))
        #expect(!choices.request.allows(beltSquat))

        choices.allowedLifts = [beltSquat.id]
        #expect(choices.request.allows(beltSquat))
        #expect(!choices.request.excluding([beltSquat.id]).allows(beltSquat))
    }

    @Test("Search lists lifts on equipment that's off last; Change never suggests them")
    func picker() throws {
        let exercises = try container.mainContext.fetch(FetchDescriptor<Exercise>())
        let index = ExerciseSearch.Index(exercises.map(ExerciseSearch.Document.init), encoder: nil)
        var gym = EquipmentChoice()
        gym.toggle(piece: "Belt Squat")
        let beltSquat = try exercise("belt-squat")

        let search = ExercisePickerResults(exercises: exercises, index: index, query: "belt squat", muscles: [], mode: .add, gym: gym)
        #expect(search.matches.contains(beltSquat))
        #expect(search.matches.last === beltSquat)

        let change = ExercisePickerResults(exercises: exercises, index: index, query: "", muscles: [],
                                           mode: .change(try exercise("hack-squat")), gym: gym)
        #expect(!change.matches.contains(beltSquat))
        #expect(change.others.last === beltSquat)

        let allowed = ExercisePickerResults(exercises: exercises, index: index, query: "", muscles: [],
                                            mode: .change(try exercise("hack-squat")), gym: gym,
                                            allowedLifts: [StrengthLifts.key(for: beltSquat)])
        #expect(allowed.matches.contains(beltSquat))
    }
}
