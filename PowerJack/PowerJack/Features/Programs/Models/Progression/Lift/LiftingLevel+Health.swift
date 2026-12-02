//
//  LiftingLevel+Health.swift
//  PowerJack
//
//  Apple Health workouts carry a type but no sets or weights, so all they can say is how long someone has
//  done strength training. The earliest one is kept in settings for `LiftingLevel.firstLifted`.
//

import Foundation
import HealthKit
import OSLog

extension LiftingLevel {
    /// Saves the date of the earliest strength workout in Apple Health. Nothing changes without read permission.
    static func refreshFromHealth(_ healthStore: HKHealthStore = HKHealthStore(), defaults: UserDefaults = .standard) async {
        guard HealthAccess.isAvailable else { return }
        let strength = NSCompoundPredicate(orPredicateWithSubpredicates: [
            HKQuery.predicateForWorkouts(with: .traditionalStrengthTraining),
            HKQuery.predicateForWorkouts(with: .functionalStrengthTraining)
        ])
        let query = HKSampleQueryDescriptor(
            predicates: [.workout(strength)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)],
            limit: 1
        )
        do {
            guard let first = try await query.result(for: healthStore).first else { return }
            defaults.set(first.startDate.timeIntervalSince1970, forKey: AppSettings.Key.healthStrengthSince)
        } catch {
            Logger.sync.error("Couldn't read strength workouts from Health: \(error.localizedDescription)")
        }
    }
}
