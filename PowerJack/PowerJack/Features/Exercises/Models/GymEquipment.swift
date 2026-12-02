//
//  GymEquipment.swift
//  PowerJack
//
//  The lifter's gym: the equipment they turned off in Settings or on Build for Me (one stored
//  `EquipmentChoice`), and the lifts they allow anyway. Lifts on equipment that's off are never
//  suggested, and rank last when searched. All of it stays on this device.
//

import Foundation

extension EquipmentChoice {
    /// True when every piece the exercise needs is on.
    func allows(_ exercise: Exercise) -> Bool { offItems(for: exercise).isEmpty }

    /// What's off that the exercise needs: its kind, its named piece, a bench or a pull-up bar.
    func offItems(for exercise: Exercise) -> [EquipmentItem] {
        var items: [EquipmentItem] = []
        // Loadable bodyweight needs bodyweight on, and itself.
        if exercise.equipment == .loadableBodyweight, !isOn(.bodyweight) { items.append(.kind(.bodyweight)) }
        if !isOn(exercise.equipment) { items.append(.kind(exercise.equipment)) }
        if let piece = exercise.customEquipmentName, !isOn(piece: piece) { items.append(.piece(piece)) }
        let words = ExerciseQuery.words(exercise.exerciseName)
        items += ExerciseFilters.Setup.allCases.filter { !isOn($0) && $0.isUsed(by: words) }.map(EquipmentItem.setup)
        return items
    }
}

/// Lifts the lifter allows though their equipment is off, by `StrengthLifts.key(for:)`.
enum AllowedLifts {
    static let storageKey = "equipment.allowedLifts"

    static var saved: Set<String> { read(UserDefaults.standard.string(forKey: storageKey) ?? "") }

    /// One key per line.
    static func read(_ stored: String) -> Set<String> {
        Set(stored.split(separator: "\n").map(String.init))
    }

    /// `read`'s list with the exercise added, to store.
    static func adding(_ exercise: Exercise, to stored: String) -> String {
        read(stored).union([StrengthLifts.key(for: exercise)]).sorted().joined(separator: "\n")
    }
}

/// How many times the lifter picked each lift while its equipment was off. The second pick asks
/// what to do, once.
enum OffEquipmentPicks {
    static let storageKey = "equipment.offPicks"
    /// The pick that asks.
    static let asksAt = 2

    /// Counts a pick and returns the new count.
    static func record(_ exercise: Exercise) -> Int {
        var counts = UserDefaults.standard.dictionary(forKey: storageKey) as? [String: Int] ?? [:]
        let key = StrengthLifts.key(for: exercise)
        counts[key, default: 0] += 1
        UserDefaults.standard.set(counts, forKey: storageKey)
        return counts[key] ?? 0
    }
}
