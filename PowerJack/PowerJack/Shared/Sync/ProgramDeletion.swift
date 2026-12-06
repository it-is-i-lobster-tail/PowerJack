import Foundation
import SwiftData

/// A deletion must outlive the rows it removes, including copies delivered by a device that was offline.
@Model
final class ProgramDeletion {
    var identifier: UUID?
    var details: Data?

    init(_ deletion: DeletedProgram) throws {
        identifier = deletion.id
        details = try JSONEncoder().encode(deletion)
    }

    var deletion: DeletedProgram? {
        details.flatMap { try? JSONDecoder().decode(DeletedProgram.self, from: $0) }
    }
}

nonisolated struct DeletedProgram: Codable, Equatable {
    let id: UUID
    var sessionIDs: Set<UUID> = []
    var legacyEndDates: Set<Date> = []
    var weekIDs: Set<UUID> = []

    @MainActor
    static func saved(in context: ModelContext) throws -> [Self] {
        try context.fetch(FetchDescriptor<ProgramDeletion>()).compactMap(\.deletion)
            .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    /// Applies iCloud and direct WatchConnectivity deletions through the same path.
    @MainActor @discardableResult
    static func apply(_ incoming: [Self] = [], in context: ModelContext) throws -> Bool {
        var changed = false
        var deletions: [UUID: Self] = [:]
        func combine(_ deletion: Self) {
            var combined = deletions[deletion.id] ?? deletion
            combined.sessionIDs.formUnion(deletion.sessionIDs)
            combined.weekIDs.formUnion(deletion.weekIDs)
            combined.legacyEndDates.formUnion(deletion.legacyEndDates)
            deletions[deletion.id] = combined
        }
        let markers = try context.fetch(FetchDescriptor<ProgramDeletion>())
        let saved = markers.compactMap(\.deletion)
        (saved + incoming).forEach(combine)
        guard !deletions.isEmpty else { return false }

        let ids: [UUID?] = deletions.keys.map(Optional.some)
        let programs = try context.fetch(FetchDescriptor<Program>())
        var sessionIDs = Set<UUID>()
        var legacyDates = Set<Date>()
        var weekIDs = Set<UUID>()
        var removed: [Program] = []
        var survivingSessionIDs = Set<UUID>()
        var survivingDates = Set<Date>()
        for program in programs {
            let workouts = program.programWeeks.flatMap(\.workouts)
            guard let id = program.syncID, deletions[id] != nil else {
                survivingSessionIDs.formUnion(workouts.compactMap(\.syncID))
                survivingDates.formUnion(workouts.compactMap(\.endedAt))
                continue
            }
            deletions[id]?.sessionIDs.formUnion(workouts.compactMap(\.syncID))
            deletions[id]?.legacyEndDates.formUnion(workouts.compactMap(\.endedAt))
            deletions[id]?.weekIDs.formUnion(program.programWeeks.compactMap(\.syncID))
            removed.append(program)
            changed = true
        }
        removed.forEach(context.delete)
        let history = try context.fetch(FetchDescriptor<HistoryProgram>(predicate: #Predicate {
            ids.contains($0.programIDValue) || ids.contains($0.batchIDValue)
        }))
        let exercises = try context.fetch(FetchDescriptor<HistoryExercise>(predicate: #Predicate {
            ids.contains($0.programIDValue) || ids.contains($0.batchIDValue)
        }))
        let records = try context.fetch(FetchDescriptor<HistoryRecord>(predicate: #Predicate {
            ids.contains($0.programIDValue) || ids.contains($0.batchIDValue)
        }))
        for slot in exercises {
            if let id = slot.programIDValue ?? slot.batchIDValue, let end = slot.workoutEndedValue {
                deletions[id]?.legacyEndDates.insert(end)
            }
        }
        for record in records {
            if let id = record.programID ?? record.batchID, let end = record.row.workoutEnded {
                deletions[id]?.legacyEndDates.insert(end)
            }
        }
        for deletion in deletions.values {
            sessionIDs.formUnion(deletion.sessionIDs)
            legacyDates.formUnion(deletion.legacyEndDates)
            weekIDs.formUnion(deletion.weekIDs)
        }
        history.forEach(context.delete)
        exercises.forEach(context.delete)
        records.forEach(context.delete)

        // Legacy archives did not preserve workout identifiers. Match their saved end time only
        // when no remaining program owns the log or has a workout ending at that time.
        for log in try context.fetch(FetchDescriptor<WorkoutLog>()) {
            if let id = log.sessionID, sessionIDs.contains(id) {
                context.delete(log)
                changed = true
            } else if log.sessionID.map(survivingSessionIDs.contains) != true,
                      !survivingDates.contains(where: { abs($0.timeIntervalSince(log.date)) <= 1 }),
                      legacyDates.contains(where: { abs($0.timeIntervalSince(log.date)) <= 1 }) {
                if let id = log.sessionID {
                    let owners = deletions.keys.filter { key in
                        deletions[key]?.legacyEndDates.contains(where: { abs($0.timeIntervalSince(log.date)) <= 1 }) == true
                    }
                    guard owners.count == 1 else { continue }
                    deletions[owners[0]]?.sessionIDs.insert(id)
                    sessionIDs.insert(id)
                }
                context.delete(log)
                changed = true
            }
        }
        for deletion in deletions.values where !saved.contains(deletion) {
            context.insert(try ProgramDeletion(deletion))
            changed = true
        }
        if !weekIDs.isEmpty {
            for log in try StrengthLog.withSession(in: context) where log.sessionID.map(weekIDs.contains) == true {
                context.delete(log)
                changed = true
            }
        }
        if !sessionIDs.isEmpty {
            for receipt in try SetReceipt.written(since: .distantPast, in: context)
            where receipt.sessionID.map(sessionIDs.contains) == true {
                context.delete(receipt)
                changed = true
            }
        }
        return changed || !history.isEmpty || !exercises.isEmpty || !records.isEmpty
    }
}
