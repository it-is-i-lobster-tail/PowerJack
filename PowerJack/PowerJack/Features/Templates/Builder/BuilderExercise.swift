//
//  BuilderExercise.swift
//  PowerJack
//
//  A plain copy of an exercise with only what Build for Me reads, so the builder and its rules
//  run without SwiftData. The builder never changes an exercise.
//

import Foundation

struct BuilderExercise: Identifiable, Hashable, Sendable {
    enum Direction: Sendable {
        case push, pull
    }

    /// `StrengthLifts.key(for:)`: the catalog ID, or a key the lifter's own exercise keeps for good.
    let id: String
    let name: String
    let catalogID: String?
    let equipment: Equipment
    /// A named piece of its equipment kind, like a trap bar or the lifter's own, that not every gym has.
    let equipmentName: String?
    let primary: Muscle
    let secondaries: [Muscle]
    let fatigue: FatigueLevel
    let pattern: MovementPattern?
    /// Rest between sets: the fatigue level's, or the exercise's own rest time.
    let restSeconds: Int
    /// Bench or pull-up bar the lift needs, read from its name the way search reads it.
    let setups: Set<ExerciseFilters.Setup>
    /// How many times the lifter has done it, for ranking.
    let uses: Int
    /// Works more than its main muscle through more than one joint.
    let isCompound: Bool
    /// Loaded and multi-joint, so a Strength program can make it a priority lift (`StrengthLifts.isCompound`).
    let isStrengthMainLift: Bool
    /// Squat, hinge, push or pull, as the PowerJack engine reads it. Nil for single-joint work.
    let liftPattern: PowerJackPattern?
    /// The pattern it can be the PowerJack main lift of (`PowerJackExercise.isMainLiftEligible`).
    let powerJackMainPattern: PowerJackPattern?
    /// Catalog IDs of the built-ins it moves like: a built-in's own list, or the ones the lifter
    /// linked their own exercise to (`MovesLike`).
    let movesLike: [String]
    /// Joint movements it works as a main action, such as "shoulder.flexion", for a note's limits.
    let mainMovements: Set<String>

    init(
        id: String,
        name: String,
        catalogID: String? = nil,
        equipment: Equipment,
        equipmentName: String? = nil,
        primary: Muscle,
        secondaries: [Muscle] = [],
        fatigue: FatigueLevel,
        pattern: MovementPattern?,
        restSeconds: Int? = nil,
        uses: Int = 0,
        movesLike: [String] = [],
        actions: [JointAction] = []
    ) {
        self.id = id
        self.name = name
        self.catalogID = catalogID
        self.equipment = equipment
        self.equipmentName = equipmentName
        self.primary = primary
        self.secondaries = secondaries.sorted { $0.rawValue < $1.rawValue }
        self.fatigue = fatigue
        self.pattern = pattern
        self.restSeconds = restSeconds ?? Int(fatigue.restLength.defaultDuration.components.seconds)
        self.setups = Set(ExerciseFilters.Setup.allCases.filter { $0.isUsed(by: ExerciseQuery.words(name)) })
        self.uses = uses
        self.movesLike = movesLike
        mainMovements = Set(ExerciseStructure(actions: actions, pattern: nil).actions.filter { $0.value >= 1 }.keys)

        let traits = PowerJackExercise.traits(catalogID: catalogID, primary: primary, fatigue: fatigue)
        let powerJack = PowerJackExercise(
            id: AnyHashable(id),
            pattern: traits.0,
            multiJoint: traits.1,
            repsOnly: equipment == .bodyweight,
            addsToBodyweight: equipment == .loadableBodyweight,
            // Bands plan like loads but are never a main lift, as in `PowerJackExercise.init(_:)`.
            usesBands: equipment == .bands,
            isBarbell: equipment == .barbell,
            fatigue: fatigue,
            primary: primary,
            secondaries: secondaries
        )
        self.isCompound = traits.1 || secondaries.count >= 2
        // `StrengthLifts.isCompound`: reps-only lifts (bodyweight, bands) and loadable bodyweight stay accessories.
        self.isStrengthMainLift = ![.bodyweight, .bands, .loadableBodyweight].contains(equipment) && secondaries.count >= 2
        self.liftPattern = traits.0
        self.powerJackMainPattern = powerJack.isMainLiftEligible ? traits.0 : nil
    }

    init(_ exercise: Exercise, uses: Int = 0) {
        let entry = exercise.catalogID.flatMap { Self.catalogEntries[$0] }
        let ownMovesLike = entry == nil ? MovesLike.keys(of: exercise) : []
        self.init(
            id: StrengthLifts.key(for: exercise),
            name: exercise.exerciseName,
            catalogID: exercise.catalogID,
            equipment: exercise.equipment,
            equipmentName: exercise.customEquipmentName,
            primary: exercise.primaryMuscle,
            secondaries: exercise.secondaryMuscles,
            fatigue: exercise.fatigueLevel,
            pattern: entry?.profile.pattern ?? MovesLike.entry(ownMovesLike.first)?.profile.pattern ?? exercise.movementPattern,
            restSeconds: Int(exercise.restDuration.components.seconds),
            uses: uses,
            movesLike: entry?.movesLike ?? ownMovesLike.map { $0.replacingOccurrences(of: "catalog:", with: "") },
            // A built-in's own joint actions, or those of the built-ins an own lift moves like.
            actions: entry?.profile.actions ?? MovesLike.actions(of: ownMovesLike)
        )
    }

    init(_ entry: ExerciseCatalog.Entry) {
        self.init(
            id: entry.id,
            name: entry.name,
            catalogID: entry.id,
            equipment: entry.equipment,
            equipmentName: entry.equipmentName,
            primary: entry.primaryMuscle,
            secondaries: entry.secondaryMuscles,
            fatigue: entry.fatigueLevel,
            pattern: entry.profile.pattern,
            movesLike: entry.movesLike,
            actions: entry.profile.actions
        )
    }

    private static let catalogEntries = Dictionary(uniqueKeysWithValues: ExerciseCatalog.entries.map { ($0.id, $0) })

    /// The built-in exercises as they are seeded.
    static let catalog = ExerciseCatalog.entries.map { BuilderExercise($0) }
}

extension BuilderExercise {
    /// Low or Moderate single-joint work: what can share a superset.
    var isAccessory: Bool { !isCompound && fatigue != .high }

    /// A lift that wants warmup sets before it.
    var isBigLift: Bool { fatigue == .high || isStrengthMainLift }

    /// On free weights rather than a machine or cable, for Lean Toward.
    var isFreeWeight: Bool { Self.freeWeights.contains(equipment) }

    private static let freeWeights: Set<Equipment> = [.barbell, .dumbbell, .kettlebell, .bodyweight, .loadableBodyweight, .bands]

    /// The same lift on another day, or near enough: the same movement and main muscle on the same
    /// equipment, or a Moves Like link between them.
    func isVariant(of other: BuilderExercise) -> Bool {
        guard id != other.id else { return false }
        if movesLike.contains(other.id) || other.movesLike.contains(id) || !Set(movesLike).isDisjoint(with: other.movesLike) {
            return true
        }
        return pattern != nil && pattern == other.pattern && primary == other.primary && equipment == other.equipment
    }

    /// Pressing or pulling with the upper body, by movement pattern. Lifts with no pattern read from
    /// their main muscle.
    var direction: Direction? {
        switch pattern {
        case .horizontalPress, .overheadPress, .dip, .chestFly: .push
        case .verticalPull, .horizontalPull, .reverseFly, .facePull: .pull
        case nil: primary == .chest ? .push : primary == .back ? .pull : nil
        default: nil
        }
    }
}
