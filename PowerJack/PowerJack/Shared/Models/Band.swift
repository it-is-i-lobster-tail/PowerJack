//
//  Band.swift
//  PowerJack
//
//  The lifter's resistance bands, lightest first. Each band equipment has its own list: the built-in
//  Bands, and each piece of the lifter's own equipment based on bands. Sets point at a band by its ID,
//  so renaming or reordering bands never rewrites history. A band a set used is hidden, never deleted.
//

import CryptoKit
import Foundation
import SwiftData
import SwiftUI
#if os(iOS)
import UIKit
#endif

@Model
final class Band {
    // Every field has a default, so iCloud and older stores can open it.
    var idValue: UUID? = nil
    private var nameValue: String = ""
    private var colorValue: String = ""
    private var orderValue: Int = 0
    private var hiddenValue: Bool = false
    // The band list it belongs to: "" for the built-in Bands, else the name of the lifter's own band equipment.
    var categoryValue: String = ""
    // Rows saved before this field existed read as the oldest, so the tidy-up keeps them.
    private var createdAtValue: Date = Date.distantPast

    init(id: UUID = UUID(), name: String, color: BandColor, order: Int, category: String) {
        idValue = id
        nameValue = name
        colorValue = color.rawValue
        orderValue = order
        categoryValue = category
        createdAtValue = .now
    }

    static let nameLimit = 16

    var id: UUID {
        if let idValue { return idValue }
        let id = UUID()
        idValue = id
        return id
    }
    var name: String {
        get { nameValue }
        set { nameValue = String(newValue.prefix(Self.nameLimit)) }
    }
    var color: BandColor {
        get { BandColor(rawValue: colorValue) ?? .gray }
        set { colorValue = newValue.rawValue }
    }
    var order: Int {
        get { orderValue }
        set { orderValue = newValue }
    }
    /// Left out of pickers and plans. Sets that used it still show it.
    var hidden: Bool {
        get { hiddenValue }
        set { hiddenValue = newValue }
    }
    var category: String { categoryValue }
    var createdAt: Date { createdAtValue }

    /// The ID stored on the set, or nil for a band saved without one, which no set can point at.
    var storedID: UUID? { idValue }

    var syncState: BandState {
        BandState(id: id, name: nameValue, color: colorValue, order: orderValue, hidden: hiddenValue, category: categoryValue)
    }

    /// Makes this band match the iPhone's copy of it.
    func apply(_ state: BandState) {
        set(\.idValue, state.id)
        set(\.nameValue, state.name)
        set(\.colorValue, state.color)
        set(\.orderValue, state.order)
        set(\.hiddenValue, state.hidden)
        set(\.categoryValue, state.category)
    }
}

/// A band as the iPhone sends it straight to the watch.
struct BandState: Codable, Equatable {
    var id: UUID
    var name: String
    var color: String
    var order: Int
    var hidden: Bool
    var category: String
}

/// A small fixed palette. The name is always shown next to the color, so color alone never carries meaning.
enum BandColor: String, CaseIterable, Identifiable {
    case yellow, orange, red, pink, purple, blue, green, black, gray, white

    var id: Self { self }

    var name: String { rawValue.capitalized }

    var color: Color {
        switch self {
        case .yellow: .yellow
        case .orange: .orange
        case .red: .red
        case .pink: .pink
        case .purple: .purple
        case .blue: .blue
        case .green: .green
        // Black and white shift a little with the appearance, so they still show against the background.
        case .black: Self.adaptive(light: 0.12, dark: 0.34)
        case .gray: .gray
        case .white: Self.adaptive(light: 0.86, dark: 0.96)
        }
    }

    private static func adaptive(light: CGFloat, dark: CGFloat) -> Color {
        #if os(iOS)
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: dark, alpha: 1) : UIColor(white: light, alpha: 1) })
        #else
        Color(white: dark)
        #endif
    }
}

//
// Band lists
//
enum BandList {
    /// The list every band equipment starts with, lightest first.
    static let defaults: [BandColor] = [.yellow, .red, .blue, .black]

    /// Every band on `category`'s list, hidden ones too, lightest first.
    static func all(in category: String, context: ModelContext) -> [Band] {
        let descriptor = FetchDescriptor<Band>(predicate: #Predicate { $0.categoryValue == category })
        return ((try? context.fetch(descriptor)) ?? []).sorted(by: lighter)
    }

    /// The bands pickers and plans offer, lightest first.
    static func visible(in category: String, context: ModelContext) -> [Band] {
        all(in: category, context: context).filter { !$0.hidden }
    }

    static func band(_ id: UUID?, context: ModelContext) -> Band? {
        guard let id else { return nil }
        var descriptor = FetchDescriptor<Band>(predicate: #Predicate { $0.idValue == id })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    /// Lighter first. Bands at the same place (two devices added one at once) keep a steady order.
    static func lighter(_ a: Band, _ b: Band) -> Bool {
        if a.order != b.order { return a.order < b.order }
        if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
        return a.id.uuidString < b.id.uuidString
    }

    /// Gives the built-in Bands, and each of the lifter's own band equipment, the default list.
    static func seed(in context: ModelContext, oncePerDevice defaults: UserDefaults? = .standard) {
        removeDuplicates(in: context)
        let custom = (try? context.fetch(FetchDescriptor<CustomEquipment>())) ?? []
        for category in [""] + custom.filter { $0.kind == .bands }.map(\.name) {
            seedIfNeeded(category, in: context, oncePerDevice: defaults)
        }
    }

    /// Gives `category` the default list when it's empty, once per device for a saved store (so bands the lifter
    /// removed don't come back). The defaults get the same IDs on every device, so a list another device seeded
    /// before iCloud brought this one merges into one (see `removeDuplicates`).
    static func seedIfNeeded(_ category: String, in context: ModelContext, oncePerDevice defaults: UserDefaults? = .standard) {
        if let defaults {
            let key = "bands.seeded.\(category)"
            guard !defaults.bool(forKey: key) else { return }
            defaults.set(true, forKey: key)
        }
        guard all(in: category, context: context).isEmpty else { return }
        for (order, color) in Self.defaults.enumerated() {
            context.insert(Band(id: defaultID(color, in: category), name: color.name, color: color, order: order, category: category))
        }
    }

    /// The same ID on every device for a default band.
    static func defaultID(_ color: BandColor, in category: String) -> UUID {
        let digest = SHA256.hash(data: Data("band|\(category)|\(color.rawValue)".utf8))
        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    /// Two devices seeding the same list before iCloud met leave two copies of each default band. Keeps one of
    /// each ID: one the lifter changed if there is one, else the oldest. Sets point at the ID, so none lose their band.
    static func removeDuplicates(in context: ModelContext) {
        let bands = (try? context.fetch(FetchDescriptor<Band>())) ?? []
        let groups = Dictionary(grouping: bands.filter { $0.storedID != nil }) { $0.storedID! }
        for copies in groups.values where copies.count > 1 {
            let keep = copies.min { a, b in
                let aChanged = !isUntouchedDefault(a), bChanged = !isUntouchedDefault(b)
                if aChanged != bChanged { return aChanged }
                return lighter(a, b)
            }
            for copy in copies where copy !== keep {
                context.delete(copy)
            }
        }
    }

    private static func isUntouchedDefault(_ band: Band) -> Bool {
        guard let index = defaults.firstIndex(where: { defaultID($0, in: band.category) == band.storedID }) else { return false }
        let color = defaults[index]
        return band.name == color.name && band.color == color && band.order == index && !band.hidden
    }

    // MARK: Progression rungs

    /// Plans treat each band as one rung of a ladder of weights 5 lb apart, so a band up is the same step as 5 lb.
    static let rungTenthsPounds = 50

    /// The rung of a band: its place on the whole list, hidden bands included, so a set on a hidden band keeps it.
    static func rung(of id: UUID?, in category: String, context: ModelContext) -> Int? {
        guard let id else { return nil }
        return all(in: category, context: context).firstIndex { $0.storedID == id }.map { ($0 + 1) * rungTenthsPounds }
    }

    /// The rungs plans may pick: the visible bands', in pounds.
    static func rungPounds(in category: String, context: ModelContext) -> [Double] {
        all(in: category, context: context).enumerated()
            .filter { !$0.element.hidden }
            .map { Double(($0.offset + 1) * rungTenthsPounds) / 10 }
    }

    /// The visible band at a rung, or the nearest lighter one (the lightest when none is lighter).
    static func band(atRung tenthsPounds: Int?, in category: String, context: ModelContext) -> Band? {
        guard let tenthsPounds else { return nil }
        let bands = all(in: category, context: context)
        let visible = bands.enumerated().filter { !$0.element.hidden }
        let atOrUnder = visible.last { ($0.offset + 1) * rungTenthsPounds <= tenthsPounds }
        return (atOrUnder ?? visible.first)?.element
    }
}
