//
//  WorkoutExercise+PowerJack.swift
//  PowerJack
//
//  Legacy plan fields retained for workout history and sync.
//

import Foundation
import OSLog

extension WorkoutExercise {
    var powerJackRole: PowerJackRole? { powerJackRoleValue.flatMap { PowerJackRole(storedValue: $0) } }
    var powerJackTag: PowerJackTag? { powerJackTagValue.flatMap(PowerJackTag.init(rawValue:)) }
    /// TOP sets at the front of a TOP + BACK entry; 0 for straight sets.
    var topSets: Int { powerJackTopSetsValue }
    var topSetRepsInReserve: RepsInReserve? { powerJackTopRIRValue.flatMap(RepsInReserve.init(rawValue:)) }
    var calibrating: Bool { powerJackCalibratingValue }

    /// Whether `workoutSet` is one of the TOP sets.
    func isTopSet(_ workoutSet: WorkoutSet) -> Bool {
        topSets > 0 && !workoutSet.isWarmup && number(of: workoutSet) <= topSets
    }

    /// A replaced exercise starts its own plan.
    func clearPowerJackPlan() {
        powerJackRoleValue = nil
        powerJackTagValue = nil
        powerJackTopSetsValue = 0
        powerJackTopRIRValue = nil
        powerJackLoadTargetValue = nil
        powerJackTopLoadTargetValue = nil
        powerJackCalibratingValue = false
    }
}

extension PowerJackRole {
    var storedValue: String {
        switch self {
        case .main: "main"
        case .secondary: "secondary"
        case .accessory: "accessory"
        }
    }

    init?(storedValue: String) {
        guard let role = [PowerJackRole.main, .secondary, .accessory].first(where: { $0.storedValue == storedValue }) else { return nil }
        self = role
    }
}
