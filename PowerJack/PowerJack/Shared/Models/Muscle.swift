//
//  Muscle.swift
//  PowerJack
//
//  Created on 6/24/26.
//

import Foundation

enum Muscle: String, Codable, CaseIterable, Identifiable, Hashable {
    case chest
    case shoulders
    case back
    case biceps
    case triceps
    case abs
    case obliques
    case forearms
    case quads
    case glutes
    case calves
    case hamstrings
    case adductors

    var id: Self { self }

    /// The order lists show muscles in, with adductors beside quads. `allCases` order
    /// stays as it is because cached history and chart colors are stored by position.
    static let displayOrder: [Muscle] = [
        .chest, .shoulders, .back, .biceps, .triceps, .abs, .obliques, .forearms,
        .quads, .adductors, .glutes, .calves, .hamstrings,
    ]

    /// Older stores and Watch snapshots count inner-thigh work under quads.
    var legacyGroup: Self { self == .adductors ? .quads : self }
}

extension Array where Element == Muscle {
    /// Keep the original group list readable by older apps. If the lifter chose
    /// both quads and adductors, an older app should credit the group only once.
    var legacyGroups: [Muscle] {
        guard contains(.adductors) else { return self }
        return contains(.quads) ? filter { $0 != .adductors } : map(\.legacyGroup)
    }

    var detailedGroupNames: [String]? { contains(.adductors) ? map(\.rawValue) : nil }

    /// A legacy client can edit the base list independently. Accept the detail
    /// only while it still describes the groups in that list.
    func resolvingGroups(_ names: [String]?) -> [Muscle] {
        guard let names else { return self }
        let groups = names.compactMap(Muscle.init(rawValue:))
        return groups.count == names.count && groups.legacyGroups == self ? groups : self
    }
}
