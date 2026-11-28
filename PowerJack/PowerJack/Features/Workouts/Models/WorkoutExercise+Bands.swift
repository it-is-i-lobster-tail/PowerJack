//
//  WorkoutExercise+Bands.swift
//  PowerJack
//
//  Band exercises log a band on each set instead of a weight. Plans work on band rungs (see `BandList`),
//  which are turned into bands when they're written to the sets.
//

import Foundation
import SwiftData

extension WorkoutExercise {
    /// The band list this exercise's sets pick from, or nil when it isn't a band exercise.
    var bandCategory: String? {
        guard let exercise = shownExercise, exercise.usesBands else { return nil }
        return exercise.bandCategory
    }

    /// The bands to pick from, lightest first: the visible ones, plus a hidden one a set here already uses.
    func bandChoices(for workoutSet: WorkoutSet? = nil) -> [Band] {
        guard let bandCategory, let modelContext else { return [] }
        let used = workoutSet?.upcomingBandID
        return BandList.all(in: bandCategory, context: modelContext).filter { !$0.hidden || $0.storedID == used }
    }

    /// Enters a band on a set still to do. Like a weight, it carries to the later sets of the same kind
    /// that still show the old band.
    func enterBand(_ bandID: UUID, on workoutSet: WorkoutSet) {
        guard workoutSet.status == .active, !workoutSet.locked else { return }
        let previous = workoutSet.upcomingBandID
        workoutSet.bandID = bandID
        guard previous != bandID else { return }
        for laterSet in workoutSets where laterSet.order > workoutSet.order && laterSet.setType == workoutSet.setType {
            guard laterSet.status == .active, laterSet.upcomingBandID == previous else { break }
            laterSet.bandID = bandID
        }
    }

    /// A planned set's load as written: band exercises turn the plan's rung into a band and log no weight.
    func plannedLoad(_ weightTenthsPounds: Int?) -> (weightTenthsPounds: Int?, bandID: UUID?) {
        guard let exercise, exercise.usesBands, let modelContext else { return (weightTenthsPounds, nil) }
        let band = BandList.band(atRung: weightTenthsPounds, in: exercise.bandCategory, context: modelContext)
        return (nil, band?.storedID)
    }
}

extension WorkoutSet {
    /// The band this set logged, and the one planned for it.
    var band: Band? { modelContext.flatMap { BandList.band(bandID, context: $0) } }
    var plannedBand: Band? { modelContext.flatMap { BandList.band(bandPlannedID, context: $0) } }
    /// The band picked, else the planned one.
    var upcomingBand: Band? { modelContext.flatMap { BandList.band(upcomingBandID, context: $0) } }

    /// A band set's band as a rung, for progression. Nil for sets of other exercises.
    func bandRung(_ id: UUID?) -> Int? {
        guard let exercise = workoutExerciseValue?.exercise, exercise.usesBands, let modelContext else { return nil }
        return BandList.rung(of: id, in: exercise.bandCategory, context: modelContext)
    }
}
