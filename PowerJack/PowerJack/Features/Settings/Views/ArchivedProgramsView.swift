import SwiftData
import SwiftUI

struct ArchivedProgramsView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: Program.ownRows) private var programs: [Program]
    @Query(filter: #Predicate<HistoryProgram> { $0.programStatusValue == "Deleted" })
    private var saved: [HistoryProgram]
    @Query(filter: #Predicate<HistoryRecord> { $0.programStatusValue == "Deleted" && $0.orderValue == 0 })
    private var legacy: [HistoryRecord]
    @State private var selection: Set<UUID> = []
    @State private var confirmingDelete = false
    @State private var error: String?

    private struct Entry: Identifiable {
        let id: UUID
        let name: String
        let date: Date?
        let program: Program?
    }

    private var entries: [Entry] {
        var rows: [UUID: Entry] = [:]
        let programs = programs.filter { $0.modelContext != nil && !$0.isDeleted }
        let live = Set(programs.compactMap(\.syncID))
        for item in legacy {
            guard let id = item.programID ?? item.batchID, !live.contains(id) else { continue }
            rows[id] = Entry(id: id, name: item.programNameValue, date: item.programStartedValue ?? item.savedAtValue, program: nil)
        }
        for item in saved {
            guard let id = item.programID ?? item.batchID, !live.contains(id) else { continue }
            rows[id] = Entry(id: id, name: item.programNameValue, date: item.programStartedValue ?? item.savedAtValue, program: nil)
        }
        for program in programs where program.isArchived {
            guard let id = program.syncID else { continue }
            rows[id] = Entry(id: id, name: program.templateName,
                             date: program.createdAtValue ?? program.startedAt ?? program.archivedAtValue, program: program)
        }
        return rows.values.sorted { ($0.date ?? .distantPast, $0.id.uuidString) > ($1.date ?? .distantPast, $1.id.uuidString) }
    }

    var body: some View {
        let entries = entries
        let selected = entries.filter { selection.contains($0.id) }
        List {
            if entries.isEmpty {
                ContentUnavailableView("No Archived Programs", systemImage: "archivebox")
            } else {
                Section {
                    Button("Restore") {
                        save {
                            selected.compactMap(\.program).forEach { $0.archivedAtValue = nil }
                        }
                    }
                    .disabled(selected.isEmpty || selected.contains { $0.program == nil })
                    Button("Delete", role: .destructive) { confirmingDelete = true }
                        .disabled(selected.isEmpty)
                }
            }
            Section {
                ForEach(entries) { entry in
                    Button {
                        if !selection.insert(entry.id).inserted { selection.remove(entry.id) }
                    } label: {
                        HStack {
                            Image(systemName: selection.contains(entry.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(Color.accentColor)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading) {
                                Text(entry.name).foregroundStyle(.primary)
                                if entry.program == nil {
                                    Text("History only").font(.caption).foregroundStyle(.secondary)
                                } else if let date = entry.date {
                                    Text(date, format: .dateTime.month(.abbreviated).day().year())
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection.contains(entry.id) ? .isSelected : [])
                }
            } footer: {
                if entries.contains(where: { $0.program == nil }) {
                    Text("History-only entries came from programs deleted in an older version. You can delete their saved workouts.")
                }
            }
        }
        .navigationTitle("Archived Programs")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Delete Archived Programs?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) {
                save {
                    try ProgramLibrary.delete(selected.compactMap(\.program),
                                              historyIDs: selected.filter { $0.program == nil }.map(\.id), in: context)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Deleting will permanently remove the selected programs’ workout data from PowerJack. This action cannot be undone.")
        }
        .saveErrorAlert($error)
    }

    private func save(_ change: () throws -> Void) {
        do {
            try change()
            try context.save()
            selection.removeAll()
        } catch {
            context.rollback()
            self.error = "The archived programs couldn’t be updated. Please try again."
        }
    }
}

enum ProgramLibrary {
    static func delete(_ programs: [Program], historyIDs: [UUID] = [], in context: ModelContext) throws {
        let eligible = programs.filter { $0.status != .active }
        eligible.forEach { $0.assignSyncIDs() }
        let family = eligible + eligible.flatMap { $0.trips.compactMap(\.travelProgram) }
        let entries = family.compactMap { program -> DeletedProgram? in
            guard let id = program.syncID else { return nil }
            let workouts = program.programWeeks.flatMap(\.workouts)
            return DeletedProgram(id: id, sessionIDs: Set(workouts.compactMap(\.syncID)),
                                  legacyEndDates: Set(workouts.compactMap(\.endedAt)),
                                  weekIDs: Set(program.programWeeks.compactMap(\.syncID)))
        }
        try DeletedProgram.apply(entries + historyIDs.map { DeletedProgram(id: $0) }, in: context)
    }
}
