//
//  Equipment.swift
//  PowerJack
//
//  Created on 6/24/26.
//

import Foundation
import SwiftData

enum Equipment: String, Codable, CaseIterable, Identifiable {
    case barbell
    case dumbbell
    case bodyweight
    /// Bodyweight work that can take added weight, like weighted pull-ups. A weight of 0 is bodyweight alone.
    /// Never stored as is: older versions can't read it, so `Exercise` stores it as `.bodyweight` plus a flag.
    case loadableBodyweight
    case cable
    case machine
    case kettlebell
    case legPress
    /// Resistance bands: each set logs a band instead of a weight. Never stored as is either:
    /// `Exercise` and `CustomEquipment` store `.bodyweight` plus a flag, so older versions see reps only.
    case bands

    var id: Self { self }

    nonisolated var displayName: String {
        switch self {
        case .barbell: "Barbell"
        case .dumbbell: "Dumbbell"
        case .bodyweight: "Bodyweight"
        case .loadableBodyweight: "Loadable Bodyweight"
        case .cable: "Cable"
        case .machine: "Machine"
        case .kettlebell: "Kettlebell"
        case .legPress: "Leg Press"
        case .bands: "Bands"
        }
    }

    /// The type to store: kinds older versions can't read are stored as bodyweight plus a flag.
    var stored: Equipment {
        self == .loadableBodyweight || self == .bands ? .bodyweight : self
    }
}

/// User-defined equipment inherits the loading rules of a built-in type.
@Model
final class CustomEquipment {
    static let nameLimit = 16
    var name: String = ""
    // Read and written through `kind`. Never holds `.bands`: see `usesBandsValue`.
    private var base: Equipment = Equipment.machine
    // True for equipment based on bands, which is stored as bodyweight so older versions can read it.
    private var usesBandsValue: Bool = false

    init(name: String, base: Equipment) {
        self.name = name
        self.kind = base
    }

    /// The built-in type whose loading rules this equipment follows.
    var kind: Equipment {
        get { base == .bodyweight && usesBandsValue ? .bands : base }
        set {
            // Loadable bodyweight has always been stored as is here, so only bands need the flag.
            base = newValue == .bands ? .bodyweight : newValue
            usesBandsValue = newValue == .bands
        }
    }
}
