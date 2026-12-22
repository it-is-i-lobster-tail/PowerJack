import Foundation

/// A preview may be reviewed again at Start. Keep the ordinary loads so an
/// overlapping return and miss always refer to the same unadjusted prescription.
nonisolated private struct AdaptivePlan: Codable {
    let original: [Int?]
    let forecast: AdaptiveForecast?
}

extension WorkoutExercise {
    /// Tenths of a pound × reps. An incomplete target cannot establish a shortfall.
    var prescribedVolume: Int {
        var total = 0
        for set in workingSets {
            guard let weight = set.weightTenthsPlannedPounds, weight > 0,
                  let reps = set.repsPlanned, reps > 0 else { return 0 }
            total += weight * reps
        }
        return total
    }

    fileprivate var adaptivePlan: AdaptivePlan? {
        get { adaptivePlanValue.flatMap { try? JSONDecoder().decode(AdaptivePlan.self, from: $0) } }
        set {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            adaptivePlanValue = newValue.flatMap { try? encoder.encode($0) }
        }
    }

    var returnForecast: AdaptiveForecast? { adaptivePlan?.forecast }
}

enum AdaptiveReview {
    static func missed(planned: Int?, completed: Int) -> Bool {
        guard let planned, planned > 0 else { return false }
        return completed * 10 < planned * 9
    }

    private static func missed(exercise: Exercise, in workout: Workout) -> Bool {
        guard workout.status == .complete, workout.programWeekValue?.weekKind != .deload else { return false }
        var target = 0
        var completed = 0
        var attempted = false
        for slot in workout.liftExercises where slot.exercise === exercise {
            let planned = slot.originalWorkingVolumeValue ?? slot.prescribedVolume
            guard slot.substitute == nil, planned > 0 else { return false }
            target += planned
            for set in slot.workingSets where set.status == .complete {
                guard let weight = set.weightTenthsPounds, let reps = set.reps else { return false }
                attempted = true
                completed += weight * reps
            }
        }
        return attempted && missed(planned: target, completed: completed)
    }

    /// Pool repeated rows for the volume test. Match the prescription itself by occurrence,
    /// so moving an unrelated exercise or doing a day early never changes the ceiling.
    static func previousMiss(for row: WorkoutExercise, in program: Program) -> WorkoutExercise? {
        guard let day = row.workoutValue, let week = row.programWeek, week.weekKind != .deload,
              let exercise = row.exercise, week.order >= 2 else { return nil }
        let weeks = program.programWeeks
        var previous: WorkoutExercise?
        for offset in 1...2 {
            guard let earlier = weeks.first(where: { $0.order == week.order - offset }),
                  let workout = earlier.workouts.first(where: { $0.homeOrder == day.homeOrder }),
                  missed(exercise: exercise, in: workout) else { return nil }
            if offset == 1 { previous = day.slotPairs(with: workout).first { $0.0 === row }?.1 }
        }
        return previous
    }

    private static func workingLoad(maxPounds: Double, reps: Int, strength: Bool, deload: Bool, grid: LoadGrid) -> Int {
        let pounds: Double
        if strength {
            let share = deload ? LiftRules.deloadShare : (reps == LiftRules.heavyReps ? LiftRules.heavyShare : LiftRules.workingShare)
            pounds = maxPounds * share
        } else {
            pounds = StartingWeights.workingPounds(maxPounds: maxPounds, reps: reps)
        }
        return WeightUnit.tenthsPounds(fromKilograms: grid.nearest(pounds * WeightUnit.kilogramsPerPound))
    }

    /// Resolve both triggers from one absolute estimate. Never multiply a previously adjusted load.
    static func load(planned: Int, reps: Int, strength: Bool, deload: Bool, grid: LoadGrid,
                     maxPounds: Double, forecast: AdaptiveForecast?, missCap: Int?) -> Int {
        guard forecast != nil || missCap != nil, planned > 0, reps > 0, !grid.isBands else { return planned }
        let estimate = forecast?.pounds ?? maxPounds
        var rounded = workingLoad(maxPounds: estimate, reps: reps, strength: strength, deload: deload, grid: grid)
        if strength && missCap == nil && !deload { return rounded }
        let ratio = forecast.map { $0.pounds / $0.maxPounds } ?? 1
        if !strength {
            // A hypertrophy plan can be a long way from an introductory load. Step
            // down once, allowing a larger drop only for a larger estimated decline.
            let reference = forecast == nil ? missCap ?? planned : planned
            let kg = WeightUnit.kilograms(fromTenthsPounds: reference)
            let floor = min(grid.moved(kg, bySteps: -1), grid.nearest(kg * ratio))
            rounded = max(rounded, WeightUnit.tenthsPounds(fromKilograms: floor))
        }
        let gain = !strength && !deload && missCap == nil ? max(1, ratio) : 1
        let ceiling = missCap.map { min(planned, $0) } ?? Int((Double(planned) * gain).rounded())
        guard rounded > ceiling else { return rounded }
        let down = grid.down(WeightUnit.kilograms(fromTenthsPounds: ceiling) + LoadGrid.storedTolerance)
        let load = WeightUnit.tenthsPounds(fromKilograms: down)
        // If the equipment changed and nothing fits, leave the ordinary prescription alone.
        return load <= ceiling ? load : planned
    }

    /// Week previews already reflect a streak. Start refreshes from the latest shared max
    /// and enforces the same local ceiling again, even after another day changed the max.
    static func reviewMisses(in workouts: [Workout], program: Program) {
        for workout in workouts where workout.status == .planned {
            apply(to: workout, in: program, at: .now, adjustForBreak: false)
        }
    }

    static func apply(to workout: Workout, in program: Program, at date: Date, adjustForBreak: Bool) {
        var history: AdaptiveHistory?
        for row in workout.liftExercises where row.status == .planned && !row.keepsHandChanges && !row.checkInPending {
            guard row.substitute == nil, let exercise = row.exercise, StartingWeights.canSuggest(for: exercise),
                  let grid = program.watchHistory?.grids[exercise.adaptiveKey] ?? LoadGrid(exercise: exercise) else { continue }
            let previous = previousMiss(for: row, in: program)
            let gap = adjustForBreak && AdaptiveHistory.hasGap(for: exercise, in: program, at: date)
            guard gap || previous != nil else { continue }
            if history == nil { history = AdaptiveHistory(program: program, at: date) }
            guard let history else { continue }
            let key = exercise.adaptiveKey
            let latest = history.latest(key)
            let strength = row.liftKind == .strength
            guard let base = LiftMax.current(for: exercise, excluding: row, now: date) ?? latest?.pounds else { continue }
            let forecast = gap ? history.forecast(for: exercise, maxPounds: base, at: date) : nil
            guard forecast != nil || previous != nil else { continue }
            let deload = row.programWeek?.weekKind == .deload
            let held = latest?.painHold == true || (previous?.feedback?.levelOfPain.rawValue ?? 0) >= LevelOfPain.moderate.rawValue
            let capSets = previous?.workingSets ?? []
            // A miss-only review can use recent hypertrophy evidence even when a historical
            // best still sets the starting max. The amount of missing volume is never a multiplier.
            let estimate = previous == nil || strength ? base : min(base, latest?.pounds ?? base)
            let sets = row.workingSets
            let original = row.adaptivePlan?.original ?? sets.map(\.weightTenthsPlannedPounds)
            row.adaptivePlan = AdaptivePlan(original: original, forecast: forecast)
            if let forecast, strength {
                let reviewed = held || deload ? min(base, forecast.pounds) : forecast.pounds
                let position = LiftPlanner.position(of: row.programWeek, in: program)
                let plan = LiftPlanner.strengthPlan(maxPounds: reviewed, at: position, exercise: exercise)
                row.powerJackLoadTargetValue = reviewed
                row.setProgression(rirTarget: row.rirTarget, code: row.progressionCode, note: plan.note)
                row.replacePlannedWarmups(plan.warmups)
            }
            for (index, set) in sets.enumerated() {
                let reps = set.repsPlanned ?? exercise.repRange.lowerBound
                let old = capSets.isEmpty ? nil : capSets[min(index, capSets.count - 1)].weightTenthsPlannedPounds
                // The 84-day starting lookback can leave a returning lift blank.
                var planned = (original.indices.contains(index) ? original[index] : set.weightTenthsPlannedPounds) ?? old
                if planned == nil, forecast != nil {
                    planned = workingLoad(maxPounds: base, reps: reps, strength: strength, deload: deload, grid: grid)
                }
                guard let planned, planned > 0 else { continue }
                let proposed = load(planned: planned, reps: reps, strength: strength, deload: deload,
                                    grid: grid, maxPounds: estimate, forecast: forecast, missCap: previous == nil ? nil : old ?? planned)
                set.weightTenthsPlannedPounds = held ? min(planned, proposed) : proposed
            }
        }
    }
}
