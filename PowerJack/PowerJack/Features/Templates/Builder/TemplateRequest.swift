//
//  TemplateRequest.swift
//  PowerJack
//
//  What the lifter asks Build for Me for. Every value is kept inside the form's limits, so the
//  builder and its rules can trust it.
//

import Foundation

struct TemplateRequest: Hashable, Sendable {
    enum Lean: String, CaseIterable, Sendable {
        case freeWeights, mix, machines
    }

    static let sessionLengths = [45, 60, 75, 90]
    /// A travel plan's shorter sessions, which the form doesn't offer.
    static let travelSessionLengths = [20, 30, 45, 60]
    /// A travel plan can have one day a week; the form offers two or more.
    static let minimumWorkoutsPerWeek = 1
    /// Every kind the form offers. Loadable bodyweight comes with bodyweight (`Equipment.covers`).
    static let allEquipment = Set(Equipment.allCases.filter { $0 != .loadableBodyweight })
    static let allSetups = Set(ExerciseFilters.Setup.allCases)
    /// Named pieces the built-in exercises use, like the EZ bar, trap bar and ab wheel.
    static let catalogEquipmentNames = Set(ExerciseCatalog.equipmentOptions.compactMap(\.name))

    let type: TemplateType
    let workoutsPerWeek: Int
    let focus: [Muscle]
    let equipment: Set<Equipment>
    /// Named pieces the lifter doesn't have, like an EZ bar or a trap bar, though they have the kind.
    let missingEquipmentNames: Set<String>
    /// Kinds the lifter turned off, like leg press with machines on, which `equipment` alone would cover.
    let missingKinds: Set<Equipment>
    /// Lifts the lifter allows though their equipment is off, by ID.
    let allowedIDs: Set<String>
    let setups: Set<ExerciseFilters.Setup>
    let sessionMinutes: Int
    let lean: Lean
    let supersets: Bool
    /// Lifts the lifter's note rules out (`TemplateAvoid`), by ID.
    let excludedIDs: Set<String>

    init(
        type: TemplateType = .hypertrophy,
        workoutsPerWeek: Int = 4,
        focus: [Muscle] = [],
        equipment: Set<Equipment> = Self.allEquipment,
        missingEquipmentNames: Set<String> = [],
        missingKinds: Set<Equipment> = [],
        allowedIDs: Set<String> = [],
        setups: Set<ExerciseFilters.Setup> = Self.allSetups,
        sessionMinutes: Int = 60,
        lean: Lean = .mix,
        supersets: Bool = false,
        excludedIDs: Set<String> = []
    ) {
        self.type = type
        self.workoutsPerWeek = min(
            max(workoutsPerWeek, Self.minimumWorkoutsPerWeek),
            TemplateProgramDraft.maximumWorkoutsPerWeek
        )
        var seen = Set<Muscle>()
        self.focus = Array(focus.filter { seen.insert($0).inserted }.prefix(TemplateProgramDraft.maximumFocusMuscles))
        self.equipment = equipment
        self.missingEquipmentNames = missingEquipmentNames
        self.missingKinds = missingKinds
        self.allowedIDs = allowedIDs
        self.setups = setups
        // The nearest length the form or a travel plan offers.
        let lengths = Set(Self.travelSessionLengths + Self.sessionLengths).sorted()
        self.sessionMinutes = lengths.min { abs($0 - sessionMinutes) < abs($1 - sessionMinutes) } ?? 60
        self.lean = lean
        self.supersets = supersets
        self.excludedIDs = excludedIDs
    }

    /// The time estimate's limit. A travel plan's 20 and 30 minute sessions are held to their exercise
    /// cap (3 and 4) instead, since the estimate's 3 sets with full rests would leave only quick
    /// single-joint lifts, so they're timed like 45 minutes.
    var sessionSeconds: Int { max(sessionMinutes, Self.travelSessionLengths[2]) * 60 }

    /// The standard split for these days and this focus.
    var splitDays: [TemplateSplit.Day] { TemplateSplit.days(for: workoutsPerWeek, focus: focus) }
    /// The standard split's plain name, such as "Upper Lower 4x".
    var splitName: String { TemplateSplit.name(for: workoutsPerWeek, focus: focus) }

    /// The same request with these lifts ruled out too.
    func excluding(_ ids: Set<String>) -> TemplateRequest {
        TemplateRequest(type: type, workoutsPerWeek: workoutsPerWeek, focus: focus, equipment: equipment,
                        missingEquipmentNames: missingEquipmentNames, missingKinds: missingKinds,
                        allowedIDs: allowedIDs, setups: setups, sessionMinutes: sessionMinutes,
                        lean: lean, supersets: supersets, excludedIDs: excludedIDs.union(ids))
    }

    /// True when the lifter has the exercise's equipment, its named piece if it needs one, and every
    /// setup it needs, or allowed it anyway, and their note doesn't rule it out.
    func allows(_ exercise: BuilderExercise) -> Bool {
        guard !excludedIDs.contains(exercise.id) else { return false }
        if allowedIDs.contains(exercise.id) { return true }
        return equipment.contains { $0.covers(exercise.equipment) }
            && !missingKinds.contains(exercise.equipment)
            && !(exercise.equipmentName.map(missingEquipmentNames.contains) ?? false)
            && exercise.setups.isSubset(of: setups)
    }
}
