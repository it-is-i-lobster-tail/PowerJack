import SwiftData
import SwiftUI

struct EquipmentList: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CustomEquipment.name) private var allCustom: [CustomEquipment]
    /// What's turned off, shared with Build for Me and Travel Mode.
    @AppStorage(EquipmentChoice.storageKey) private var storedGym = ""
    var title = "Equipment"
    /// Custom equipment to leave out, by name, like the equipment being replaced.
    var excluding: String? = nil
    /// Picks equipment instead of opening it. Without it, rows open their details and can be turned off.
    var onSelect: ((Equipment, String?) -> Void)? = nil

    @State private var creating = false
    @State private var created: CustomEquipment?
    @State private var deleting: CustomEquipment?

    /// One row of the list.
    private enum Row: Hashable {
        case builtIn(ExerciseCatalog.EquipmentOption)
        case custom(CustomEquipment)
        case setup(ExerciseFilters.Setup)

        var name: String {
            switch self {
            case .builtIn(let option): option.displayName
            case .custom(let item): item.name
            case .setup(let setup): EquipmentItem.setup(setup).name
            }
        }
    }

    /// Own equipment, minus any that matches a built-in option.
    private var custom: [CustomEquipment] {
        allCustom.filter { item in
            item.name != excluding
                && !ExerciseCatalog.equipmentOptions.contains(.init(base: item.kind, name: item.name))
        }
    }

    private static let sectionTitles: [Equipment: String] = [.barbell: "Bars", .machine: "Machines"]

    /// Sections A to Z, and rows A to Z after the row that turns a whole type on or off. Machines
    /// have no such row: each machine is a piece of its own.
    private var sections: [(title: String, rows: [Row])] {
        func byName(_ rows: [Row]) -> [Row] {
            rows.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        var sections = ExerciseCatalog.equipmentOptionsByType.map { group in
            (title: Self.sectionTitles[group.base] ?? group.base.displayName,
             rows: group.options.filter { $0.name == nil && !(onSelect == nil && $0.base == .machine) }.map(Row.builtIn)
                + byName(group.options.filter { $0.name != nil }.map(Row.builtIn)))
        }
        if !custom.isEmpty { sections.append((title: "Your equipment", rows: byName(custom.map(Row.custom)))) }
        if onSelect == nil {
            sections.append((title: "Bench and Bar", rows: byName(ExerciseFilters.Setup.allCases.map(Row.setup))))
        }
        return sections.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    var body: some View {
        List {
            Section {
                Button("Create equipment", systemImage: "plus") { creating = true }
            } footer: {
                if onSelect == nil {
                    Text("Uncheck what you don\u{2019}t want to use. PowerJack won\u{2019}t suggest exercises that need it.")
                }
            }
            ForEach(sections, id: \.title) { section in
                Section(section.title) {
                    ForEach(section.rows, id: \.self) { row($0) }
                }
            }
        }
        .navigationTitle(title)
        .sheet(isPresented: $creating, onDismiss: {
            if let created {
                self.created = nil
                select(created.kind, name: created.name)
            }
        }) {
            NewEquipmentView { created = $0 }
        }
        .equipmentDeletion($deleting)
    }

    @ViewBuilder
    private func row(_ row: Row) -> some View {
        if onSelect != nil {
            switch row {
            case .builtIn(let option): Button(option.displayName) { select(option.base, name: option.name) }
            case .custom(let item): Button(item.name) { select(item.kind, name: item.name) }
            case .setup: EmptyView()
            }
        } else {
            let state = toggleState(row)
            HStack(spacing: 12) {
                EquipmentCheck(name: row.name, isOn: state.isOn) { toggle(row) }
                    .disabled(!state.canToggle)
                Group {
                    switch row {
                    case .custom(let item):
                        NavigationLink(item.name) { EquipmentDetail(custom: item) }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                // No destructive role: it removes the row before the user confirms.
                                Button(swipeAction: "Delete", systemImage: "trash") { deleting = item }
                                    .tint(.red)
                            }
                    case .builtIn(let option) where option.base.hasLoadStep || option.base == .bands:
                        NavigationLink(option.displayName) { EquipmentDetail(base: option.base, name: option.name) }
                    default:
                        // Bodyweight types, the bench and the bar have nothing to set.
                        Text(row.name)
                    }
                }
                .foregroundStyle(state.isOn ? .primary : .secondary)
            }
        }
    }

    // MARK: Turning equipment on and off

    /// The type a row's piece belongs to, which turns the whole piece off with it.
    private func parentKind(_ row: Row) -> Equipment? {
        switch row {
        case .builtIn(let option): option.name == nil ? (option.base == .loadableBodyweight ? .bodyweight : nil) : option.base
        case .custom(let item): item.kind
        case .setup: nil
        }
    }

    private func toggleState(_ row: Row) -> (isOn: Bool, canToggle: Bool) {
        let gym = EquipmentChoice(stored: storedGym)
        let parentOn = parentKind(row).map(gym.isOn) ?? true
        let ownOn = switch row {
        case .builtIn(let option): option.name.map { gym.isOn(piece: $0) } ?? gym.isOn(option.base)
        case .custom(let item): gym.isOn(piece: item.name)
        case .setup(let setup): gym.isOn(setup)
        }
        // Machines have no row of their own to turn back on, so each machine can.
        return (parentOn && ownOn, parentOn || parentKind(row) == .machine)
    }

    private func toggle(_ row: Row) {
        var gym = EquipmentChoice(stored: storedGym)
        // With machines off (on Build for Me), turning one on leaves the others off.
        if parentKind(row) == .machine, !gym.isOn(.machine) {
            gym.toggle(.machine)
            let machines = ExerciseCatalog.equipmentOptions.filter { $0.base == .machine }.compactMap(\.name)
                + custom.filter { $0.kind == .machine }.map(\.name)
            gym.offPieces.formUnion(machines)
            gym.offPieces.remove(row.name)
            storedGym = gym.stored
            return
        }
        switch row {
        case .builtIn(let option):
            if let name = option.name { gym.toggle(piece: name) } else { gym.toggle(option.base) }
        case .custom(let item): gym.toggle(piece: item.name)
        case .setup(let setup): gym.toggle(setup)
        }
        storedGym = gym.stored
    }

    private func select(_ base: Equipment, name: String?) {
        guard let onSelect else { return }
        onSelect(base, name)
        dismiss()
    }
}

/// The round check that turns a piece of equipment on or off, apart from the row's link.
private struct EquipmentCheck: View {
    let name: String
    let isOn: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        // Its own label, apart from the row's link: "Use Barbell, On".
        .accessibilityLabel("Use \(name)")
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

private struct NewEquipmentView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var existing: [CustomEquipment]
    let saved: (CustomEquipment) -> Void
    @State private var name = ""
    @State private var base = Equipment.machine
    @State private var saveError: String?

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var nameTaken: Bool {
        let names = ExerciseCatalog.equipmentOptions.map(\.displayName) + existing.map(\.name)
        return names.contains { $0.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Equipment name", text: $name)
                        .onChange(of: name) { _, value in
                            if value.count > CustomEquipment.nameLimit {
                                name = String(value.prefix(CustomEquipment.nameLimit))
                            }
                        }
                } footer: {
                    Text(nameTaken ? "This equipment name already exists." : "\(name.count) of \(CustomEquipment.nameLimit) characters")
                }
                Section {
                    Picker("Equipment type", selection: $base) {
                        ForEach(Equipment.allCases) { Text($0.displayName).tag($0) }
                    }
                } footer: {
                    Text("PowerJack uses this type for weight increments and bodyweight tracking.")
                }
            }
            .navigationTitle("New Equipment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let item = CustomEquipment(name: trimmed, base: base)
                        do {
                            if base == .bands { BandList.seedIfNeeded(trimmed, in: context, oncePerDevice: nil) }
                            try context.insertAndSave(item)
                            saved(item)
                            dismiss()
                        } catch { saveError = error.localizedDescription }
                    }
                    .disabled(trimmed.isEmpty || trimmed.contains(where: \.isNewline) || trimmed.count > CustomEquipment.nameLimit || nameTaken)
                }
            }
            .saveErrorAlert($saveError)
        }
    }
}
