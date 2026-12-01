import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct JointModelTests {
    private let anatomy = JointAnatomy.bundled

    // MARK: - Anatomy file

    @Test("Each joint does only what its type allows, and every movement names its muscles")
    func anatomyFile() {
        #expect(anatomy.joints.map { $0.key } == ["shoulder", "scapula", "elbow", "forearm", "wrist", "trunk", "neck", "hip", "knee", "ankle"])
        for joint in anatomy.joints {
            #expect(!joint.movements.isEmpty && Set(joint.movements).isSubset(of: anatomy.movements(of: joint.type)), "\(joint.key)")
        }
        #expect(!anatomy.movements(of: .hinge).contains("abduction"))
        for key in anatomy.movementKeys {
            let primeMovers = anatomy.muscles(for: key).filter { $0.isPrime }
            #expect(!primeMovers.isEmpty, "\(key)")
            #expect(anatomy.movementKeys.contains(anatomy.opposite(of: key)), "\(key)")
        }
        #expect(anatomy.opposite(of: "elbow.flexion") == "elbow.extension")
        #expect(anatomy.opposite(of: "trunk.rotation") == "trunk.rotation")
        let curl = anatomy.muscles(for: "elbow.flexion")
        let curlPrimes = Set(curl.filter { $0.isPrime }.map { $0.name })
        let curlHelper = curl.first { !$0.isPrime }
        #expect(curlPrimes == ["biceps brachii", "brachialis"])
        #expect(curlHelper?.group == .forearms)
    }

    @Test("Lifter words name joint movements", arguments: [
        ("rear delts", ["shoulder.horizontalAbduction"]), ("Side Delt raises", ["shoulder.abduction"]),
        ("lats", ["shoulder.adduction", "shoulder.extension"]), ("upper chest", ["shoulder.flexion", "shoulder.horizontalAdduction"]),
        ("lower back", ["trunk.extension"]), ("posterior chain", ["hip.extension", "knee.flexion"]), ("bench press", []),
    ])
    func terms(text: String, movements: [String]) {
        #expect(ExerciseQuery(text).movements == Set(movements))
    }

    @Test("Every lifter word is written the way queries are read, and names known movements")
    func termSpelling() throws {
        let data = try Data(contentsOf: try #require(Bundle.main.url(forResource: "MovementAnatomy", withExtension: "json")))
        let terms = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])["terms"] as? [String: [String]]
        for (term, movements) in try #require(terms) {
            #expect(ExerciseQuery.words(term).joined(separator: " ") == term)
            #expect(Set(movements).isSubset(of: anatomy.movementKeys), "\(term)")
        }
    }

    // MARK: - Catalog

    /// Listed muscles that no joint action explains. Forearms grip any held load, so they never need one.
    private static let unexplained: [String: Set<Muscle>] = [
        // Shoulders steady the arms.
        "mountain-climber": [.shoulders],
        "cable-overhead-extension": [.shoulders], "dumbbell-triceps-extension": [.shoulders], "barbell-skull-crusher": [.shoulders],
    ]

    @Test("Every built-in joint action is allowed by its joint's type and weighs 1 or 0.5")
    func catalogActions() {
        let allowed = Set(anatomy.movementKeys)
        for entry in ExerciseCatalog.entries {
            #expect(!entry.profile.actions.isEmpty, "\(entry.id)")
            for action in entry.profile.actions {
                #expect(allowed.contains(action.movement) && [0.5, 1].contains(action.weight), "\(entry.id) \(action.movement)")
            }
        }
    }

    @Test("Every built-in's muscles follow from its joint actions")
    func derivedMuscles() {
        for entry in ExerciseCatalog.entries {
            let muscles = ExerciseStructure(actions: entry.profile.actions, pattern: nil).muscles
            #expect(muscles[entry.primaryMuscle] == muscles.values.max(), "\(entry.id) \(muscles)")
            let explained = Set(entry.secondaryMuscles).subtracting([.forearms]).subtracting(Self.unexplained[entry.id] ?? [])
            #expect(explained.isSubset(of: muscles.keys), "\(entry.id) \(muscles)")
            #expect(Self.unexplained[entry.id]?.isDisjoint(with: muscles.keys) ?? true, "\(entry.id) no longer needs its exception")
        }
    }

    @Test("Joint work found in the catalog audit is read by search, without touching stored rows")
    func auditedActions() throws {
        func worked(_ id: String) throws -> [String: Double] {
            let entry = try #require(ExerciseCatalog.entries.first { $0.id == id })
            return ExerciseStructure(actions: entry.profile.actions, pattern: nil).actions
        }
        // The spinal erectors hold a free squat's back straight. A hack squat's pad does it instead.
        #expect(try worked("barbell-back-squat")["trunk.extension"] == 0.5)
        #expect(try worked("hack-squat")["trunk.extension"] == nil)
        // A bar pressed from the front raises the arms forward.
        #expect(try worked("barbell-overhead-press")["shoulder.flexion"] == 1)
        #expect(try worked("pull-up")["scapula.depression"] == 0.5)
        #expect(try worked("side-plank")["hip.abduction"] == 0.5)
    }

    /// What earlier versions stored for each built-in: pattern, role, then movements.
    /// A device still on one of them rewrites any row that differs, so these never change.
    private static let stored: [String: String] = [
        "barbell-bench-press": "horizontalPress produces elbow.extension shoulder.horizontalAdduction",
        "incline-barbell-bench-press": "horizontalPress produces elbow.extension shoulder.horizontalAdduction",
        "dumbbell-bench-press": "horizontalPress produces elbow.extension shoulder.horizontalAdduction",
        "incline-dumbbell-bench-press": "horizontalPress produces elbow.extension shoulder.horizontalAdduction",
        "cable-chest-fly": "chestFly produces shoulder.horizontalAdduction",
        "push-up": "horizontalPress produces elbow.extension shoulder.horizontalAdduction",
        "pull-up": "verticalPull produces elbow.flexion shoulder.adduction",
        "chin-up": "verticalPull produces elbow.flexion shoulder.extension",
        "lat-pulldown": "verticalPull produces elbow.flexion shoulder.adduction",
        "seated-cable-row": "horizontalPull produces elbow.flexion scapula.retraction shoulder.extension",
        "barbell-row": "horizontalPull produces elbow.flexion scapula.retraction shoulder.extension",
        "one-arm-dumbbell-row": "horizontalPull produces elbow.flexion scapula.retraction shoulder.extension",
        "barbell-deadlift": "hipHinge produces hip.extension knee.extension",
        "barbell-overhead-press": "overheadPress produces elbow.extension scapula.upwardRotation shoulder.abduction",
        "dumbbell-shoulder-press": "overheadPress produces elbow.extension scapula.upwardRotation shoulder.abduction",
        "dumbbell-lateral-raise": "lateralRaise produces shoulder.abduction",
        "cable-lateral-raise": "lateralRaise produces shoulder.abduction",
        "dumbbell-reverse-fly": "reverseFly produces shoulder.horizontalAbduction",
        "cable-face-pull": "facePull produces scapula.retraction shoulder.externalRotation shoulder.horizontalAbduction",
        "barbell-curl": "elbowFlexion produces elbow.flexion",
        "dumbbell-curl": "elbowFlexion produces elbow.flexion",
        "dumbbell-hammer-curl": "elbowFlexion produces elbow.flexion",
        "cable-curl": "elbowFlexion produces elbow.flexion",
        "cable-triceps-pushdown": "elbowExtension produces elbow.extension",
        "cable-overhead-extension": "elbowExtension produces elbow.extension",
        "dumbbell-triceps-extension": "elbowExtension produces elbow.extension",
        "barbell-skull-crusher": "elbowExtension produces elbow.extension",
        "barbell-back-squat": "squat produces hip.extension knee.extension",
        "barbell-front-squat": "squat produces hip.extension knee.extension",
        "goblet-squat": "squat produces hip.extension knee.extension",
        "dumbbell-bulgarian-split-squat": "splitSquatLunge produces hip.extension knee.extension",
        "dumbbell-walking-lunge": "splitSquatLunge produces hip.extension knee.extension",
        "leg-press": "legPress produces hip.extension knee.extension",
        "leg-extension": "kneeExtension produces knee.extension",
        "barbell-romanian-deadlift": "hipHinge produces hip.extension",
        "dumbbell-romanian-deadlift": "hipHinge produces hip.extension",
        "seated-leg-curl": "kneeFlexion produces knee.flexion",
        "lying-leg-curl": "kneeFlexion produces knee.flexion",
        "barbell-hip-thrust": "hipThrustBridge produces hip.extension",
        "glute-bridge": "hipThrustBridge produces hip.extension",
        "cable-glute-kickback": "hipExtension produces hip.extension",
        "cable-pull-through": "hipHinge produces hip.extension",
        "standing-calf-raise": "calfRaise produces ankle.plantarflexion",
        "seated-calf-raise": "calfRaise produces ankle.plantarflexion",
        "dumbbell-calf-raise": "calfRaise produces ankle.plantarflexion",
        "crunch": "trunkFlexion produces trunk.flexion",
        "hanging-knee-raise": "hipFlexion produces hip.flexion",
        "cable-crunch": "trunkFlexion produces trunk.flexion",
        "cable-woodchop": "trunkRotation produces trunk.rotation",
        "side-plank": "resistLateralFlexion resists trunk.lateralFlexion",
        "dumbbell-wrist-curl": "wristFlexion produces wrist.flexion",
        "dumbbell-reverse-wrist-curl": "wristExtension produces wrist.extension",
        "dumbbell-goblet-squat": "squat produces hip.extension knee.extension",
        "sliding-leg-curl": "kneeFlexion produces knee.flexion",
        "smith-machine-squat": "squat produces hip.extension knee.extension",
        "smith-machine-hip-thrust": "hipThrustBridge produces hip.extension",
        "cable-hip-abduction": "hipAbduction produces hip.abduction",
        "hack-squat": "squat produces hip.extension knee.extension",
        "chest-supported-dumbbell-row": "horizontalPull produces elbow.flexion scapula.retraction shoulder.extension",
        "dip": "dip produces elbow.extension shoulder.flexion",
        "close-grip-bench-press": "horizontalPress produces elbow.extension shoulder.horizontalAdduction",
        "incline-dumbbell-curl": "elbowFlexion produces elbow.flexion",
        "hanging-leg-raise": "hipFlexion produces hip.flexion",
        "weighted-pull-up": "verticalPull produces elbow.flexion shoulder.adduction",
        "weighted-dip": "dip produces elbow.extension shoulder.flexion",
        "sit-up": "trunkFlexion produces trunk.flexion",
        "lateral-lunge": "splitSquatLunge produces hip.extension knee.extension",
        "ab-wheel-rollout": "resistExtension resists trunk.extension",
        "single-leg-romanian-deadlift": "hipHinge produces hip.extension",
        "mountain-climber": "hipFlexion produces hip.flexion",
        "split-squat": "splitSquatLunge produces hip.extension knee.extension",
        "trap-bar-deadlift": "hipHinge produces hip.extension knee.extension",
        "burpee": "squat produces elbow.extension hip.extension knee.extension",
        "dumbbell-arnold-press": "overheadPress produces elbow.extension scapula.upwardRotation shoulder.abduction",
        "machine-chest-press": "horizontalPress produces elbow.extension shoulder.horizontalAdduction",
        "dumbbell-shrug": "scapularElevation produces scapula.elevation",
        "barbell-good-morning": "hipHinge produces hip.extension",
        "reverse-lunge": "splitSquatLunge produces hip.extension knee.extension",
        "kettlebell-swing": "hipHinge produces hip.extension",
        "ez-bar-preacher-curl": "elbowFlexion produces elbow.flexion",
        "russian-twist": "trunkRotation produces trunk.rotation",
        "decline-barbell-bench-press": "horizontalPress produces elbow.extension shoulder.horizontalAdduction",
        "dumbbell-floor-press": "horizontalPress produces elbow.extension shoulder.horizontalAdduction",
        "dumbbell-fly": "chestFly produces shoulder.horizontalAdduction",
        "incline-dumbbell-fly": "chestFly produces shoulder.horizontalAdduction",
        "pec-deck": "chestFly produces shoulder.horizontalAdduction",
        "incline-push-up": "horizontalPress produces elbow.extension shoulder.horizontalAdduction",
        "inverted-row": "horizontalPull produces elbow.flexion scapula.retraction shoulder.extension",
        "pendlay-row": "horizontalPull produces elbow.flexion scapula.retraction shoulder.extension",
        "machine-high-row": "horizontalPull produces elbow.flexion scapula.retraction shoulder.extension",
        "neutral-grip-lat-pulldown": "verticalPull produces elbow.flexion shoulder.adduction",
        "barbell-shrug": "scapularElevation produces scapula.elevation",
        "trap-bar-shrug": "scapularElevation produces scapula.elevation",
        "machine-shoulder-press": "overheadPress produces elbow.extension scapula.upwardRotation shoulder.abduction",
        "single-arm-kettlebell-press": "overheadPress produces elbow.extension scapula.upwardRotation shoulder.abduction",
        "ez-bar-curl": "elbowFlexion produces elbow.flexion",
        "ez-bar-reverse-curl": "elbowFlexion produces elbow.flexion",
        "ez-bar-skull-crusher": "elbowExtension produces elbow.extension",
        "dumbbell-concentration-curl": "elbowFlexion produces elbow.flexion",
        "cable-rope-hammer-curl": "elbowFlexion produces elbow.flexion",
        "dumbbell-triceps-kickback": "elbowExtension produces elbow.extension",
        "barbell-wrist-curl": "wristFlexion produces wrist.flexion",
        "barbell-reverse-wrist-curl": "wristExtension produces wrist.extension",
        "sumo-deadlift": "hipHinge produces hip.extension knee.extension",
        "barbell-box-squat": "squat produces hip.extension knee.extension",
        "dumbbell-step-up": "splitSquatLunge produces hip.extension knee.extension",
        "kettlebell-deadlift": "hipHinge produces hip.extension",
        "single-leg-glute-bridge": "hipThrustBridge produces hip.extension",
        "machine-hip-abduction": "hipAbduction produces hip.abduction",
        "nordic-hamstring-curl": "kneeFlexion produces knee.flexion",
        "standing-single-leg-calf-raise": "calfRaise produces ankle.plantarflexion",
        "reverse-crunch": "trunkFlexion produces trunk.flexion",
        "machine-ab-crunch": "trunkFlexion produces trunk.flexion",
        "lying-leg-raise": "hipFlexion produces hip.flexion",
        "smith-machine-bench-press": "horizontalPress produces elbow.extension shoulder.horizontalAdduction",
        "smith-machine-incline-bench-press": "horizontalPress produces elbow.extension shoulder.horizontalAdduction",
        "smith-machine-close-grip-bench-press": "horizontalPress produces elbow.extension shoulder.horizontalAdduction",
        "smith-machine-shoulder-press": "overheadPress produces elbow.extension scapula.upwardRotation shoulder.abduction",
        "smith-machine-row": "horizontalPull produces elbow.flexion scapula.retraction shoulder.extension",
        "smith-machine-shrug": "scapularElevation produces scapula.elevation",
        "smith-machine-romanian-deadlift": "hipHinge produces hip.extension",
        "smith-machine-front-squat": "squat produces hip.extension knee.extension",
        "smith-machine-split-squat": "splitSquatLunge produces hip.extension knee.extension",
        "smith-machine-bulgarian-split-squat": "splitSquatLunge produces hip.extension knee.extension",
        "smith-machine-reverse-lunge": "splitSquatLunge produces hip.extension knee.extension",
        "smith-machine-calf-raise": "calfRaise produces ankle.plantarflexion",
        "cable-reverse-fly": "reverseFly produces shoulder.horizontalAbduction",
        "barbell-seal-row": "horizontalPull produces elbow.flexion scapula.retraction shoulder.extension",
        "reverse-pec-deck": "reverseFly produces shoulder.horizontalAbduction",
        "barbell-push-press": "overheadPress produces elbow.extension hip.extension knee.extension scapula.upwardRotation shoulder.abduction",
        "back-extension": "hipHinge produces hip.extension trunk.extension",
        "machine-preacher-curl": "elbowFlexion produces elbow.flexion",
        "pike-push-up": "overheadPress produces elbow.extension scapula.upwardRotation shoulder.abduction",
        "decline-sit-up": "trunkFlexion produces trunk.flexion",
        "safety-squat-bar-squat": "squat produces hip.extension knee.extension",
        "rack-pull": "hipHinge produces hip.extension knee.extension",
        "dumbbell-spider-curl": "elbowFlexion produces elbow.flexion",
        "landmine-row": "horizontalPull produces elbow.flexion scapula.retraction shoulder.extension",
        "bench-dip": "dip produces elbow.extension shoulder.flexion",
        "glute-ham-raise": "kneeFlexion produces hip.extension knee.flexion",
        "dead-bug": "resistExtension resists trunk.extension",
        "dumbbell-pullover": "verticalPull produces shoulder.extension shoulder.horizontalAdduction",
        "pallof-press": "trunkRotation resists trunk.rotation",
        "leg-press-calf-raise": "calfRaise produces ankle.plantarflexion",
        "straight-arm-cable-pulldown": "verticalPull produces shoulder.extension",
        "single-arm-cable-row": "horizontalPull produces elbow.flexion scapula.retraction shoulder.extension",
        "landmine-press": "overheadPress produces elbow.extension scapula.upwardRotation shoulder.flexion",
        "dumbbell-preacher-curl": "elbowFlexion produces elbow.flexion",
        "barbell-reverse-lunge": "splitSquatLunge produces hip.extension knee.extension",
        "dumbbell-front-raise": "lateralRaise produces shoulder.flexion",
        "belt-squat": "squat produces hip.extension knee.extension",
        "machine-hip-adduction": "hipAbduction produces hip.adduction",
        "t-bar-row": "horizontalPull produces elbow.flexion scapula.retraction shoulder.extension",
        "dumbbell-hip-thrust": "hipThrustBridge produces hip.extension",
        "barbell-glute-bridge": "hipThrustBridge produces hip.extension",
        "close-grip-push-up": "horizontalPress produces resists elbow.extension scapula.protraction shoulder.horizontalAdduction trunk.extension",
        "wide-grip-push-up": "horizontalPress produces resists elbow.extension scapula.protraction shoulder.horizontalAdduction trunk.extension",
        "diamond-push-up": "horizontalPress produces resists elbow.extension scapula.protraction shoulder.horizontalAdduction trunk.extension",
        "cable-chest-press": "horizontalPress produces resists elbow.extension scapula.protraction shoulder.horizontalAdduction trunk.extension",
        "band-chest-press": "horizontalPress produces resists elbow.extension scapula.protraction shoulder.horizontalAdduction trunk.extension",
        "close-grip-pull-up": "verticalPull produces resists elbow.flexion scapula.depression scapula.downwardRotation scapula.retraction shoulder.adduction shoulder.extension trunk.extension",
        "neutral-grip-pull-up": "verticalPull produces resists elbow.flexion scapula.depression scapula.downwardRotation scapula.retraction shoulder.adduction shoulder.extension trunk.extension",
        "wide-grip-pull-up": "verticalPull produces resists elbow.flexion scapula.depression scapula.downwardRotation scapula.retraction shoulder.adduction trunk.extension",
        "wide-grip-bench-press": "horizontalPress produces elbow.extension shoulder.horizontalAdduction",
        "wide-grip-smith-machine-bench-press": "horizontalPress produces elbow.extension shoulder.horizontalAdduction",
        "close-grip-incline-bench-press": "horizontalPress produces elbow.extension shoulder.flexion shoulder.horizontalAdduction",
        "neutral-grip-dumbbell-bench-press": "horizontalPress produces elbow.extension shoulder.flexion shoulder.horizontalAdduction",
        "neutral-grip-incline-dumbbell-press": "horizontalPress produces elbow.extension shoulder.flexion shoulder.horizontalAdduction",
        "neutral-grip-machine-chest-press": "horizontalPress produces elbow.extension shoulder.flexion shoulder.horizontalAdduction",
        "neutral-grip-dumbbell-shoulder-press": "overheadPress produces resists elbow.extension scapula.upwardRotation shoulder.abduction shoulder.flexion trunk.extension",
        "single-arm-cable-chest-press": "horizontalPress produces resists elbow.extension scapula.protraction shoulder.horizontalAdduction trunk.extension trunk.rotation",
        "low-to-high-cable-fly": "chestFly produces shoulder.flexion shoulder.horizontalAdduction",
        "high-to-low-cable-fly": "chestFly produces shoulder.adduction shoulder.horizontalAdduction",
        "close-grip-lat-pulldown": "verticalPull produces elbow.flexion scapula.depression scapula.downwardRotation scapula.retraction shoulder.adduction shoulder.extension",
        "underhand-lat-pulldown": "verticalPull produces elbow.flexion scapula.depression scapula.downwardRotation scapula.retraction shoulder.adduction shoulder.extension",
        "single-arm-lat-pulldown": "verticalPull produces elbow.flexion scapula.depression scapula.downwardRotation scapula.retraction shoulder.adduction shoulder.extension",
        "wide-grip-lat-pulldown": "verticalPull produces elbow.flexion scapula.depression scapula.downwardRotation scapula.retraction shoulder.adduction",
        "close-grip-cable-row": "horizontalPull produces elbow.flexion scapula.retraction shoulder.extension",
        "band-row": "horizontalPull produces elbow.flexion scapula.retraction shoulder.extension",
        "wide-grip-cable-row": "horizontalPull produces elbow.flexion scapula.retraction shoulder.extension shoulder.horizontalAbduction",
        "rope-pushdown": "elbowExtension produces elbow.extension",
        "straight-bar-pushdown": "elbowExtension produces elbow.extension",
        "v-bar-pushdown": "elbowExtension produces elbow.extension",
        "single-arm-pushdown": "elbowExtension produces elbow.extension",
        "overhead-rope-extension": "elbowExtension produces elbow.extension",
        "band-triceps-pushdown": "elbowExtension produces elbow.extension",
        "single-arm-cable-curl": "elbowFlexion produces elbow.flexion",
        "reverse-cable-curl": "elbowFlexion produces elbow.flexion",
        "cable-preacher-curl": "elbowFlexion produces elbow.flexion",
        "band-curl": "elbowFlexion produces elbow.flexion",
        "cable-front-raise": "lateralRaise produces scapula.upwardRotation shoulder.flexion",
        "cable-upright-row": "lateralRaise produces elbow.flexion scapula.elevation scapula.upwardRotation shoulder.abduction",
        "cable-hip-adduction": "hipAbduction produces hip.adduction",
        "standing-cable-leg-curl": "kneeFlexion produces knee.flexion",
        "band-pull-apart": "reverseFly produces scapula.retraction shoulder.horizontalAbduction",
        "band-face-pull": "facePull produces elbow.flexion scapula.retraction shoulder.externalRotation shoulder.horizontalAbduction",
        "band-pallof-press": "trunkRotation resists trunk.rotation",
        "lateral-band-walk": "hipAbduction produces resists hip.abduction hip.adduction",
        "cable-donkey-kick": "hipExtension produces hip.extension",
        "dumbbell-curtsy-lunge": "splitSquatLunge produces resists hip.adduction hip.extension knee.extension",
        "machine-hip-thrust": "hipThrustBridge produces hip.extension",
        "single-leg-hip-thrust": "hipThrustBridge produces resists hip.adduction hip.extension",
        "dumbbell-sumo-squat": "squat produces resists hip.adduction hip.extension knee.extension trunk.extension trunk.flexion",
        "machine-glute-kickback": "hipExtension produces hip.extension",
    ]

    @Test("Stored joint actions and patterns stay as earlier versions seeded them")
    func storedMetadataFrozen() throws {
        #expect(Set(Self.stored.keys) == Set(ExerciseCatalog.entries.map { $0.id }))
        let container = try PowerJackSchema.makeModelContainer(inMemory: true)
        try ExerciseCatalog.seed(in: container.mainContext)
        for exercise in try container.mainContext.fetch(FetchDescriptor<Exercise>()) {
            let id = try #require(exercise.catalogID)
            let actions = exercise.jointActions ?? []
            let roles = Set(actions.map(\.role.rawValue))
            let movements = actions.compactMap { $0.movement?.key }.sorted()
            let saved = ([exercise.movementPattern?.rawValue ?? "none"] + roles.sorted() + movements).joined(separator: " ")
            #expect(saved == Self.stored[id], "\(id)")
        }
    }

    // MARK: - Search

    private func seeded() throws -> (ModelContainer, [Exercise], ExerciseSearch.Index) {
        let container = try PowerJackSchema.makeModelContainer(inMemory: true)
        try ExerciseCatalog.seed(in: container.mainContext)
        let exercises = try container.mainContext.fetch(FetchDescriptor<Exercise>())
        return (container, exercises, ExerciseSearch.Index(exercises.map(ExerciseSearch.Document.init)))
    }

    private func ranked(_ query: String, _ context: ExerciseSearch.Context = .browse, in exercises: [Exercise],
                        _ index: ExerciseSearch.Index) -> [String] {
        let ids = Dictionary(uniqueKeysWithValues: exercises.map { ($0.searchKey, $0.catalogID ?? $0.exerciseName) })
        return index.rank(ExerciseQuery(query), context: context).compactMap { ids[$0.key] }
    }

    private func key(_ id: String, in exercises: [Exercise]) throws -> String {
        try #require(exercises.first { $0.catalogID == id }).searchKey
    }

    @Test("Change and Substitute rank neighbours by shared joint actions and muscles")
    func neighbours() throws {
        let (container, exercises, index) = try seeded()
        defer { _ = container }
        let change = ranked("", .replacing(source: try key("leg-press", in: exercises), sameEquipment: true), in: exercises, index)
        #expect(try #require(change.firstIndex(of: "hack-squat")) < #require(change.firstIndex(of: "leg-extension")))
        let substitute = ranked("", .replacing(source: try key("dumbbell-reverse-fly", in: exercises), sameEquipment: false), in: exercises, index)
        let facePull = try #require(substitute.firstIndex(of: "cable-face-pull"))
        #expect(facePull < substitute.firstIndex(of: "barbell-overhead-press") ?? substitute.count)
    }

    @Test("Joint words find the lifts that do them, and Burpee is no squat")
    func jointWords() throws {
        let (container, exercises, index) = try seeded()
        defer { _ = container }
        // Rear-delt fly and pull-apart variations lead this search.
        #expect(Set(ranked("rear delts", in: exercises, index).prefix(2))
            .isSubset(of: ["dumbbell-reverse-fly", "cable-reverse-fly", "reverse-pec-deck", "cable-face-pull", "band-face-pull", "band-pull-apart"]))
        #expect(Set(ranked("side delts", in: exercises, index).prefix(2)) == ["dumbbell-lateral-raise", "cable-lateral-raise"])
        #expect(!ranked("front squat", in: exercises, index).contains("burpee"))
        #expect(!ranked("squats", in: exercises, index).contains("burpee"))
    }
}
