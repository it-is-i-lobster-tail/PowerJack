//
//  PowerJackRoles.swift
//  PowerJack
//
//  Reads main lifts, slot roles and heavy / volume tags from the week's exercises (R1.1, R1.2).
//  The engine never picks, adds or reorders exercises: the template decides.
//

import Foundation

enum PowerJackPattern {
    case squat, hinge, horizontalPush, verticalPush, horizontalPull, verticalPull

    var canBeMainLift: Bool {
        switch self {
        case .squat, .hinge, .horizontalPush, .verticalPush: true
        case .horizontalPull, .verticalPull: false
        }
    }
}

/// What the engine needs to know about an exercise, detached from SwiftData.
struct PowerJackExercise: Equatable {
    var id: AnyHashable
    var pattern: PowerJackPattern?
    var multiJoint: Bool
    var repsOnly: Bool
    /// Weighted pull-ups and dips: loads are added to the body, starting from 0.
    var addsToBodyweight: Bool = false
    var assisted: Bool = false
    /// Bands: plans move up a band like a weight, but there's no real load to estimate a max from.
    var usesBands: Bool = false
    var isBarbell: Bool = false
    var fatigue: FatigueLevel
    var primary: Muscle
    var secondaries: [Muscle] = []

    var isMainLiftEligible: Bool {
        // Percentages of a loadable bodyweight lift's added weight mean little without the lifter's bodyweight.
        multiJoint && (pattern?.canBeMainLift ?? false) && !repsOnly && !addsToBodyweight && !assisted && !usesBands
    }
}

extension PowerJackExercise {
    /// What the role picker needs to know about `exercise`.
    init(_ exercise: Exercise) {
        let traits = Self.traits(catalogID: exercise.catalogID, primary: exercise.primaryMuscle, fatigue: exercise.fatigueLevel)
        self.init(
            id: AnyHashable(ObjectIdentifier(exercise)),
            pattern: traits.0,
            multiJoint: traits.1,
            // A band exercise plans its bands as loads, and never as a main lift.
            repsOnly: exercise.repsOnly && !exercise.usesBands,
            addsToBodyweight: exercise.addsToBodyweight,
            usesBands: exercise.usesBands,
            isBarbell: exercise.equipment == .barbell,
            fatigue: exercise.fatigueLevel,
            primary: exercise.primaryMuscle,
            secondaries: exercise.secondaryMuscles
        )
    }

    /// Library fields the catalog doesn't store yet, keyed by its permanent IDs. Custom exercises
    /// fall back to R1.1's reading of the primary muscle and fatigue level.
    static func traits(catalogID: String?, primary: Muscle, fatigue: FatigueLevel) -> (PowerJackPattern?, Bool) {
        if let catalogID, catalogIDs.contains(catalogID) {
            // Catalog exercises not listed below are single-joint work.
            return catalogTraits[catalogID] ?? (nil, false)
        }
        let pattern: PowerJackPattern? = switch primary {
        case .quads: .squat
        case .hamstrings, .glutes: .hinge
        case .chest: .horizontalPush
        case .shoulders: .verticalPush
        case .back: .horizontalPull
        default: nil
        }
        return (pattern, fatigue == .high)
    }

    private static let catalogTraits: [String: (PowerJackPattern?, Bool)] = [
        "lateral-lunge": (.squat, true),
        "split-squat": (.squat, true),
        "single-leg-romanian-deadlift": (.hinge, true),
        "machine-chest-press": (.horizontalPush, true),
        "barbell-good-morning": (.hinge, true),
        "reverse-lunge": (.squat, true),
        "kettlebell-swing": (.hinge, true),
        "trap-bar-deadlift": (.hinge, true),
        "dumbbell-arnold-press": (.verticalPush, true),
        "burpee": (nil, true),
        "mountain-climber": (nil, true),
        "ab-wheel-rollout": (nil, true),
        "barbell-back-squat": (.squat, true),
        "barbell-front-squat": (.squat, true),
        "goblet-squat": (.squat, true),
        "dumbbell-goblet-squat": (.squat, true),
        "dumbbell-bulgarian-split-squat": (.squat, true),
        "dumbbell-walking-lunge": (.squat, true),
        "leg-press": (.squat, true),
        "smith-machine-squat": (.squat, true),
        "hack-squat": (.squat, true),
        "barbell-deadlift": (.hinge, true),
        "barbell-romanian-deadlift": (.hinge, true),
        "dumbbell-romanian-deadlift": (.hinge, true),
        "barbell-hip-thrust": (.hinge, true),
        "smith-machine-hip-thrust": (.hinge, true),
        "glute-bridge": (.hinge, true),
        "barbell-bench-press": (.horizontalPush, true),
        "incline-barbell-bench-press": (.horizontalPush, true),
        "dumbbell-bench-press": (.horizontalPush, true),
        "incline-dumbbell-bench-press": (.horizontalPush, true),
        "push-up": (.horizontalPush, true),
        "close-grip-bench-press": (.horizontalPush, true),
        "barbell-overhead-press": (.verticalPush, true),
        "dumbbell-shoulder-press": (.verticalPush, true),
        "dip": (.verticalPush, true),
        "weighted-dip": (.verticalPush, true),
        "barbell-row": (.horizontalPull, true),
        "seated-cable-row": (.horizontalPull, true),
        "one-arm-dumbbell-row": (.horizontalPull, true),
        "chest-supported-dumbbell-row": (.horizontalPull, true),
        "pull-up": (.verticalPull, true),
        "chin-up": (.verticalPull, true),
        "weighted-pull-up": (.verticalPull, true),
        "lat-pulldown": (.verticalPull, true),
        "smith-machine-bench-press": (.horizontalPush, true),
        "smith-machine-incline-bench-press": (.horizontalPush, true),
        "smith-machine-close-grip-bench-press": (.horizontalPush, true),
        "smith-machine-shoulder-press": (.verticalPush, true),
        "smith-machine-row": (.horizontalPull, true),
        "smith-machine-romanian-deadlift": (.hinge, true),
        "smith-machine-front-squat": (.squat, true),
        "smith-machine-split-squat": (.squat, true),
        "smith-machine-bulgarian-split-squat": (.squat, true),
        "smith-machine-reverse-lunge": (.squat, true),
        // Compound lifts added with the expanded catalog.
        "decline-barbell-bench-press": (.horizontalPush, true),
        "dumbbell-floor-press": (.horizontalPush, true),
        "incline-push-up": (.horizontalPush, true),
        "inverted-row": (.horizontalPull, true),
        "pendlay-row": (.horizontalPull, true),
        "machine-high-row": (.horizontalPull, true),
        "neutral-grip-lat-pulldown": (.verticalPull, true),
        "machine-shoulder-press": (.verticalPush, true),
        "single-arm-kettlebell-press": (.verticalPush, true),
        "sumo-deadlift": (.hinge, true),
        "barbell-box-squat": (.squat, true),
        "dumbbell-step-up": (.squat, true),
        "kettlebell-deadlift": (.hinge, true),
        "single-leg-glute-bridge": (.hinge, true),
        // Belt squat, landmine and the other added lifts.
        "single-arm-cable-row": (.horizontalPull, true),
        "t-bar-row": (.horizontalPull, true),
        "landmine-row": (.horizontalPull, true),
        "barbell-seal-row": (.horizontalPull, true),
        "rack-pull": (.hinge, true),
        "landmine-press": (.verticalPush, true),
        "barbell-push-press": (.verticalPush, true),
        "pike-push-up": (.verticalPush, true),
        "bench-dip": (.verticalPush, true),
        "belt-squat": (.squat, true),
        "safety-squat-bar-squat": (.squat, true),
        "dumbbell-hip-thrust": (.hinge, true),
        "barbell-glute-bridge": (.hinge, true),
        "barbell-reverse-lunge": (.squat, true),
        // Grip variants keep the compound role of their parent lift.
        "close-grip-push-up": (.horizontalPush, true),
        "wide-grip-push-up": (.horizontalPush, true),
        "diamond-push-up": (.horizontalPush, true),
        "close-grip-pull-up": (.verticalPull, true),
        "wide-grip-pull-up": (.verticalPull, true),
        "neutral-grip-pull-up": (.verticalPull, true),
        "wide-grip-bench-press": (.horizontalPush, true),
        "close-grip-incline-bench-press": (.horizontalPush, true),
        "neutral-grip-dumbbell-bench-press": (.horizontalPush, true),
        "neutral-grip-incline-dumbbell-press": (.horizontalPush, true),
        "neutral-grip-dumbbell-shoulder-press": (.verticalPush, true),
        "neutral-grip-machine-chest-press": (.horizontalPush, true),
        "wide-grip-smith-machine-bench-press": (.horizontalPush, true),
        "cable-chest-press": (.horizontalPush, true),
        "single-arm-cable-chest-press": (.horizontalPush, true),
        "close-grip-lat-pulldown": (.verticalPull, true),
        "wide-grip-lat-pulldown": (.verticalPull, true),
        "underhand-lat-pulldown": (.verticalPull, true),
        "single-arm-lat-pulldown": (.verticalPull, true),
        "close-grip-cable-row": (.horizontalPull, true),
        "wide-grip-cable-row": (.horizontalPull, true),
        "cable-upright-row": (nil, true),
        "band-row": (.horizontalPull, true),
        "band-chest-press": (.horizontalPush, true),
        "band-face-pull": (.horizontalPull, true),
    ]

    private static let catalogIDs = Set(ExerciseCatalog.entries.map(\.id))
}

enum PowerJackRole: Equatable {
    case main, secondary, accessory
}

/// A main-lift slot's place in its lift's week (R1.2, R4.6).
enum PowerJackTag: String, Equatable {
    /// Heavy reps: an H slot or a TOP entry.
    case heavy
    /// Volume reps: a V slot or a BACK entry.
    case volume
    /// A once-a-week entry: its first working set is the TOP set, the rest are BACK sets.
    case topAndBack
}

struct PowerJackSlotRole: Equatable {
    var role: PowerJackRole
    var tag: PowerJackTag?
}

enum PowerJackRoles {
    /// A week has at most this many main lifts, one per pattern (R1.1).
    static let mainLiftsMax = 4

    /// Roles and tags for every slot, in the week's workout and entry order.
    static func assign(_ workouts: [[PowerJackExercise]]) -> [[PowerJackSlotRole]] {
        let slots = workouts.joined()
        var mainLifts: [PowerJackExercise] = []
        for exercise in slots where exercise.isMainLiftEligible
            && !mainLifts.contains(where: { $0.pattern == exercise.pattern })
            && mainLifts.count < mainLiftsMax {
            mainLifts.append(exercise)
        }
        let mainIDs = Set(mainLifts.map(\.id))

        // Exposures: the workouts holding each main lift, in order.
        var exposureIndex: [AnyHashable: Int] = [:]
        var exposures: [AnyHashable: Int] = [:]
        for workout in workouts {
            for id in Set(workout.map(\.id)) where mainIDs.contains(id) {
                exposures[id, default: 0] += 1
            }
        }

        return workouts.map { workout in
            var seenInWorkout: Set<AnyHashable> = []
            return workout.map { exercise -> PowerJackSlotRole in
                guard mainIDs.contains(exercise.id) else {
                    return PowerJackSlotRole(role: exercise.multiJoint ? .secondary : .accessory, tag: nil)
                }
                let entries = workout.filter { $0.id == exercise.id }.count
                defer { seenInWorkout.insert(exercise.id) }
                if seenInWorkout.contains(exercise.id) {
                    return PowerJackSlotRole(role: .main, tag: .volume)
                }
                exposureIndex[exercise.id, default: 0] += 1
                if entries > 1 { return PowerJackSlotRole(role: .main, tag: .heavy) }
                if exposures[exercise.id] == 1 { return PowerJackSlotRole(role: .main, tag: .topAndBack) }
                let isOdd = exposureIndex[exercise.id, default: 1] % 2 == 1
                return PowerJackSlotRole(role: .main, tag: isOdd ? .heavy : .volume)
            }
        }
    }
}
