//
//  ProgramListView.swift
//  PowerJack
//
//  Created on 7/3/26.
//

import SwiftData
import SwiftUI
import TipKit

struct ProgramListView: View {
    @Query(filter: Program.ownRows) private var allPrograms: [Program]

    @Environment(ProgramsRouter.self) private var router
    @Environment(\.modelContext) private var modelContext
    @State private var programPendingDelete: Row?
    @State private var showsActiveDeleteAlert = false
    @State private var saveErrorMessage: String?
    /// Years the user opened or closed. Others use their default.
    @State private var expandedYears: [Int?: Bool] = [:]

    // SwiftUI can render an outgoing list row after SwiftData invalidates its model.
    private struct Row: Identifiable {
        let id: PersistentIdentifier
        let name: String
        let typeName: String
        let status: Status
        let statusText: String
        let startedAt: Date?
        let dateRange: String?

        init(_ program: Program) {
            id = program.persistentModelID
            name = program.templateName
            typeName = program.templateType.name
            status = program.status
            let start = status.isFinished ? program.startedAt : nil
            startedAt = start
            dateRange = start.map { ProgramDateRange.text(from: $0, to: program.endedAt) }
            statusText = switch status {
            case .active: "In progress · \(program.percentFinished)% done"
            case .stopped, .skipped: "Stopped · \(program.percentFinished)% done"
            case .complete: "Finished"
            case .planned: "Not started"
            }
        }
    }

    var body: some View {
        let rows = allPrograms.filter { $0.modelContext != nil && !$0.isDeleted && !$0.isArchived }.map(Row.init)
        let sections = ProgramListSections(rows, status: \.status, startedAt: \.startedAt)
        let activeID = rows.first { $0.status == .active }?.id
        return AddableListScaffold(
            navigationTitle: "My Programs",
            isEmpty: rows.isEmpty,
            emptyTitle: "No programs",
            emptySystemImage: "list.bullet.rectangle",
            hint: ProgramsHint(),
            onAdd: addProgram
        ) {
            List {
                ForEach(sections.current) { program in
                    row(for: program, isActive: program.id == activeID)
                }

                ForEach(Array(sections.past.enumerated()), id: \.offset) { index, year in
                    let isExpanded = isExpanded(year)
                    Section {
                        if isExpanded {
                            ForEach(year.items) { program in
                                row(for: program, isActive: program.id == activeID)
                            }
                        }
                    } header: {
                        VStack(alignment: .leading, spacing: 12) {
                            if index == 0 {
                                Text("Past")
                                    .font(.title2.bold())
                                    .foregroundStyle(Color.primary)
                                    .padding(.top, sections.current.isEmpty ? 0 : 20)
                            }
                            yearHeader(year, isExpanded: isExpanded)
                        }
                        .textCase(nil)
                    }
                }
            }
            .listRowSpacing(10)
            .scrollContentBackground(.hidden)
        }
        .safeAreaInset(edge: .bottom) {
            if rows.isEmpty {
                HintView(WelcomeHint())
                    .padding(.horizontal)
            }
        }
        .disabled(programPendingDelete != nil)
        .accessibilityHidden(programPendingDelete != nil)
        .overlay {
            if let program = programPendingDelete {
                ProgramDeletePrompt(name: program.name) {
                    programPendingDelete = nil
                    archive(program)
                } cancel: {
                    programPendingDelete = nil
                } delete: {
                    programPendingDelete = nil
                    delete(program)
                }
            }
        }
        .alert("Stop this program first", isPresented: $showsActiveDeleteAlert) {
            Button("Okay") {}
                .keyboardShortcut(.defaultAction)
        }
        .saveErrorAlert($saveErrorMessage)
    }

    private func isExpanded(_ year: ProgramListSections<Row>.Year) -> Bool {
        expandedYears[year.year] ?? year.startsExpanded()
    }

    private func yearHeader(_ year: ProgramListSections<Row>.Year, isExpanded: Bool) -> some View {
        Button {
            withAnimation {
                expandedYears[year.year] = !isExpanded
            }
        } label: {
            HStack {
                Text(year.year.map { String($0) } ?? "No workouts")
                    .font(.headline)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
    }

    private func row(for program: Row, isActive: Bool) -> some View {
        Button {
            if let model = liveProgram(program.id) { select(model) }
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(program.name)
                    Text(program.statusText)
                        .font(.caption)
                        .foregroundStyle(isActive ? .green : .blue)
                    if let dateRange = program.dateRange {
                        Text(dateRange)
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                    }
                }

                Spacer()

                // Gray, so it reads as a label rather than part of the tappable title.
                Text(program.typeName)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
        }
        .cardRow()
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                if program.status == .active { showsActiveDeleteAlert = true }
                else { programPendingDelete = program }
            } label: {
                SwipeActionLabel("Delete", systemImage: "trash")
            }
            .tint(.red)

            Button {
                if program.status == .active { showsActiveDeleteAlert = true }
                else { archive(program) }
            } label: {
                SwipeActionLabel("Archive", systemImage: "archivebox")
            }
            .tint(.orange)
        }
    }

    private func liveProgram(_ id: PersistentIdentifier) -> Program? {
        allPrograms.first { $0.persistentModelID == id && $0.modelContext != nil && !$0.isDeleted }
    }

    private func archive(_ row: Row) {
        guard let program = liveProgram(row.id), program.status != .active else { return }
        updateProgram {
            program.assignSyncIDs()
            program.archivedAtValue = .now
        }
    }

    private func delete(_ row: Row) {
        guard let program = liveProgram(row.id) else { return }
        updateProgram { try ProgramLibrary.delete([program], in: modelContext) }
    }

    private func updateProgram(_ change: () throws -> Void) {
        do {
            try change()
            try modelContext.save()
        } catch {
            modelContext.rollback()
            saveErrorMessage = "The program couldn’t be updated. Please try again."
        }
    }

    private func addProgram() {
        ProgramsHint().invalidate(reason: .actionPerformed)
        router.showNewProgram()
    }

    private func select(_ program: Program) {
        ProgramsHint().invalidate(reason: .actionPerformed)
        router.showDetail(program)
    }
}

private struct ProgramDeletePrompt: View {
    let name: String
    let archive: () -> Void
    let cancel: () -> Void
    let delete: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            GlassEffectContainer(spacing: 8) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 12) {
                        Text(name)
                            .font(.title3.bold())
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .accessibilityAddTraits(.isHeader)
                        Button(role: .cancel, action: cancel) {
                            Label("Cancel", systemImage: "xmark")
                                .labelStyle(.iconOnly)
                        }
                        .buttonBorderShape(.circle)
                        .buttonStyle(.glass)
                        .controlSize(.large)
                        .keyboardShortcut(.cancelAction)
                    }
                    Text("Archive to hide this program and keep its workouts in Data. Deleting permanently removes the program and its logged workouts from PowerJack. This can’t be undone.")
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        Button(action: archive) {
                            Text("Archive").frame(maxWidth: .infinity)
                        }
                        .tint(.orange)
                        Button(role: .destructive, action: delete) {
                            Text("Delete").frame(maxWidth: .infinity)
                        }
                        .tint(.red)
                    }
                    .font(.headline)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                }
            }
            .padding(20)
            .frame(maxWidth: 330)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
            .padding(.horizontal, 20)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { cancel() }
        }
    }
}

#Preview("ProgramListView - Loaded") {
    let scenario = PowerJackSeed.weekOneProgress()

    NavigationPreviewHost(modelContainer: scenario.container) {
        ProgramListView()
    }
}

#Preview("ProgramListView - Empty") {
    NavigationPreviewHost(modelContainer: PowerJackSeed.makeInMemoryContainer()) {
        ProgramListView()
    }
}
