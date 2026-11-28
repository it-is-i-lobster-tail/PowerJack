//
//  SaveHealth.swift
//  PowerJack
//
//  Counts saves that fail in a row, so the app can say when the lifter's changes aren't saved.
//

import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class SaveHealth {
    static let shared = SaveHealth()

    /// Failed saves since the last one that worked.
    private(set) var failuresInARow = 0

    /// One failure can be a passing clash with a sync. Two in a row are worth telling the lifter about.
    var changesAreUnsaved: Bool { failuresInARow >= 2 }

    private init() {
        Task { [weak self] in
            for await notification in NotificationCenter.default.notifications(named: ModelContext.didSave) {
                guard let self, failuresInARow > 0, Self.savedTrainingRows(in: notification) else { continue }
                recordSuccess()
            }
        }
    }

    func recordFailure() {
        failuresInARow += 1
    }

    private func recordSuccess() {
        failuresInARow = 0
    }

    /// The training store's rows. Other stores, like the Data tab's search history or the tips store,
    /// save their own rows, which say nothing about the training data.
    private static let training = Set(PowerJackSchema.schema.entities.map(\.name))

    /// Whether a save wrote training rows. Read from the notification, never its context: by the time the
    /// notification is handled the context's container may be gone, and reading it then crashes.
    private static func savedTrainingRows(in notification: Notification) -> Bool {
        let keys: [ModelContext.NotificationKey] = [.insertedIdentifiers, .updatedIdentifiers, .deletedIdentifiers]
        return keys.contains { key in
            let rows = notification.userInfo?[key.rawValue] as? [PersistentIdentifier] ?? []
            return rows.contains { training.contains($0.entityName) }
        }
    }
}
