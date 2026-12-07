//
//  PowerJackSchema.swift
//  PowerJack
//
//  Created by Codex on 7/20/26.
//

import CoreData
import OSLog
import SwiftData

enum PowerJackSchema {
    static let modelTypes: [any PersistentModel.Type] = [
        Program.self,
        ProgramDeletion.self,
        ProgramWeek.self,
        Trip.self,
        ExerciseNote.self,
        Workout.self,
        WorkoutExercise.self,
        WorkoutSet.self,
        ExerciseFeedback.self,
        Exercise.self,
        CustomEquipment.self,
        Band.self,
        Joint.self,
        JointMovement.self,
        ExerciseJointAction.self,
        TemplateProgram.self,
        TemplateWorkout.self,
        TemplateExercise.self,
        WorkoutLog.self,
        StrengthLog.self,
        SetReceipt.self,
        HistoryRecord.self,
        HistoryProgram.self,
        HistoryExercise.self,
        DeviceSchemaMark.self,
        ImportedSet.self,
    ]

    static let schema = Schema(modelTypes)

    /// The user's private iCloud database. Only they can read it.
    static let cloudKitContainerID = "iCloud.com.stanleycloud.PowerJack"

    /// In-memory stores back previews and tests. A closed screen can still update once more, and an
    /// autosave can still be scheduled, so each store stays open for the life of the process.
    private static var inMemoryStores: [ModelContainer] = []

    /// Where the store lives: the app's own container, never the App Group, and the runner's private iCloud
    /// database only while sync is on.
    static func configuration(inMemory: Bool = false, syncsWithICloud: Bool = false) -> ModelConfiguration {
        ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: inMemory,
            // The store stays in the app's own container. Without this, the App Group shared with Wind Run
            // would move it there, and an update would open an empty store.
            groupContainer: .none,
            cloudKitDatabase: syncsWithICloud && !inMemory ? .private(cloudKitContainerID) : .none
        )
    }

    static func makeModelContainer(inMemory: Bool = false, syncsWithICloud: Bool = false) throws -> ModelContainer {
        let configuration = configuration(inMemory: inMemory, syncsWithICloud: syncsWithICloud)

        do {
            let container = try ModelContainer(
                for: schema,
                configurations: [configuration]
            )
            if inMemory { inMemoryStores.append(container) }
            return container
        } catch {
            // Written straight to disk: the app usually stops right after a store fails to open.
            TraceLog.recordNow(
                .data,
                "Store didn't open: \(TraceLog.describe(error)), iCloud \(syncsWithICloud ? "on" : "off"), in memory \(inMemory), version \(TraceLog.appVersion), last launched \(TraceLog.previousAppVersion)"
            )
            throw error
        }
    }

    /// iCloud fails quietly, for example when a field is missing from the Production schema,
    /// so this logs every failed sync to make it show up in Console. Runs for the life of the app.
    static func logCloudKitErrors() {
        Task {
            for await notification in NotificationCenter.default.notifications(named: NSPersistentCloudKitContainer.eventChangedNotification) {
                guard
                    let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey] as? NSPersistentCloudKitContainer.Event,
                    event.endDate != nil,
                    let error = event.error
                else { continue }
                Logger.sync.error("iCloud \(Self.name(of: event.type), privacy: .public) failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    private static func name(of eventType: NSPersistentCloudKitContainer.EventType) -> String {
        switch eventType {
        case .setup: "setup"
        case .import: "download"
        case .export: "upload"
        @unknown default: "sync"
        }
    }
}
