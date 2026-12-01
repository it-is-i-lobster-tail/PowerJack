import Foundation
import SwiftData

enum MovementCatalog {
    struct Profile {
        /// The movement pattern used by the builder and search.
        let pattern: MovementPattern
        /// The value an older device can read from this exercise or a custom exercise based on it.
        let storedPattern: MovementPattern
        /// What the lift does at each joint. Search and Advanced Data read these.
        private(set) var actions: [JointAction]
        let style: ExecutionStyle
        /// The role of the stored rows.
        let role: JointActionRole
        /// The movement family used for matching. A full-body lift belongs to no single family.
        let family: MovementPattern?
        /// A device on an earlier version rewrites joint action rows and patterns it doesn't
        /// expect, and iCloud would carry each rewrite back and forth. So the stored rows stay as
        /// earlier versions seeded them: the profile's first actions in its role. Actions added
        /// or reweighted later (`adding`, `actions(_:)`) are app data only.
        let storedMovements: [String]

        init(pattern: MovementPattern, actions: [JointAction], style: ExecutionStyle = .controlled,
             role: JointActionRole = .produces, storedPattern: MovementPattern? = nil, isFullBody: Bool = false) {
            self.pattern = pattern
            self.storedPattern = storedPattern ?? pattern
            self.actions = actions
            self.style = style
            self.role = role
            self.family = isFullBody ? nil : pattern
            storedMovements = actions.filter { $0.role == role }.map(\.movement)
        }

        /// The same lift with more joint work. The stored rows stay as they were.
        func adding(_ more: JointAction...) -> Self {
            var profile = self
            profile.actions += more
            return profile
        }

        /// The same lift doing these actions instead. The stored rows stay as they were.
        func actions(_ actions: JointAction...) -> Self {
            var profile = self
            profile.actions = actions
            return profile
        }

        /// The trunk braced against extension, as abs hold it under a load overhead or out front.
        var braced: Self { adding(.assisting("trunk.extension", .resists)) }

        /// The back held straight against a load that pulls the trunk forward, as the spinal
        /// erectors hold it in a squat or a bent-over row.
        var backHeld: Self { adding(.assisting("trunk.flexion", .resists)) }

        static let shrug = Self(pattern: .scapularElevation, actions: [.main("scapula.elevation")])
        /// The lats pull the arms back in as the wheel returns.
        static let rollout = Self(pattern: .resistExtension, actions: [.main("trunk.extension", .resists)], role: .resists)
            .adding(.assisting("shoulder.extension"))
        static let swing = Self(pattern: .hipHinge, actions: [.main("hip.extension"), .assisting("trunk.flexion", .resists)], style: .explosive).braced
        /// The push-up in the middle works the chest.
        static let burpee = Self(pattern: .squat, actions: [.main("knee.extension"), .main("hip.extension"), .assisting("elbow.extension")],
                                 style: .explosive, isFullBody: true)
            .adding(.assisting("shoulder.horizontalAdduction"))
        static let bench = Self(pattern: .horizontalPress, actions: [.main("shoulder.horizontalAdduction"), .assisting("elbow.extension")])
        /// An incline press raises the arms forward as well as across.
        static let inclineBench = bench.adding(.assisting("shoulder.flexion"))
        /// Off the floor the shoulder blades are free to push forward at the top.
        static let pushUp = bench.adding(.assisting("scapula.protraction")).braced
        static let closeGripBench = Self(pattern: .horizontalPress, actions: [.main("elbow.extension"), .main("shoulder.horizontalAdduction")])
        static let fly = Self(pattern: .chestFly, actions: [.main("shoulder.horizontalAdduction")])
        static let inclineFly = fly.adding(.assisting("shoulder.flexion"))
        /// Drawing the upper arms down in a full-range pull also draws the scapulae down and back.
        private var verticalPullScapula: Self {
            adding(.assisting("scapula.depression"), .assisting("scapula.downwardRotation"), .assisting("scapula.retraction"))
        }
        static let pullUp = Self(pattern: .verticalPull, actions: [.main("shoulder.adduction"), .assisting("elbow.flexion")])
            .verticalPullScapula
        static let chinUp = Self(pattern: .verticalPull, actions: [.main("shoulder.extension"), .main("elbow.flexion")])
            .verticalPullScapula.braced
        static let row = Self(pattern: .horizontalPull, actions: [.main("shoulder.extension"), .main("scapula.retraction"), .assisting("elbow.flexion")])
        /// Bent over, the back holds against the load as well as the abs bracing.
        static let bentOverRow = row.backHeld.braced
        /// One arm pulling twists the trunk, which holds still against it.
        static let oneArmRow = row.adding(.assisting("trunk.rotation", .resists))
        /// Hanging under the bar, the body holds a plank: abs braced, glutes holding the hips straight.
        static let invertedRow = row.braced.adding(.assisting("hip.flexion", .resists))
        static let deadlift = Self(pattern: .hipHinge, actions: [.main("hip.extension"), .assisting("knee.extension"), .main("trunk.flexion", .resists)])
        static let trapBarDeadlift = Self(pattern: .hipHinge, actions: [.main("knee.extension"), .main("hip.extension"), .assisting("trunk.flexion", .resists)])
        /// A deadlift from a wide stance with the knees pushed out: the inner thighs help the hips stand up.
        static let sumoDeadlift = deadlift.adding(.assisting("hip.adduction"))
        static let overhead = Self(pattern: .overheadPress, actions: [
            .main("shoulder.abduction"), .assisting("elbow.extension"), .assisting("scapula.upwardRotation"),
        ])
        /// A bar pressed from the front of the shoulders raises the arms forward more than out to the side.
        static let frontPress = overhead.actions(
            .main("shoulder.flexion"), .assisting("shoulder.abduction"), .assisting("elbow.extension"), .assisting("scapula.upwardRotation")
        ).braced
        /// Starts with the palms in and the elbows in front, then turns the arms out as it presses.
        static let arnoldPress = overhead.adding(.assisting("shoulder.flexion"), .assisting("shoulder.externalRotation"))
        /// A load on one side overhead tips the trunk, which holds against bending sideways.
        static let singleArmPress = overhead.braced.adding(.assisting("trunk.lateralFlexion", .resists))
        /// Past the first part of the raise, the shoulder blade turns up with the arm.
        static let lateralRaise = Self(pattern: .lateralRaise, actions: [.main("shoulder.abduction")])
            .adding(.assisting("scapula.upwardRotation"))
        static let reverseFly = Self(pattern: .reverseFly, actions: [.main("shoulder.horizontalAbduction")])
            .adding(.assisting("scapula.retraction"))
        static let facePull = Self(pattern: .facePull, actions: [
            .main("shoulder.horizontalAbduction"), .assisting("shoulder.externalRotation"), .assisting("scapula.retraction"),
        ])
        static let curl = Self(pattern: .elbowFlexion, actions: [.main("elbow.flexion")])
        /// The palms turn up as the dumbbells rise.
        static let supinatingCurl = curl.adding(.assisting("forearm.supination"))
        static let triceps = Self(pattern: .elbowExtension, actions: [.main("elbow.extension")])
        static let squat = Self(pattern: .squat, actions: [.main("knee.extension"), .main("hip.extension")]).braced.backHeld
        /// The pad holds the back, so the trunk has little to do.
        static let hackSquat = Self(pattern: .squat, actions: [.main("knee.extension"), .main("hip.extension")])
        /// The working hip's glutes hold the pelvis level against adduction.
        static let lunge = Self(pattern: .splitSquatLunge, actions: [.main("knee.extension"), .main("hip.extension"), .assisting("hip.adduction", .resists)])
        /// Stepping out to the side and pushing back to the middle, the inner thigh pulls the leg in.
        static let lateralLunge = lunge.actions(.main("knee.extension"), .assisting("hip.extension"), .assisting("hip.adduction"))
        /// A wide stance with the toes out, so the inner thigh helps drive up.
        static let sumoSquat = squat.adding(.assisting("hip.adduction"))
        static let legPress = Self(pattern: .legPress, actions: [.main("knee.extension"), .main("hip.extension")])
        static let legExtension = Self(pattern: .kneeExtension, actions: [.main("knee.extension")])
        static let hinge = Self(pattern: .hipHinge, actions: [.main("hip.extension"), .assisting("trunk.flexion", .resists)])
        /// Standing on one leg, its glutes hold the pelvis level.
        static let singleLegHinge = hinge.adding(.assisting("hip.adduction", .resists))
        /// With the bar on the back, the spinal erectors hold as hard as the hips work.
        static let goodMorning = hinge.actions(.main("hip.extension"), .main("trunk.flexion", .resists)).braced
        static let legCurl = Self(pattern: .kneeFlexion, actions: [.main("knee.flexion")])
        /// The hips stay straight while the knees bend, as in a sliding or Nordic curl.
        static let hipsHeldLegCurl = legCurl.adding(.assisting("hip.flexion", .resists))
        static let bridge = Self(pattern: .hipThrustBridge, actions: [.main("hip.extension")])
        /// On one leg, its glutes also hold the pelvis level.
        static let singleLegBridge = bridge.adding(.assisting("hip.adduction", .resists))
        static let kickback = Self(pattern: .hipExtension, actions: [.main("hip.extension")])
        static let calf = Self(pattern: .calfRaise, actions: [.main("ankle.plantarflexion")])
        static let crunch = Self(pattern: .trunkFlexion, actions: [.main("trunk.flexion")])
        /// The hip flexors join in: lifting the trunk past the curl in a sit-up, or the legs in a reverse crunch.
        static let trunkAndHipFlexion = crunch.adding(.assisting("hip.flexion"))
        /// The abs curl the pelvis up as the legs rise.
        static let legRaise = Self(pattern: .hipFlexion, actions: [.main("hip.flexion")])
            .adding(.assisting("trunk.flexion"))
        static let mountainClimber = Self(pattern: .hipFlexion, actions: [.main("hip.flexion"), .assisting("trunk.extension", .resists)])
        static let chop = Self(pattern: .trunkRotation, actions: [.main("trunk.rotation")])
        /// Leaning back, the abs hold the trunk while it turns.
        static let twist = chop.braced
        /// The lower hip's glutes hold the pelvis up off the floor.
        static let sidePlank = Self(pattern: .resistLateralFlexion, actions: [.main("trunk.lateralFlexion", .resists)], style: .isometric, role: .resists)
            .adding(.assisting("hip.adduction", .resists))
        static let wristCurl = Self(pattern: .wristFlexion, actions: [.main("wrist.flexion")])
        static let reverseWristCurl = Self(pattern: .wristExtension, actions: [.main("wrist.extension")])
        static let hipAbduction = Self(pattern: .hipAbduction, actions: [.main("hip.abduction")])
        /// Holding the body up between the bars pushes the shoulder blades down.
        static let dip = Self(pattern: .dip, actions: [.main("shoulder.flexion"), .main("elbow.extension")])
            .adding(.assisting("scapula.depression"))
        // Added with the belt squat, landmine and back extension lifts. Older versions never seeded
        // these, so nothing stored has to stay as it was.
        static let straightArmPulldown = Self(pattern: .verticalPull, actions: [.main("shoulder.extension")])
        static let pullover = Self(pattern: .verticalPull, actions: [.main("shoulder.extension"), .assisting("shoulder.horizontalAdduction")])
        static let frontRaise = Self(pattern: .lateralRaise, actions: [.main("shoulder.flexion")])
        static let landminePress = Self(pattern: .overheadPress, actions: [
            .main("shoulder.flexion"), .assisting("elbow.extension"), .assisting("scapula.upwardRotation"),
        ])
        static let pushPress = Self(pattern: .overheadPress, actions: overhead.actions + [.assisting("knee.extension"), .assisting("hip.extension")],
                                    style: .explosive).braced
        /// The belt holds the load at the hips, so the trunk carries none of it.
        static let beltSquat = Self(pattern: .squat, actions: [.main("knee.extension"), .main("hip.extension")])
        static let hipAdduction = Self(pattern: .hipAdduction, actions: [.main("hip.adduction")], storedPattern: .hipAbduction)
        static let backExtension = Self(pattern: .hipHinge, actions: [.main("hip.extension"), .assisting("trunk.extension")])
        static let gluteHamRaise = Self(pattern: .kneeFlexion, actions: [.main("knee.flexion"), .assisting("hip.extension")])
        static let pallofPress = Self(pattern: .trunkRotation, actions: [.main("trunk.rotation", .resists)], role: .resists)
        static let deadBug = Self(pattern: .resistExtension, actions: [.main("trunk.extension", .resists), .assisting("hip.flexion")], role: .resists)

        // Grip, cable and band variations. The grip describes the setup. Only the
        // movements against the load and the joints that brace against it are listed.
        static let narrowPushUp = closeGripBench.adding(.assisting("scapula.protraction")).braced
        /// Pulling with the elbows in front brings the humerus down and back.
        static let tuckedPulldown = Self(pattern: .verticalPull, actions: [
            .main("shoulder.extension"), .assisting("shoulder.adduction"), .assisting("elbow.flexion"),
        ]).verticalPullScapula
        /// A wide row with flared elbows draws the upper arms apart.
        static let wideRow = Self(pattern: .horizontalPull, actions: [
            .main("shoulder.horizontalAbduction"), .main("scapula.retraction"),
            .assisting("shoulder.extension"), .assisting("elbow.flexion"),
        ])
        static let standingChestPress = bench.adding(.assisting("scapula.protraction")).braced
        static let uprightRow = Self(pattern: .lateralRaise, actions: [
            .main("shoulder.abduction"), .assisting("elbow.flexion"),
            .assisting("scapula.upwardRotation"), .assisting("scapula.elevation"),
        ])
        /// The stepping leg abducts while the stance hip holds the pelvis level.
        static let lateralBandWalk = hipAbduction.adding(.assisting("hip.adduction", .resists))
    }

    // Resolve independently seeded copies before wiring relationships. Nullify inverses
    // on vocabulary records allow children to move to the surviving definition.
    private static func index<Row: PersistentModel>(
        _ rows: [Row], by key: KeyPath<Row, String>, instance: KeyPath<Row, UUID>,
        in context: ModelContext, changed: inout Bool, moveChildren: (Row, Row) -> Void
    ) -> [String: Row] {
        var result: [String: Row] = [:]
        for row in rows.sorted(by: { $0[keyPath: instance].uuidString < $1[keyPath: instance].uuidString }) {
            guard !row[keyPath: key].isEmpty else { continue }
            if let survivor = result[row[keyPath: key]] {
                moveChildren(row, survivor)
                context.delete(row)
                changed = true
            } else {
                result[row[keyPath: key]] = row
            }
        }
        return result
    }

    @discardableResult
    static func reconcile(_ exercises: [Exercise], in context: ModelContext) throws -> Bool {
        var changed = false
        var joints = index(try context.fetch(FetchDescriptor<Joint>()), by: \.key, instance: \.instanceID, in: context, changed: &changed) { duplicate, survivor in
            for movement in duplicate.movements ?? [] { movement.joint = survivor }
        }
        var movements = index(try context.fetch(FetchDescriptor<JointMovement>()), by: \.key, instance: \.instanceID, in: context, changed: &changed) { duplicate, survivor in
            for action in duplicate.assignments ?? [] { action.movement = survivor }
        }
        var actions = index(try context.fetch(FetchDescriptor<ExerciseJointAction>()), by: \.key, instance: \.instanceID, in: context, changed: &changed) { duplicate, survivor in
            if survivor.exercise == nil { survivor.exercise = duplicate.exercise }
            if survivor.movement == nil { survivor.movement = duplicate.movement }
        }

        for definition in JointAnatomy.bundled.joints {
            let key = definition.key
            let joint = joints[key] ?? Joint(key: key)
            if joints[key] == nil {
                changed = true
                context.insert(joint)
                joints[key] = joint
            }
            for movementKey in definition.movementKeys {
                let movement = movements[movementKey] ?? JointMovement(key: movementKey)
                if movements[movementKey] == nil {
                    changed = true
                    context.insert(movement)
                    movements[movementKey] = movement
                }
                if movement.joint !== joint {
                    movement.joint = joint
                    changed = true
                }
            }
        }

        var intended = Set<String>()
        var reconciledIDs = Set<String>()
        for exercise in exercises {
            guard let id = exercise.catalogID, let entry = ExerciseCatalog.entriesByID[id] else { continue }
            let profile = entry.profile
            reconciledIDs.insert(id)
            if exercise.movementPattern != profile.storedPattern {
                exercise.movementPattern = profile.storedPattern
                changed = true
            }
            if exercise.executionStyle != profile.style {
                exercise.executionStyle = profile.style
                changed = true
            }
            for stored in entry.storedActions {
                guard let movement = movements[stored.movement] else { continue }
                let key = "\(id):\(stored.role.rawValue):\(stored.movement)"
                intended.insert(key)
                let action = actions[key] ?? ExerciseJointAction(key: key, role: stored.role)
                if actions[key] == nil {
                    changed = true
                    context.insert(action)
                    actions[key] = action
                }
                if action.exercise !== exercise {
                    action.exercise = exercise
                    changed = true
                }
                if action.movement !== movement {
                    action.movement = movement
                    changed = true
                }
                if action.role != stored.role {
                    action.role = stored.role
                    changed = true
                }
            }
        }
        for (key, action) in actions where !intended.contains(key) {
            guard let separator = key.firstIndex(of: ":"),
                  reconciledIDs.contains(String(key[..<separator])) else { continue }
            context.delete(action)
            changed = true
        }
        return changed
    }
}
