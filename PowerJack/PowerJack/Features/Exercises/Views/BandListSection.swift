//
//  BandListSection.swift
//  PowerJack
//
//  A band equipment's list of bands, lightest at the top: drag to reorder, tap to rename or recolor,
//  Add Band at the bottom. A band a set used can only be hidden, so history keeps showing it.
//

import SwiftData
import SwiftUI

struct BandListSection: View {
    @Environment(\.modelContext) private var context
    @Query private var bands: [Band]
    /// The band whose name and color are being edited. The screen shows the editor.
    @Binding var editing: Band?
    let category: String

    init(category: String, editing: Binding<Band?>) {
        self.category = category
        _editing = editing
        _bands = Query(filter: #Predicate<Band> { $0.categoryValue == category })
    }

    private var sorted: [Band] { bands.sorted(by: BandList.lighter) }
    private var visible: [Band] { sorted.filter { !$0.hidden } }
    private var hidden: [Band] { sorted.filter(\.hidden) }

    var body: some View {
        Section {
            ForEach(visible) { band in
                row(band)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if WorkoutSet.anyUses(band, in: context) {
                            Button("Hide", systemImage: "eye.slash") { band.hidden = true }
                                .tint(.gray)
                                .labelStyle(.iconOnly)
                        } else {
                            // No destructive role: it removes the row before the delete is saved.
                            Button("Delete", systemImage: "trash") { context.delete(band) }
                                .tint(.red)
                                .labelStyle(.iconOnly)
                        }
                    }
            }
            .onMove(perform: move)

            Button("Add Band", systemImage: "plus", action: add)
        } footer: {
            Text("Lightest at the top. Moving up a band counts as a heavier weight.")
        }

        if !hidden.isEmpty {
            Section {
                ForEach(hidden) { band in
                    row(band)
                        .foregroundStyle(.secondary)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Show", systemImage: "eye") { band.hidden = false }
                                .tint(.blue)
                        }
                }
            } header: {
                Text("Hidden")
            } footer: {
                Text("Plans and the band menu leave these out. Sets that used them still show them.")
            }
        }
    }

    private func row(_ band: Band) -> some View {
        Button {
            editing = band
        } label: {
            BandLabel(name: band.name, color: band.color)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Rename or change the color")
    }

    /// Reorders the visible bands. Hidden ones keep their places between them.
    private func move(from source: IndexSet, to destination: Int) {
        var moved = visible
        moved.move(fromOffsets: source, toOffset: destination)
        var next = moved.makeIterator()
        let all = sorted.map { $0.hidden ? $0 : next.next()! }
        for (order, band) in all.enumerated() {
            band.order = order
        }
    }

    private func add() {
        let used = Set(sorted.map(\.color))
        let color = BandColor.allCases.first { !used.contains($0) } ?? .gray
        let band = Band(name: color.name, color: color, order: (sorted.last?.order ?? -1) + 1, category: category)
        context.insert(band)
        editing = band
    }
}

/// A band's color dot and name. The name is always there, so color alone never tells bands apart.
struct BandLabel: View {
    let name: String
    let color: BandColor

    var body: some View {
        HStack(spacing: 10) {
            BandDot(color: color)
            Text(name)
        }
        .accessibilityElement(children: .combine)
    }
}

struct BandDot: View {
    let color: BandColor
    var size: CGFloat = 14

    var body: some View {
        Circle()
            .fill(color.color)
            .overlay(Circle().strokeBorder(.secondary.opacity(0.5), lineWidth: 0.5))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct BandEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var band: Band

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $band.name)
                        .submitLabel(.done)
                }
                Section("Color") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 16) {
                        ForEach(BandColor.allCases) { color in
                            Button {
                                band.color = color
                            } label: {
                                BandDot(color: color, size: 36)
                                    .overlay {
                                        if band.color == color {
                                            Image(systemName: "checkmark")
                                                .font(.footnote.weight(.bold))
                                                .foregroundStyle(color.prefersDarkText ? .black : .white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(color.name)
                            .accessibilityAddTraits(band.color == color ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            .navigationTitle(band.name.isEmpty ? "Band" : band.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if band.name.trimmingCharacters(in: .whitespaces).isEmpty { band.name = band.color.name }
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

extension BandColor {
    /// Light colors read better with dark marks on them.
    var prefersDarkText: Bool { [.yellow, .white, .orange].contains(self) }
}
