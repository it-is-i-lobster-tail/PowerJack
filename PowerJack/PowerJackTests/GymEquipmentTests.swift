//
//  GymEquipmentTests.swift
//  PowerJackTests
//
//  Equipment turned off in Settings: what an exercise needs, the builder's request, and the
//  exercise picker, which never suggests those lifts and lists them last in search.
//

import Foundation
import SwiftData
import SwiftUI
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

    @Test("The Equipment page's check turns a piece off and on, and machines have no Machine row")
    func equipmentPage() async throws {
        UserDefaults.standard.removeObject(forKey: EquipmentChoice.storageKey)
        defer { UserDefaults.standard.removeObject(forKey: EquipmentChoice.storageKey) }
        let screen = try await HostedView(NavigationStack { EquipmentList() }.modelContainer(container))
        defer { screen.close() }
        #expect(!screen.contains("Use Machine"), "\(screen.labels)")
        #expect(await screen.tap("Use Barbell"))
        #expect(!EquipmentChoice(stored: UserDefaults.standard.string(forKey: EquipmentChoice.storageKey) ?? "").isOn(.barbell))
        #expect(await screen.tap("Use Barbell"))
        #expect(EquipmentChoice(stored: UserDefaults.standard.string(forKey: EquipmentChoice.storageKey) ?? "").isOn(.barbell))
    }

    @Test("With machines off, turning one machine on leaves the others off")
    func oneMachineBackOn() async throws {
        var off = EquipmentChoice()
        off.toggle(.machine)
        UserDefaults.standard.set(off.stored, forKey: EquipmentChoice.storageKey)
        defer { UserDefaults.standard.removeObject(forKey: EquipmentChoice.storageKey) }
        let screen = try await HostedView(NavigationStack { EquipmentList() }.modelContainer(container))
        defer { screen.close() }
        await screen.scrollToBottom()
        #expect(await screen.tap("Use Hack Squat"), "\(screen.labels)")
        let gym = EquipmentChoice(stored: UserDefaults.standard.string(forKey: EquipmentChoice.storageKey) ?? "")
        #expect(gym.isOn(.machine) && gym.isOn(piece: "Hack Squat"))
        #expect(!gym.isOn(piece: "Belt Squat"))
    }
}
