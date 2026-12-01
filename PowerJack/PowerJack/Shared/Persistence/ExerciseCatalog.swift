import OSLog
import Foundation
import SwiftData

enum ExerciseCatalog {
    struct Entry {
        let profile: MovementCatalog.Profile
        /// Joint rows seeded on both devices. New entries store produced and resisted actions together.
        fileprivate(set) var storedActions: [JointAction]
        let id: String
        let name: String
        /// Other gym names that should find this same lift and its history.
        let aliases: [String]
        let equipment: Equipment
        let equipmentName: String?
        let primaryMuscle: Muscle
        let fatigueLevel: FatigueLevel
        let secondaryMuscles: [Muscle]
        /// The level earlier versions seeded, when it has since changed.
        let previousFatigueLevel: FatigueLevel?
        /// Up to three other built-ins, by catalog ID, this one moves like, closest first.
        /// Empty when no other built-in moves like it, such as the burpee.
        let movesLike: [String]

        init(
            _ id: String,
            _ name: String,
            _ equipment: Equipment,
            _ primaryMuscle: Muscle,
            _ fatigueLevel: FatigueLevel,
            _ profile: MovementCatalog.Profile,
            _ secondaryMuscles: [Muscle] = [],
            equipmentName: String? = nil,
            was previousFatigueLevel: FatigueLevel? = nil,
            movesLike: [String] = [],
            aliases: [String]
        ) {
            self.profile = profile
            self.storedActions = profile.actions
            self.id = id
            self.name = name
            self.aliases = aliases
            self.equipment = equipment
            self.equipmentName = equipmentName
            self.primaryMuscle = primaryMuscle
            self.fatigueLevel = fatigueLevel
            self.secondaryMuscles = secondaryMuscles
            self.previousFatigueLevel = previousFatigueLevel
            self.movesLike = movesLike
        }

        var minReps: Int { Exercise.defaultMinReps }
        var maxReps: Int { fatigueLevel.defaultMaxReps }

        func makeExercise() -> Exercise {
            let exercise = Exercise(
                exerciseName: name,
                exerciseEquipment: equipment,
                primaryMuscleFocus: primaryMuscle,
                secondaryMuscles: secondaryMuscles,
                userCreated: false,
                fatigueLevel: fatigueLevel
            )
            exercise.customEquipmentName = equipmentName
            exercise.catalogID = id
            return exercise
        }

        /// Refreshes the muscles on an already-seeded catalog exercise.
        /// Display fields are left alone so renamed rows stay renamed, and rep range
        /// and fatigue are left alone because the user can edit them.
        func backfill(_ exercise: Exercise) -> Bool {
            guard exercise.secondaryMusclesInOrder != secondaryMuscles || exercise.primaryMuscle != primaryMuscle else {
                return false
            }
            exercise.primaryMuscle = primaryMuscle
            exercise.secondaryMuscles = secondaryMuscles
            return true
        }

        /// Moves a row still on the level earlier versions seeded to the current one. A level the
        /// user picked is kept. Max reps follows, as it does when the user changes the level.
        func updateFatigueLevel(_ exercise: Exercise) -> Bool {
            guard let previousFatigueLevel, exercise.fatigueLevel == previousFatigueLevel else { return false }
            if exercise.maxReps == previousFatigueLevel.defaultMaxReps {
                exercise.maxReps = max(fatigueLevel.defaultMaxReps, exercise.minReps)
            }
            exercise.fatigueLevel = fatigueLevel
            return true
        }
    }

    // IDs are permanent: changing a display name must not create another exercise.
    // Secondary muscles come from the original PowerJack reference catalog.
    // Rep ranges are the defaults: 5 reps up to the fatigue level's max.
    // High is kept for big lower-body lifts: squats, deadlifts, leg presses, lunges and hip thrusts.
    // `was:` marks a level that changed.
    static let entries: [Entry] = [
        Entry("barbell-bench-press", "Barbell Bench Press", .barbell, .chest, .moderate, .bench, [.triceps, .shoulders], was: .high,
              movesLike: ["dumbbell-bench-press", "machine-chest-press", "push-up"],
              aliases: ["flat barbell bench press", "flat bench", "BB bench"]),
        Entry("incline-barbell-bench-press", "Incline Barbell Bench Press", .barbell, .chest, .moderate, .inclineBench, [.triceps, .shoulders], was: .high,
              movesLike: ["incline-dumbbell-bench-press", "barbell-bench-press", "machine-chest-press"],
              aliases: ["incline barbell chest press", "incline BB bench"]),
        Entry("dumbbell-bench-press", "Dumbbell Bench Press", .dumbbell, .chest, .moderate, .bench, [.triceps, .shoulders],
              movesLike: ["barbell-bench-press", "machine-chest-press", "incline-dumbbell-bench-press"],
              aliases: ["flat dumbbell bench press", "DB chest press", "DBBP"]),
        Entry("incline-dumbbell-bench-press", "Incline Dumbbell Bench Press", .dumbbell, .chest, .moderate, .inclineBench, [.triceps, .shoulders],
              movesLike: ["incline-barbell-bench-press", "dumbbell-bench-press", "machine-chest-press"],
              aliases: ["incline dumbbell chest press", "incline DB bench"]),
        Entry("cable-chest-fly", "Cable Chest Fly", .cable, .chest, .low, .fly, [.shoulders],
              movesLike: ["dumbbell-fly", "pec-deck", "incline-dumbbell-fly"],
              aliases: ["cable crossover", "cable chest flye"]),
        Entry("push-up", "Push Up", .bodyweight, .chest, .moderate, .pushUp, [.triceps, .shoulders, .abs],
              movesLike: ["incline-push-up", "barbell-bench-press", "dumbbell-bench-press"],
              aliases: ["press-up", "floor pushup"]),
        Entry("pull-up", "Pull Up", .bodyweight, .back, .moderate, .pullUp.braced, [.biceps, .forearms, .abs],
              movesLike: ["weighted-pull-up", "lat-pulldown", "chin-up"],
              aliases: ["overhand pull-up", "pronated grip pull-up", "pronated pullup", "palms away pull-up", "pull ups forward grip", "pull-up palms facing away"]),
        Entry("chin-up", "Chin Up", .bodyweight, .back, .moderate, .chinUp, [.biceps, .forearms, .abs],
              movesLike: ["pull-up", "lat-pulldown", "weighted-pull-up"],
              aliases: ["Underhand Pull-Up", "chins", "supinated pullup", "supinated grip pull-up", "palms facing me pull-up", "reverse grip pull-up", "pull ups reverse grip"]),
        Entry("lat-pulldown", "Lat Pulldown", .cable, .back, .moderate, .pullUp, [.biceps, .forearms],
              movesLike: ["neutral-grip-lat-pulldown", "pull-up", "weighted-pull-up"],
              aliases: ["lat pull down", "high pulley pulldown"]),
        Entry("seated-cable-row", "Seated Cable Row", .cable, .back, .moderate, .row, [.biceps, .forearms],
              movesLike: ["chest-supported-dumbbell-row", "one-arm-dumbbell-row", "barbell-row"],
              aliases: ["low pulley row", "seated low row"]),
        Entry("barbell-row", "Barbell Row", .barbell, .back, .moderate, .bentOverRow, [.biceps, .forearms, .abs], was: .high,
              movesLike: ["pendlay-row", "seated-cable-row", "one-arm-dumbbell-row"],
              aliases: ["bent over barbell row", "BB bent row", "BBR"]),
        Entry("one-arm-dumbbell-row", "One Arm Dumbbell Row", .dumbbell, .back, .moderate, .oneArmRow, [.biceps, .forearms, .abs],
              movesLike: ["chest-supported-dumbbell-row", "seated-cable-row", "barbell-row"],
              aliases: ["single arm dumbbell row", "one arm DB row", "dumbbell row"]),
        Entry("barbell-deadlift", "Barbell Deadlift", .barbell, .back, .high, .deadlift, [.glutes, .hamstrings, .quads, .forearms],
              movesLike: ["trap-bar-deadlift", "barbell-romanian-deadlift", "barbell-good-morning"],
              aliases: ["conventional deadlift", "conventional barbell pull"]),
        Entry("barbell-overhead-press", "Barbell Overhead Press", .barbell, .shoulders, .moderate, .frontPress, [.triceps, .abs], was: .high,
              movesLike: ["dumbbell-shoulder-press", "dumbbell-arnold-press"],
              aliases: ["OHP", "military press", "military bar press", "barbell shoulder press", "barbell strict press", "BB OHP", "strict press"]),
        Entry("dumbbell-shoulder-press", "Dumbbell Shoulder Press", .dumbbell, .shoulders, .moderate, .overhead.braced, [.triceps, .abs],
              movesLike: ["barbell-overhead-press", "dumbbell-arnold-press"],
              aliases: ["dumbbell overhead press", "DB OHP"]),
        Entry("dumbbell-lateral-raise", "Dumbbell Lateral Raise", .dumbbell, .shoulders, .low, .lateralRaise,
              movesLike: ["cable-lateral-raise"],
              aliases: ["dumbbell side raise", "DB lat raise"]),
        Entry("cable-lateral-raise", "Cable Lateral Raise", .cable, .shoulders, .low, .lateralRaise,
              movesLike: ["dumbbell-lateral-raise"],
              aliases: ["cable side raise", "low pulley lateral raise"]),
        Entry("dumbbell-reverse-fly", "Dumbbell Reverse Fly", .dumbbell, .shoulders, .low, .reverseFly, [.back],
              movesLike: ["cable-face-pull"],
              aliases: ["rear delt dumbbell fly", "bent over dumbbell flye", "rear delt fly", "back fly"]),
        Entry("cable-face-pull", "Cable Face Pull", .cable, .shoulders, .low, .facePull, [.back],
              movesLike: ["dumbbell-reverse-fly"],
              aliases: ["rope face pull", "high cable face pull"]),
        Entry("barbell-curl", "Barbell Curl", .barbell, .biceps, .low, .curl, [.forearms],
              movesLike: ["ez-bar-curl", "dumbbell-curl", "cable-curl"],
              aliases: ["straight bar curl", "barbell biceps curl"]),
        Entry("dumbbell-curl", "Dumbbell Curl", .dumbbell, .biceps, .low, .supinatingCurl, [.forearms],
              movesLike: ["barbell-curl", "incline-dumbbell-curl", "cable-curl"],
              aliases: ["dumbbell biceps curl", "DB arm curl"]),
        Entry("dumbbell-hammer-curl", "Dumbbell Hammer Curl", .dumbbell, .biceps, .low, .curl, [.forearms],
              movesLike: ["cable-rope-hammer-curl", "ez-bar-reverse-curl", "dumbbell-curl"],
              aliases: ["neutral grip dumbbell curl", "DB hammer"]),
        Entry("cable-curl", "Cable Curl", .cable, .biceps, .low, .curl, [.forearms],
              movesLike: ["barbell-curl", "dumbbell-curl", "ez-bar-preacher-curl"],
              aliases: ["low pulley biceps curl", "cable biceps curl"]),
        Entry("cable-triceps-pushdown", "Cable Triceps Pushdown", .cable, .triceps, .low, .triceps,
              movesLike: ["cable-overhead-extension", "barbell-skull-crusher", "dumbbell-triceps-extension"],
              aliases: ["Pushdown", "triceps pressdown", "cable push-down"]),
        Entry("cable-overhead-extension", "Cable Overhead Extension", .cable, .triceps, .low, .triceps, [.shoulders],
              movesLike: ["dumbbell-triceps-extension", "barbell-skull-crusher", "cable-triceps-pushdown"],
              aliases: ["overhead cable triceps extension", "high pulley overhead extension", "cable overhead triceps extension"]),
        Entry("dumbbell-triceps-extension", "Dumbbell Triceps Extension", .dumbbell, .triceps, .low, .triceps, [.shoulders],
              movesLike: ["cable-overhead-extension", "barbell-skull-crusher", "cable-triceps-pushdown"],
              aliases: ["overhead dumbbell triceps extension", "DB French press", "dumbbell overhead triceps extension"]),
        Entry("barbell-skull-crusher", "Barbell Skull Crusher", .barbell, .triceps, .low, .triceps, [.shoulders],
              movesLike: ["ez-bar-skull-crusher", "dumbbell-triceps-extension", "cable-overhead-extension"],
              aliases: ["barbell lying triceps extension", "barbell skullcrusher", "skullcrusher", "lying triceps extension"]),
        Entry("barbell-back-squat", "Barbell Back Squat", .barbell, .quads, .high, .squat, [.glutes, .hamstrings, .abs],
              movesLike: ["barbell-front-squat", "smith-machine-squat", "goblet-squat"],
              aliases: ["back squat", "barbell squat"]),
        Entry("barbell-front-squat", "Barbell Front Squat", .barbell, .quads, .high, .squat, [.glutes, .abs],
              movesLike: ["barbell-back-squat", "goblet-squat", "smith-machine-squat"],
              aliases: ["front rack barbell squat", "front rack squat"]),
        Entry("goblet-squat", "Goblet Squat", .kettlebell, .quads, .moderate, .squat, [.glutes, .abs],
              movesLike: ["dumbbell-goblet-squat", "barbell-front-squat", "barbell-back-squat"],
              aliases: ["kettlebell goblet squat", "KB goblet"]),
        Entry("dumbbell-bulgarian-split-squat", "Dumbbell Bulgarian Split Squat", .dumbbell, .quads, .high, .lunge, [.glutes, .hamstrings],
              movesLike: ["split-squat", "reverse-lunge", "dumbbell-walking-lunge"],
              aliases: ["dumbbell rear foot elevated split squat", "DB Bulgarian", "DB RFESS", "BSS", "RFESS", "rear foot elevated split squat"]),
        Entry("dumbbell-walking-lunge", "Dumbbell Walking Lunge", .dumbbell, .quads, .high, .lunge, [.glutes, .hamstrings], was: .moderate,
              movesLike: ["reverse-lunge", "split-squat", "dumbbell-bulgarian-split-squat"],
              aliases: ["walking dumbbell lunges", "DB traveling lunge"]),
        Entry("leg-press", "Leg Press", .legPress, .quads, .high, .legPress, [.glutes, .hamstrings],
              movesLike: ["hack-squat", "smith-machine-squat", "barbell-back-squat"],
              aliases: ["sled leg press", "machine leg press"]),
        Entry("leg-extension", "Leg Extension", .machine, .quads, .low, .legExtension, equipmentName: "Leg Extension",
              aliases: ["seated knee extension", "quad extension"]),
        Entry("barbell-romanian-deadlift", "Barbell Romanian Deadlift", .barbell, .hamstrings, .high, .hinge, [.glutes, .back, .forearms],
              movesLike: ["dumbbell-romanian-deadlift", "barbell-good-morning", "cable-pull-through"],
              aliases: ["RDL", "BB RDL", "Romanian barbell pull", "stiff leg deadlift", "SLDL"]),
        Entry("dumbbell-romanian-deadlift", "Dumbbell Romanian Deadlift", .dumbbell, .hamstrings, .moderate, .hinge, [.glutes, .back, .forearms],
              movesLike: ["barbell-romanian-deadlift", "single-leg-romanian-deadlift", "cable-pull-through"],
              aliases: ["RDL", "DB RDL", "dumbbell Romanian pull", "dumbbell stiff leg deadlift", "DB SLDL"]),
        Entry("seated-leg-curl", "Seated Leg Curl", .machine, .hamstrings, .low, .legCurl,
              equipmentName: "Seated Leg Curl", movesLike: ["lying-leg-curl", "sliding-leg-curl"],
              aliases: ["seated hamstring curl", "sitting leg curl"]),
        Entry("lying-leg-curl", "Lying Leg Curl", .machine, .hamstrings, .low, .legCurl,
              equipmentName: "Lying Leg Curl", movesLike: ["seated-leg-curl", "sliding-leg-curl"],
              aliases: ["prone leg curl", "lying hamstring curl"]),
        Entry("barbell-hip-thrust", "Barbell Hip Thrust", .barbell, .glutes, .high, .bridge.braced, [.hamstrings, .abs],
              movesLike: ["smith-machine-hip-thrust", "glute-bridge", "cable-glute-kickback"],
              aliases: ["barbell glute thrust", "BB hip drive"]),
        Entry("glute-bridge", "Glute Bridge", .bodyweight, .glutes, .low, .bridge, [.hamstrings],
              movesLike: ["single-leg-glute-bridge", "barbell-hip-thrust", "smith-machine-hip-thrust"],
              aliases: ["bodyweight hip bridge", "floor glute bridge"]),
        Entry("cable-glute-kickback", "Cable Glute Kickback", .cable, .glutes, .low, .kickback, [.hamstrings],
              movesLike: ["glute-bridge", "barbell-hip-thrust", "cable-pull-through"],
              aliases: ["cable hip extension", "ankle strap kickback", "cable kickback", "standing glute kickback", "45 degree kickback"]),
        Entry("cable-pull-through", "Cable Pull Through", .cable, .glutes, .low, .hinge, [.hamstrings],
              movesLike: ["kettlebell-swing", "barbell-romanian-deadlift", "dumbbell-romanian-deadlift"],
              aliases: ["rope pull through", "cable hip hinge", "glute pull through"]),
        Entry("standing-calf-raise", "Standing Calf Raise", .machine, .calves, .low, .calf,
              equipmentName: "Calf Raise", movesLike: ["seated-calf-raise", "dumbbell-calf-raise"],
              aliases: ["standing heel raise", "standing calf machine"]),
        Entry("seated-calf-raise", "Seated Calf Raise", .machine, .calves, .low, .calf,
              equipmentName: "Seated Calf", movesLike: ["standing-calf-raise", "dumbbell-calf-raise"],
              aliases: ["seated heel raise", "bent knee calf raise"]),
        Entry("dumbbell-calf-raise", "Dumbbell Calf Raise", .dumbbell, .calves, .low, .calf,
              movesLike: ["standing-calf-raise", "seated-calf-raise"],
              aliases: ["dumbbell heel raise", "standing DB calf raise"]),
        Entry("crunch", "Crunch", .bodyweight, .abs, .low, .crunch,
              movesLike: ["cable-crunch", "sit-up"],
              aliases: ["abdominal crunch", "floor crunch"]),
        Entry("hanging-knee-raise", "Hanging Knee Raise", .bodyweight, .abs, .low, .legRaise, [.forearms],
              movesLike: ["hanging-leg-raise", "mountain-climber"],
              aliases: ["hanging knee tuck", "bent knee hanging raise", "HKR"]),
        Entry("cable-crunch", "Cable Crunch", .cable, .abs, .low, .crunch,
              movesLike: ["crunch", "sit-up"],
              aliases: ["kneeling rope crunch", "pulley crunch", "rope crunch"]),
        Entry("cable-woodchop", "Cable Woodchop", .cable, .obliques, .low, .chop, [.abs],
              movesLike: ["russian-twist"],
              aliases: ["cable wood chop", "diagonal cable rotation"]),
        Entry("side-plank", "Side Plank", .bodyweight, .obliques, .low, .sidePlank, [.abs],
              aliases: ["side bridge", "lateral plank"]),
        Entry("dumbbell-wrist-curl", "Dumbbell Wrist Curl", .dumbbell, .forearms, .low, .wristCurl,
              movesLike: ["barbell-wrist-curl"],
              aliases: ["dumbbell wrist flexion", "palms up DB wrist curl"]),
        Entry("dumbbell-reverse-wrist-curl", "Dumbbell Reverse Wrist Curl", .dumbbell, .forearms, .low, .reverseWristCurl,
              movesLike: ["barbell-reverse-wrist-curl"],
              aliases: ["dumbbell wrist extension", "palms down DB wrist curl"]),
        // Added for the home and small gym templates. Smith machine lifts use `.machine`.
        Entry("dumbbell-goblet-squat", "Dumbbell Goblet Squat", .dumbbell, .quads, .moderate, .squat, [.glutes, .abs],
              movesLike: ["goblet-squat", "barbell-front-squat", "smith-machine-squat"],
              aliases: ["DB goblet", "single dumbbell goblet squat"]),
        Entry("sliding-leg-curl", "Sliding Leg Curl", .bodyweight, .hamstrings, .low, .hipsHeldLegCurl,
              movesLike: ["nordic-hamstring-curl", "lying-leg-curl", "seated-leg-curl"],
              aliases: ["slider hamstring curl", "towel leg curl"]),
        Entry("smith-machine-squat", "Smith Machine Squat", .machine, .quads, .high, .squat, [.glutes, .abs],
              equipmentName: "Smith Machine", movesLike: ["barbell-back-squat", "hack-squat", "barbell-front-squat"],
              aliases: ["Smith back squat", "guided bar squat"]),
        Entry("smith-machine-hip-thrust", "Smith Machine Hip Thrust", .machine, .glutes, .high, .bridge.braced, [.abs],
              equipmentName: "Smith Machine", movesLike: ["barbell-hip-thrust", "glute-bridge", "cable-glute-kickback"],
              aliases: ["Smith glute thrust", "guided bar hip thrust"]),
        Entry("cable-hip-abduction", "Cable Hip Abduction", .cable, .glutes, .low, .hipAbduction,
              movesLike: ["machine-hip-abduction"],
              aliases: ["cable leg abduction", "ankle strap side leg raise", "standing cable abduction", "fire hydrant", "cable fire hydrant"]),
        // Added for the second set of built-in templates.
        Entry("hack-squat", "Hack Squat", .machine, .quads, .high, .hackSquat, [.glutes],
              equipmentName: "Hack Squat", movesLike: ["leg-press", "smith-machine-squat", "barbell-back-squat"],
              aliases: ["hack sled squat", "machine hack squat"]),
        Entry("chest-supported-dumbbell-row", "Chest Supported Dumbbell Row", .dumbbell, .back, .moderate, .row, [.biceps, .forearms],
              movesLike: ["seated-cable-row", "one-arm-dumbbell-row", "barbell-row"],
              aliases: ["incline bench dumbbell row", "prone DB row", "dumbbell row"]),
        Entry("dip", "Dip", .bodyweight, .chest, .moderate, .dip, [.triceps, .shoulders],
              movesLike: ["weighted-dip", "close-grip-bench-press", "push-up"],
              aliases: ["parallel bar dip", "bodyweight dip"]),
        Entry("close-grip-bench-press", "Close Grip Bench Press", .barbell, .triceps, .moderate, .closeGripBench, [.chest, .shoulders], was: .high,
              movesLike: ["barbell-bench-press", "dip", "dumbbell-bench-press"],
              aliases: ["narrow grip bench press", "CGBP", "narrow bar bell bench", "close grip barbell bench press"]),
        Entry("incline-dumbbell-curl", "Incline Dumbbell Curl", .dumbbell, .biceps, .low, .curl, [.forearms],
              movesLike: ["dumbbell-curl", "barbell-curl", "cable-curl"],
              aliases: ["incline bench biceps curl", "incline DB biceps curl"]),
        Entry("hanging-leg-raise", "Hanging Leg Raise", .bodyweight, .abs, .low, .legRaise, [.forearms],
              movesLike: ["hanging-knee-raise", "lying-leg-raise", "mountain-climber"],
              aliases: ["hanging straight leg raise", "straight leg hanging lift", "HLR"]),
        // Loadable bodyweight: a weight of 0 is bodyweight alone. See `adoptOwnCopies`.
        Entry("weighted-pull-up", "Weighted Pull-Ups", .loadableBodyweight, .back, .moderate, .pullUp.braced, [.biceps, .forearms, .abs],
              movesLike: ["pull-up", "lat-pulldown", "chin-up"],
              aliases: ["loaded pull-up", "pull-up with weight"]),
        Entry("weighted-dip", "Weighted Dips", .loadableBodyweight, .chest, .moderate, .dip, [.triceps, .shoulders],
              movesLike: ["dip", "close-grip-bench-press", "push-up"],
              aliases: ["loaded parallel bar dip", "dip with weight"]),
        Entry("sit-up", "Sit-Up", .loadableBodyweight, .abs, .low, .trunkAndHipFlexion, [.obliques],
              movesLike: ["reverse-crunch", "crunch", "cable-crunch"],
              aliases: ["floor sit-up", "abdominal situp"]),
        Entry("lateral-lunge", "Lateral Lunge", .loadableBodyweight, .quads, .moderate, .lateralLunge, [.glutes, .adductors, .hamstrings],
              movesLike: ["reverse-lunge", "split-squat", "dumbbell-walking-lunge"],
              aliases: ["side lunge", "sideways lunge"]),
        Entry("ab-wheel-rollout", "Ab Wheel Rollout", .bodyweight, .abs, .low, .rollout, [.obliques, .shoulders], equipmentName: "Ab Wheel",
              movesLike: ["crunch", "cable-crunch"],
              aliases: ["ab roller", "kneeling wheel rollout"]),
        Entry("single-leg-romanian-deadlift", "Single-Leg Romanian Deadlift", .loadableBodyweight, .hamstrings, .moderate, .singleLegHinge, [.glutes, .back],
              movesLike: ["dumbbell-romanian-deadlift", "barbell-romanian-deadlift", "cable-pull-through"],
              aliases: ["RDL", "single leg RDL", "SL RDL", "one leg Romanian deadlift"]),
        Entry("mountain-climber", "Mountain Climber", .bodyweight, .abs, .low, .mountainClimber, [.shoulders, .quads],
              movesLike: ["hanging-knee-raise", "hanging-leg-raise"],
              aliases: ["running plank", "alternating plank knee drive"]),
        Entry("split-squat", "Split Squat", .loadableBodyweight, .quads, .moderate, .lunge, [.glutes, .hamstrings],
              movesLike: ["dumbbell-bulgarian-split-squat", "reverse-lunge", "dumbbell-walking-lunge"],
              aliases: ["stationary split squat", "static lunge"]),
        Entry("trap-bar-deadlift", "Trap Bar Deadlift", .barbell, .quads, .high, .trapBarDeadlift, [.glutes, .hamstrings, .back, .forearms], equipmentName: "Trap Bar",
              movesLike: ["sumo-deadlift", "barbell-deadlift", "barbell-back-squat"],
              aliases: ["hex bar deadlift", "trap bar pull", "TBDL", "HBDL"]),
        Entry("burpee", "Burpee", .bodyweight, .quads, .moderate, .burpee, [.chest, .glutes, .shoulders],
              aliases: ["squat thrust with jump", "burpies"]),
        Entry("dumbbell-arnold-press", "Dumbbell Arnold Press", .dumbbell, .shoulders, .moderate, .arnoldPress, [.triceps],
              movesLike: ["dumbbell-shoulder-press", "barbell-overhead-press"],
              aliases: ["Arnold shoulder press", "rotating dumbbell press"]),
        Entry("machine-chest-press", "Machine Chest Press", .machine, .chest, .moderate, .bench, [.triceps, .shoulders],
              movesLike: ["barbell-bench-press", "dumbbell-bench-press", "push-up"],
              aliases: ["seated machine chest press", "lever chest press", "machine bench press", "flat machine press", "leverage chest press", "leverage machine chest press", "chest press leverage machine", "chest press machine"]),
        Entry("dumbbell-shrug", "Dumbbell Shrug", .dumbbell, .back, .low, .shrug, [.forearms],
              movesLike: ["barbell-shrug", "trap-bar-shrug"],
              aliases: ["dumbbell shoulder shrug", "DB trap shrug"]),
        Entry("barbell-good-morning", "Barbell Good Morning", .barbell, .hamstrings, .moderate, .goodMorning, [.glutes, .back, .abs],
              movesLike: ["barbell-romanian-deadlift", "barbell-deadlift", "kettlebell-swing"],
              aliases: ["good morning", "shouldered barbell hip hinge"]),
        Entry("reverse-lunge", "Reverse Lunge", .loadableBodyweight, .quads, .moderate, .lunge, [.glutes, .hamstrings],
              movesLike: ["split-squat", "dumbbell-walking-lunge", "dumbbell-bulgarian-split-squat"],
              aliases: ["step back lunge", "backward lunge"]),
        Entry("kettlebell-swing", "Kettlebell Swing", .kettlebell, .glutes, .moderate, .swing, [.hamstrings, .back, .abs],
              movesLike: ["cable-pull-through", "barbell-romanian-deadlift", "barbell-hip-thrust"],
              aliases: ["two hand kettlebell swing", "KB hip swing", "2 handed kettlebell swing", "KBS"]),
        Entry("ez-bar-preacher-curl", "EZ-Bar Preacher Curl", .barbell, .biceps, .low, .curl, [.forearms], equipmentName: "EZ Bar",
              movesLike: ["barbell-curl", "dumbbell-curl", "cable-curl"],
              aliases: ["preacher bench EZ bar curl", "EZ Scott curl", "Scott curl"]),
        Entry("russian-twist", "Russian Twist", .loadableBodyweight, .obliques, .low, .twist, [.abs],
              movesLike: ["cable-woodchop"],
              aliases: ["seated torso twist", "seated Russian twist"]),

        // Chest.
        Entry("decline-barbell-bench-press", "Decline Barbell Bench Press", .barbell, .chest, .moderate, .bench, [.triceps, .shoulders],
              movesLike: ["barbell-bench-press", "dumbbell-floor-press", "machine-chest-press"],
              aliases: ["decline barbell chest press", "decline BB bench"]),
        Entry("dumbbell-floor-press", "Dumbbell Floor Press", .dumbbell, .chest, .moderate, .bench, [.triceps, .shoulders],
              movesLike: ["dumbbell-bench-press", "barbell-bench-press", "machine-chest-press"],
              aliases: ["floor dumbbell chest press", "DB press from floor"]),
        Entry("dumbbell-fly", "Dumbbell Fly", .dumbbell, .chest, .low, .fly, [.shoulders],
              movesLike: ["cable-chest-fly", "pec-deck", "incline-dumbbell-fly"],
              aliases: ["flat dumbbell flye", "DB chest fly"]),
        Entry("incline-dumbbell-fly", "Incline Dumbbell Fly", .dumbbell, .chest, .low, .inclineFly, [.shoulders],
              movesLike: ["dumbbell-fly", "cable-chest-fly", "pec-deck"],
              aliases: ["incline chest flye", "incline DB chest fly"]),
        Entry("pec-deck", "Pec Deck", .machine, .chest, .low, .fly, [.shoulders],
              equipmentName: "Pec Deck", movesLike: ["cable-chest-fly", "dumbbell-fly", "incline-dumbbell-fly"],
              aliases: ["machine chest fly", "butterfly machine", "pec deck fly"]),
        Entry("incline-push-up", "Incline Push Up", .bodyweight, .chest, .moderate, .pushUp, [.triceps, .shoulders, .abs],
              movesLike: ["push-up", "dumbbell-bench-press", "machine-chest-press"],
              aliases: ["hands elevated push-up", "incline press-up"]),

        // Back and shoulders.
        Entry("inverted-row", "Inverted Row", .loadableBodyweight, .back, .moderate, .invertedRow, [.biceps, .forearms, .abs],
              movesLike: ["barbell-row", "seated-cable-row", "chest-supported-dumbbell-row"],
              aliases: ["bodyweight row", "Australian pull-up", "body row", "supine row"]),
        Entry("pendlay-row", "Pendlay Row", .barbell, .back, .moderate, .bentOverRow, [.biceps, .forearms, .abs],
              movesLike: ["barbell-row", "one-arm-dumbbell-row", "seated-cable-row"],
              aliases: ["dead stop barbell row", "barbell row from floor"]),
        Entry("machine-high-row", "Machine High Row", .machine, .back, .moderate, .row, [.biceps, .forearms],
              movesLike: ["seated-cable-row", "chest-supported-dumbbell-row", "lat-pulldown"],
              aliases: ["high row machine", "lever high row"]),
        Entry("neutral-grip-lat-pulldown", "Neutral Grip Lat Pulldown", .cable, .back, .moderate, .pullUp, [.biceps, .forearms],
              movesLike: ["lat-pulldown", "pull-up", "chin-up"],
              aliases: ["parallel grip lat pulldown", "neutral handle pulldown"]),
        Entry("barbell-shrug", "Barbell Shrug", .barbell, .back, .low, .shrug, [.forearms],
              movesLike: ["dumbbell-shrug", "trap-bar-shrug"],
              aliases: ["barbell shoulder shrug", "BB trap shrug"]),
        Entry("trap-bar-shrug", "Trap Bar Shrug", .barbell, .back, .low, .shrug, [.forearms], equipmentName: "Trap Bar",
              movesLike: ["barbell-shrug", "dumbbell-shrug"],
              aliases: ["hex bar shrug", "trap bar shoulder shrug"]),
        Entry("machine-shoulder-press", "Machine Shoulder Press", .machine, .shoulders, .moderate, .overhead, [.triceps],
              movesLike: ["dumbbell-shoulder-press", "barbell-overhead-press", "dumbbell-arnold-press"],
              aliases: ["seated machine overhead press", "lever shoulder press"]),
        Entry("single-arm-kettlebell-press", "Single-Arm Kettlebell Press", .kettlebell, .shoulders, .moderate, .singleArmPress, [.triceps, .abs],
              movesLike: ["dumbbell-shoulder-press", "barbell-overhead-press", "machine-shoulder-press"],
              aliases: ["one arm KB overhead press", "single kettlebell shoulder press"]),

        // Arms and forearms.
        Entry("ez-bar-curl", "EZ-Bar Curl", .barbell, .biceps, .low, .curl, [.forearms], equipmentName: "EZ Bar",
              movesLike: ["barbell-curl", "dumbbell-curl", "cable-curl"],
              aliases: ["curl bar biceps curl", "EZ biceps curl"]),
        Entry("ez-bar-reverse-curl", "EZ-Bar Reverse Curl", .barbell, .biceps, .low, .curl, [.forearms], equipmentName: "EZ Bar",
              movesLike: ["dumbbell-hammer-curl", "cable-rope-hammer-curl", "ez-bar-curl"],
              aliases: ["overhand EZ curl", "reverse grip curl bar curl"]),
        Entry("ez-bar-skull-crusher", "EZ-Bar Skull Crusher", .barbell, .triceps, .low, .triceps, equipmentName: "EZ Bar",
              movesLike: ["barbell-skull-crusher", "dumbbell-triceps-extension", "cable-triceps-pushdown"],
              aliases: ["lying EZ bar triceps extension", "EZ skullcrusher", "skullcrusher", "lying triceps extension"]),
        Entry("dumbbell-concentration-curl", "Dumbbell Concentration Curl", .dumbbell, .biceps, .low, .curl, [.forearms],
              movesLike: ["ez-bar-preacher-curl", "dumbbell-curl", "incline-dumbbell-curl"],
              aliases: ["seated concentration curl", "single arm concentration curl"]),
        Entry("cable-rope-hammer-curl", "Cable Rope Hammer Curl", .cable, .biceps, .low, .curl, [.forearms],
              movesLike: ["dumbbell-hammer-curl", "ez-bar-reverse-curl", "cable-curl"],
              aliases: ["rope cable curl", "neutral grip rope curl"]),
        Entry("dumbbell-triceps-kickback", "Dumbbell Triceps Kickback", .dumbbell, .triceps, .low, .triceps,
              movesLike: ["cable-triceps-pushdown", "dumbbell-triceps-extension", "cable-overhead-extension"],
              aliases: ["bent over dumbbell triceps kickback", "DB kickback"]),
        Entry("barbell-wrist-curl", "Barbell Wrist Curl", .barbell, .forearms, .low, .wristCurl,
              movesLike: ["dumbbell-wrist-curl"],
              aliases: ["barbell wrist flexion", "palms up barbell wrist curl"]),
        Entry("barbell-reverse-wrist-curl", "Barbell Reverse Wrist Curl", .barbell, .forearms, .low, .reverseWristCurl,
              movesLike: ["dumbbell-reverse-wrist-curl"],
              aliases: ["barbell wrist extension", "palms down barbell wrist curl"]),

        // Legs and glutes.
        Entry("sumo-deadlift", "Sumo Deadlift", .barbell, .glutes, .high, .sumoDeadlift, [.quads, .adductors, .hamstrings, .back, .forearms],
              movesLike: ["barbell-deadlift", "trap-bar-deadlift", "kettlebell-deadlift"],
              aliases: ["wide stance barbell deadlift", "sumo pull"]),
        Entry("barbell-box-squat", "Barbell Box Squat", .barbell, .quads, .high, .squat, [.glutes, .abs],
              movesLike: ["barbell-back-squat", "barbell-front-squat", "smith-machine-squat"],
              aliases: ["squat to box", "box back squat"]),
        Entry("dumbbell-step-up", "Dumbbell Step Up", .dumbbell, .quads, .moderate, .lunge, [.glutes, .hamstrings],
              movesLike: ["dumbbell-bulgarian-split-squat", "reverse-lunge", "split-squat"],
              aliases: ["weighted dumbbell step up", "DB box step"]),
        Entry("kettlebell-deadlift", "Kettlebell Deadlift", .kettlebell, .glutes, .moderate, .hinge, [.hamstrings, .back, .forearms],
              movesLike: ["dumbbell-romanian-deadlift", "kettlebell-swing", "barbell-romanian-deadlift"],
              aliases: ["KB deadlift from floor", "kettlebell floor pull"]),
        Entry("single-leg-glute-bridge", "Single-Leg Glute Bridge", .bodyweight, .glutes, .low, .singleLegBridge, [.hamstrings],
              movesLike: ["glute-bridge", "barbell-hip-thrust", "cable-glute-kickback"],
              aliases: ["one leg hip bridge", "unilateral glute bridge"]),
        Entry("machine-hip-abduction", "Machine Hip Abduction", .machine, .glutes, .low, .hipAbduction,
              equipmentName: "Hip Abduction", movesLike: ["cable-hip-abduction"],
              aliases: ["seated hip abduction", "outer thigh machine", "abductor machine", "hip abductor"]),
        Entry("nordic-hamstring-curl", "Nordic Hamstring Curl", .bodyweight, .hamstrings, .moderate, .hipsHeldLegCurl,
              movesLike: ["sliding-leg-curl", "lying-leg-curl", "seated-leg-curl"],
              aliases: ["Nordic curl", "Nordic ham curl", "Russian leg curl"]),
        Entry("standing-single-leg-calf-raise", "Standing Single-Leg Calf Raise", .loadableBodyweight, .calves, .low, .calf,
              movesLike: ["standing-calf-raise", "dumbbell-calf-raise", "seated-calf-raise"],
              aliases: ["one leg standing heel raise", "unilateral standing calf raise"]),

        // Core.
        Entry("reverse-crunch", "Reverse Crunch", .bodyweight, .abs, .low, .trunkAndHipFlexion,
              movesLike: ["sit-up", "hanging-knee-raise", "crunch"],
              aliases: ["reverse abdominal crunch", "lying hip curl"]),
        Entry("machine-ab-crunch", "Machine Ab Crunch", .machine, .abs, .low, .crunch,
              movesLike: ["cable-crunch", "crunch", "sit-up"],
              aliases: ["seated machine crunch", "ab crunch machine"]),
        Entry("lying-leg-raise", "Lying Leg Raise", .bodyweight, .abs, .low, .legRaise,
              movesLike: ["hanging-leg-raise", "hanging-knee-raise", "reverse-crunch"],
              aliases: ["supine leg lift", "lying straight leg raise"]),

        // Smith machine.
        Entry("smith-machine-bench-press", "Smith Machine Bench Press", .machine, .chest, .moderate, .bench, [.triceps, .shoulders], equipmentName: "Smith Machine",
              movesLike: ["barbell-bench-press", "dumbbell-bench-press", "machine-chest-press"],
              aliases: ["Smith flat bench", "guided bar bench press"]),
        Entry("smith-machine-incline-bench-press", "Smith Machine Incline Bench Press", .machine, .chest, .moderate, .inclineBench, [.triceps, .shoulders], equipmentName: "Smith Machine",
              movesLike: ["incline-barbell-bench-press", "incline-dumbbell-bench-press", "smith-machine-bench-press"],
              aliases: ["Smith incline chest press", "guided bar incline bench"]),
        Entry("smith-machine-close-grip-bench-press", "Smith Machine Close Grip Bench Press", .machine, .triceps, .moderate, .closeGripBench, [.chest, .shoulders], equipmentName: "Smith Machine",
              movesLike: ["close-grip-bench-press", "smith-machine-bench-press", "dip"],
              aliases: ["Smith narrow grip bench press", "Smith CGBP"]),
        Entry("smith-machine-shoulder-press", "Smith Machine Shoulder Press", .machine, .shoulders, .moderate, .frontPress, [.triceps], equipmentName: "Smith Machine",
              movesLike: ["barbell-overhead-press", "machine-shoulder-press", "dumbbell-shoulder-press"],
              aliases: ["Smith overhead press", "Smith OHP"]),
        Entry("smith-machine-row", "Smith Machine Row", .machine, .back, .moderate, .bentOverRow, [.biceps, .forearms], equipmentName: "Smith Machine",
              movesLike: ["barbell-row", "pendlay-row", "seated-cable-row"],
              aliases: ["Smith bent over row", "guided bar row"]),
        Entry("smith-machine-shrug", "Smith Machine Shrug", .machine, .back, .low, .shrug, [.forearms], equipmentName: "Smith Machine",
              movesLike: ["barbell-shrug", "dumbbell-shrug", "trap-bar-shrug"],
              aliases: ["Smith shoulder shrug", "guided bar shrug"]),
        Entry("smith-machine-romanian-deadlift", "Smith Machine Romanian Deadlift", .machine, .hamstrings, .high, .hinge, [.glutes, .back], equipmentName: "Smith Machine",
              movesLike: ["barbell-romanian-deadlift", "dumbbell-romanian-deadlift", "barbell-good-morning"],
              aliases: ["RDL", "Smith RDL", "guided bar Romanian deadlift"]),
        Entry("smith-machine-front-squat", "Smith Machine Front Squat", .machine, .quads, .high, .squat, [.glutes, .abs], equipmentName: "Smith Machine",
              movesLike: ["barbell-front-squat", "smith-machine-squat", "barbell-back-squat"],
              aliases: ["Smith front rack squat", "guided bar front squat"]),
        Entry("smith-machine-split-squat", "Smith Machine Split Squat", .machine, .quads, .moderate, .lunge, [.glutes, .hamstrings], equipmentName: "Smith Machine",
              movesLike: ["split-squat", "dumbbell-bulgarian-split-squat", "reverse-lunge"],
              aliases: ["Smith stationary lunge", "guided bar split squat"]),
        Entry("smith-machine-bulgarian-split-squat", "Smith Machine Bulgarian Split Squat", .machine, .quads, .high, .lunge, [.glutes, .hamstrings], equipmentName: "Smith Machine",
              movesLike: ["dumbbell-bulgarian-split-squat", "split-squat", "smith-machine-split-squat"],
              aliases: ["Smith rear foot elevated split squat", "Smith RFESS", "BSS", "RFESS", "rear foot elevated split squat"]),
        Entry("smith-machine-reverse-lunge", "Smith Machine Reverse Lunge", .machine, .quads, .moderate, .lunge, [.glutes, .hamstrings], equipmentName: "Smith Machine",
              movesLike: ["reverse-lunge", "split-squat", "dumbbell-walking-lunge"],
              aliases: ["Smith step back lunge", "Smith backward lunge"]),
        Entry("smith-machine-calf-raise", "Smith Machine Calf Raise", .machine, .calves, .low, .calf, equipmentName: "Smith Machine",
              movesLike: ["standing-calf-raise", "dumbbell-calf-raise", "seated-calf-raise"],
              aliases: ["Smith standing heel raise", "guided bar calf raise"]),

        // Back.
        Entry("straight-arm-cable-pulldown", "Straight-Arm Cable Pulldown", .cable, .back, .low, .straightArmPulldown,
              movesLike: ["lat-pulldown", "dumbbell-pullover", "neutral-grip-lat-pulldown"],
              aliases: ["straight arm lat pulldown", "cable pullover", "straight arm pushdown"]),
        Entry("single-arm-cable-row", "Single-Arm Cable Row", .cable, .back, .moderate, .oneArmRow, [.biceps, .forearms],
              movesLike: ["seated-cable-row", "one-arm-dumbbell-row", "chest-supported-dumbbell-row"],
              aliases: ["one arm cable row", "unilateral pulley row"]),
        Entry("t-bar-row", "T-Bar Row", .machine, .back, .moderate, .bentOverRow, [.biceps, .forearms, .abs], equipmentName: "Landmine",
              movesLike: ["landmine-row", "barbell-row", "pendlay-row"],
              aliases: ["T-bar bent over row", "T bar back row"]),
        Entry("landmine-row", "Landmine Row", .machine, .back, .moderate, .oneArmRow, [.biceps, .forearms], equipmentName: "Landmine",
              movesLike: ["t-bar-row", "one-arm-dumbbell-row", "barbell-row"],
              aliases: ["landmine barbell row", "anchored barbell row"]),
        Entry("barbell-seal-row", "Barbell Seal Row", .barbell, .back, .moderate, .row, [.biceps, .forearms],
              movesLike: ["chest-supported-dumbbell-row", "barbell-row", "pendlay-row"],
              aliases: ["prone barbell row", "bench supported barbell row"]),
        Entry("rack-pull", "Rack Pull", .barbell, .back, .high, .deadlift, [.glutes, .hamstrings, .forearms],
              movesLike: ["barbell-deadlift", "trap-bar-deadlift", "barbell-romanian-deadlift"],
              aliases: ["partial deadlift from pins", "pin pull"]),

        // Chest and shoulders.
        Entry("dumbbell-pullover", "Dumbbell Pullover", .dumbbell, .back, .low, .pullover, [.chest, .triceps],
              movesLike: ["straight-arm-cable-pulldown", "lat-pulldown", "dumbbell-fly"],
              aliases: ["dumbbell pull over", "lying DB pullover"]),
        Entry("reverse-pec-deck", "Reverse Pec Deck", .machine, .shoulders, .low, .reverseFly, [.back], equipmentName: "Pec Deck",
              movesLike: ["dumbbell-reverse-fly", "cable-reverse-fly", "cable-face-pull"],
              aliases: ["rear delt machine fly", "reverse butterfly machine", "rear delt fly", "back fly"]),
        Entry("cable-reverse-fly", "Cable Reverse Fly", .cable, .shoulders, .low, .reverseFly, [.back],
              movesLike: ["dumbbell-reverse-fly", "reverse-pec-deck", "cable-face-pull"],
              aliases: ["rear delt cable fly", "reverse cable crossover", "rear delt fly", "back fly"]),
        Entry("dumbbell-front-raise", "Dumbbell Front Raise", .dumbbell, .shoulders, .low, .frontRaise,
              movesLike: ["dumbbell-lateral-raise", "cable-lateral-raise", "dumbbell-shoulder-press"],
              aliases: ["dumbbell anterior raise", "DB forward raise"]),
        Entry("landmine-press", "Landmine Press", .machine, .shoulders, .moderate, .landminePress, [.chest, .triceps], equipmentName: "Landmine",
              movesLike: ["single-arm-kettlebell-press", "dumbbell-shoulder-press", "incline-dumbbell-bench-press"],
              aliases: ["angled barbell press", "anchored bar press"]),
        Entry("barbell-push-press", "Barbell Push Press", .barbell, .shoulders, .moderate, .pushPress, [.triceps, .quads, .abs],
              movesLike: ["barbell-overhead-press", "dumbbell-shoulder-press", "smith-machine-shoulder-press"],
              aliases: ["leg drive overhead press", "standing barbell push press"]),
        Entry("pike-push-up", "Pike Push Up", .bodyweight, .shoulders, .moderate, .overhead, [.triceps],
              movesLike: ["dumbbell-shoulder-press", "barbell-overhead-press", "push-up"],
              aliases: ["pike press-up", "hips elevated push-up"]),

        // Arms.
        Entry("dumbbell-preacher-curl", "Dumbbell Preacher Curl", .dumbbell, .biceps, .low, .curl, [.forearms],
              movesLike: ["ez-bar-preacher-curl", "machine-preacher-curl", "dumbbell-concentration-curl"],
              aliases: ["single arm preacher curl", "DB Scott curl", "Scott curl"]),
        Entry("dumbbell-spider-curl", "Dumbbell Spider Curl", .dumbbell, .biceps, .low, .curl, [.forearms],
              movesLike: ["dumbbell-preacher-curl", "incline-dumbbell-curl", "dumbbell-concentration-curl"],
              aliases: ["prone incline dumbbell curl", "DB spider"]),
        Entry("machine-preacher-curl", "Machine Preacher Curl", .machine, .biceps, .low, .curl, [.forearms],
              movesLike: ["ez-bar-preacher-curl", "dumbbell-preacher-curl", "cable-curl"],
              aliases: ["lever preacher curl", "machine Scott curl", "Scott curl"]),
        Entry("bench-dip", "Bench Dip", .loadableBodyweight, .triceps, .moderate, .dip, [.chest, .shoulders],
              movesLike: ["dip", "weighted-dip", "cable-triceps-pushdown"],
              aliases: ["triceps bench dip", "hands behind bench dip"]),

        // Legs and glutes.
        Entry("belt-squat", "Belt Squat", .machine, .quads, .high, .beltSquat, [.glutes, .hamstrings], equipmentName: "Belt Squat",
              movesLike: ["leg-press", "hack-squat", "barbell-back-squat"],
              aliases: ["hip belt squat", "belt loaded squat"]),
        Entry("safety-squat-bar-squat", "Safety Squat Bar Squat", .barbell, .quads, .high, .squat, [.glutes, .abs], equipmentName: "Safety Squat Bar",
              movesLike: ["barbell-back-squat", "barbell-front-squat", "barbell-box-squat"],
              aliases: ["SSB squat", "safety bar squat"]),
        Entry("machine-hip-adduction", "Machine Hip Adduction", .machine, .adductors, .low, .hipAdduction, equipmentName: "Hip Adduction",
              movesLike: ["cable-hip-adduction"],
              aliases: ["inner thigh machine", "seated hip adduction", "adductor machine", "hip adductor"]),
        Entry("back-extension", "Back Extension", .loadableBodyweight, .glutes, .low, .backExtension, [.hamstrings, .back], equipmentName: "Back Extension",
              movesLike: ["barbell-good-morning", "barbell-romanian-deadlift", "cable-pull-through"],
              aliases: ["hyperextension", "Roman chair extension", "45 degree back extension", "glute hyperextension"]),
        Entry("glute-ham-raise", "Glute Ham Raise", .loadableBodyweight, .hamstrings, .moderate, .gluteHamRaise, [.glutes], equipmentName: "GHD",
              movesLike: ["nordic-hamstring-curl", "lying-leg-curl", "sliding-leg-curl"],
              aliases: ["GHR", "glute ham developer raise"]),
        Entry("dumbbell-hip-thrust", "Dumbbell Hip Thrust", .dumbbell, .glutes, .moderate, .bridge.braced, [.hamstrings, .abs],
              movesLike: ["barbell-hip-thrust", "smith-machine-hip-thrust", "glute-bridge"],
              aliases: ["dumbbell glute thrust", "DB hip drive"]),
        Entry("barbell-glute-bridge", "Barbell Glute Bridge", .barbell, .glutes, .moderate, .bridge.braced, [.hamstrings, .abs],
              movesLike: ["barbell-hip-thrust", "glute-bridge", "smith-machine-hip-thrust"],
              aliases: ["floor barbell hip bridge", "BB glute bridge from floor"]),
        Entry("barbell-reverse-lunge", "Barbell Reverse Lunge", .barbell, .quads, .high, .lunge, [.glutes, .hamstrings],
              movesLike: ["reverse-lunge", "smith-machine-reverse-lunge", "split-squat"],
              aliases: ["barbell step back lunge", "BB backward lunge"]),
        Entry("leg-press-calf-raise", "Leg Press Calf Raise", .legPress, .calves, .low, .calf,
              movesLike: ["standing-calf-raise", "seated-calf-raise", "dumbbell-calf-raise"],
              aliases: ["calf press on leg press", "sled toe press"]),

        // Core.
        Entry("pallof-press", "Pallof Press", .cable, .obliques, .low, .pallofPress, [.abs],
              movesLike: ["cable-woodchop", "side-plank", "russian-twist"],
              aliases: ["Pallof", "cable anti rotation press", "standing antirotation press"]),
        Entry("dead-bug", "Dead Bug", .bodyweight, .abs, .low, .deadBug, [.obliques],
              movesLike: ["ab-wheel-rollout", "reverse-crunch", "lying-leg-raise"],
              aliases: ["supine alternating arm and leg extension", "deadbug exercise"]),
        Entry("decline-sit-up", "Decline Sit-Up", .loadableBodyweight, .abs, .low, .crunch, [.obliques],
              movesLike: ["sit-up", "crunch", "cable-crunch"],
              aliases: ["decline bench situp", "slant board sit-up"]),
    ].map { (entry: Entry) in
        // These entries have shipped. Keep exactly the rows older devices reconcile.
        var legacy = entry
        legacy.storedActions = entry.profile.storedMovements.map { .main($0, entry.profile.role) }
        return legacy
    } + gripCableAndBandEntries + gluteEntries + lowerBodyEntries

    /// Named equipment uses its base type for loading and its existing label for storage and sync.
    struct EquipmentOption: Hashable {
        let base: Equipment
        var name: String? = nil
        var displayName: String { name ?? base.displayName }
    }

    static let equipmentOptions: [EquipmentOption] = {
        let bases = Equipment.allCases.map { EquipmentOption(base: $0) }
        let named = entries.compactMap { entry in
            entry.equipmentName.map { EquipmentOption(base: entry.equipment, name: $0) }
        }
        return Set(bases + named).sorted { $0.displayName < $1.displayName }
    }()

    /// Built-in equipment by type, in the type's order: the plain type first, then its named equipment.
    static let equipmentOptionsByType: [(base: Equipment, options: [EquipmentOption])] = Equipment.allCases.map { base in
        let options = equipmentOptions.filter { $0.base == base }
        return (base, options.filter { $0.name == nil } + options.filter { $0.name != nil })
    }

    /// The lifter's own exercises that a built-in one now replaces, by catalog ID, as `matchingName` reads their names.
    static let replacedOwnNames: [String: Set<String>] = [
        "weighted-pull-up": ["weightedpullup", "weightedpullups", "weightpullup", "weightpullups"],
        "weighted-dip": ["weighteddip", "weighteddips", "weightdip", "weightdips"],
    ]

    /// "Weighted Pull-ups" and "weighted pullups" both read "weightedpullups".
    static func matchingName(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The built-in Cardio exercise behind every cardio step. It isn't in `entries`, so it isn't seeded:
    /// it's made the first time a cardio step is added, so only lifters who use Wind Run ever have it.
    static let cardioID = "cardio"

    /// The Cardio exercise, made if this store doesn't have it yet. Copies from two devices merge like any
    /// catalog exercise (`removeDuplicates`).
    @MainActor
    static func cardio(in context: ModelContext) -> Exercise {
        let id: String? = cardioID
        if let existing = try? context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.catalogID == id })).min(by: survivesBefore) {
            return existing
        }
        let exercise = Exercise(exerciseName: "Cardio", exerciseEquipment: .bodyweight, primaryMuscleFocus: .quads, fatigueLevel: .low)
        exercise.catalogID = cardioID
        context.insert(exercise)
        TraceLog.record(.data, "Made the Cardio exercise")
        return exercise
    }

    /// Bumped when catalog fatigue levels change, so each device moves its rows once.
    static let fatigueLevelsRevision = 1
    static let fatigueLevelsRevisionKey = "catalog.fatigueLevelsRevision"

    @MainActor
    static func seed(in context: ModelContext, defaults: UserDefaults = .standard) throws {
        var changed = try mergeExerciseRows(in: context)
        let existing = try context.fetch(FetchDescriptor<Exercise>())
        let existingByID = Dictionary(
            existing.compactMap { exercise in exercise.catalogID.map { ($0, exercise) } },
            uniquingKeysWith: { first, _ in first }
        )

        let updatesFatigue = defaults.integer(forKey: fatigueLevelsRevisionKey) < fatigueLevelsRevision

        for entry in entries {
            if let exercise = existingByID[entry.id] {
                changed = entry.backfill(exercise) || changed
                if updatesFatigue {
                    changed = entry.updateFatigueLevel(exercise) || changed
                }
            } else {
                context.insert(entry.makeExercise())
                changed = true
            }
        }

        let updatedMetadata = try MovementCatalog.reconcile(try context.fetch(FetchDescriptor<Exercise>()), in: context)
        if changed || updatedMetadata {
            try context.save()
        }
        // Only rows already on this device move. Rows iCloud brings in later, on a new iPhone or after
        // a reinstall, were moved by the device that saved them, and a level the lifter set again since
        // must stay. A device still on an older version moves its own rows once it updates.
        if updatesFatigue {
            defaults.set(fatigueLevelsRevision, forKey: fatigueLevelsRevisionKey)
        }
    }

    /// Merges copies of the same catalog exercise. A new device seeds the catalog before its
    /// synced data arrives, so both copies can end up stored. The oldest copy survives on every
    /// device, and rows that used a duplicate are pointed at it.
    /// The lifter's own copies of a newer built-in exercise become that exercise first (`adoptOwnCopies`).
    /// This runs at launch and after every iCloud import, so copies an older device syncs later move too.
    /// - Returns: Whether anything changed. The caller saves.
    @MainActor
    static func removeDuplicates(in context: ModelContext) throws -> Bool {
        let merged = try mergeExerciseRows(in: context)
        let updatedMetadata = try MovementCatalog.reconcile(try context.fetch(FetchDescriptor<Exercise>()), in: context)
        return merged || updatedMetadata
    }

    @MainActor
    private static func mergeExerciseRows(in context: ModelContext) throws -> Bool {
        var changed = try adoptOwnCopies(in: context)
        let catalogExercises = try context.fetch(FetchDescriptor<Exercise>()).filter { $0.catalogID != nil }

        for copies in Dictionary(grouping: catalogExercises, by: \.catalogID).values where copies.count > 1 {
            let oldestFirst = copies.sorted(by: survivesBefore)
            let survivor = oldestFirst[0]
            for duplicate in oldestFirst.dropFirst() {
                survivor.takeOverRows(of: duplicate)
                context.delete(duplicate)
            }
            TraceLog.record(.data, "Catalog dedupe: kept the oldest \(survivor.catalogID ?? "?"), deleted \(oldestFirst.count - 1) copies")
            changed = true
        }
        // An older device can sync a hip adduction exercise or workout after seeding.
        var adductorWorkouts = Set<Workout>()
        for exercise in catalogExercises where !exercise.isDeleted && exercise.catalogID.flatMap({ entriesByID[$0]?.primaryMuscle }) == .adductors {
            if exercise.primaryMuscle != .adductors {
                exercise.primaryMuscle = .adductors
                changed = true
            }
            let slots = (exercise.workoutExercisesValue ?? []) + (exercise.substitutedWorkoutExercisesValue ?? [])
            for slot in slots where slot.shownExercise === exercise {
                if let workout = slot.workoutValue { adductorWorkouts.insert(workout) }
            }
        }
        changed = try WorkoutLog.splitLegacyAdductorSets(in: adductorWorkouts, context: context) || changed
        // Only the iPhone fills names, so an older iPhone's snapshot never fights a newer watch over them.
        if SyncDevice.current == SyncDevice.iPhone {
            changed = try fillEquipmentNames(in: context) || changed
        }
        return changed
    }

    /// The copy every device keeps: the oldest. Rows saved before `createdAtValue` existed all read as
    /// the oldest, so ties go to the row seeded as built-in (no sync ID), then the lowest sync ID.
    /// Every field read here syncs, so every device keeps the same row.
    static func survivesBefore(_ a: Exercise, _ b: Exercise) -> Bool {
        if a.createdAtValue != b.createdAtValue { return a.createdAtValue < b.createdAtValue }
        switch (a.syncIDValue, b.syncIDValue) {
        case (nil, nil): return false
        case (nil, _): return true
        case (_, nil): return false
        case let (a?, b?): return a.uuidString < b.uuidString
        }
    }

    /// Gives built-in rows seeded before their equipment had a name that name, such as "Smith Machine".
    /// Display only. A row whose equipment type the lifter changed keeps what it shows.
    /// - Returns: Whether anything changed. The caller saves.
    @MainActor
    static func fillEquipmentNames(in context: ModelContext) throws -> Bool {
        let rows = try context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.catalogID != nil && $0.customEquipmentName == nil }))
        var changed = false
        for exercise in rows where !exercise.userCreated {
            guard let entry = exercise.catalogID.flatMap({ entriesByID[$0] }),
                  let name = entry.equipmentName,
                  exercise.equipment == entry.equipment
            else { continue }
            exercise.customEquipmentName = name
            changed = true
        }
        return changed
    }

    static let entriesByID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    /// Built-in entries by `matchingName`, so an own "smith machine squat" finds Smith Machine Squat.
    static let entriesByMatchingName = Dictionary(entries.map { (matchingName($0.name), $0) }, uniquingKeysWith: { first, _ in first })

    /// Turns the lifter's own exercise named like a newer built-in one (see `replacedOwnNames`) into that
    /// built-in exercise, in place, so every template, program and logged set that used it stays with it.
    /// It takes the built-in name, equipment and muscles, and keeps its own rep range, fatigue level and rest.
    /// Where the catalog row exists too, `removeDuplicates` then keeps whichever is older on every device.
    /// - Returns: Whether anything changed. The caller saves.
    @MainActor
    static func adoptOwnCopies(in context: ModelContext) throws -> Bool {
        let own = try context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.catalogID == nil && !$0.keepsCustomIdentity }))
        var changed = false
        for exercise in own where exercise.customEquipmentName == nil {
            let name = matchingName(exercise.exerciseName)
            guard
                let id = replacedOwnNames.first(where: { $0.value.contains(name) })?.key,
                let entry = entries.first(where: { $0.id == id })
            else {
                exercise.keepsCustomIdentity = true
                changed = true
                continue
            }
            exercise.catalogID = entry.id
            exercise.userCreatedValue = false
            exercise.exerciseName = entry.name
            exercise.equipment = entry.equipment
            exercise.primaryMuscle = entry.primaryMuscle
            exercise.secondaryMuscles = entry.secondaryMuscles
            Logger.sync.info("Moved an own exercise to the built-in \(entry.id, privacy: .public)")
            changed = true
        }
        return changed
    }
}
