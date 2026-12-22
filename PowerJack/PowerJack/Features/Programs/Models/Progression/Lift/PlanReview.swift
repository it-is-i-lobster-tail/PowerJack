//
//  PlanReview.swift
//  PowerJack
//
//  Lowers a weight for two reasons: the first set back after 3 weeks or more falls short, or a lift's day fell
//  short of the plan two weeks in a row. It never raises a weight. See docs/plan-review.md.
//

import Foundation

enum PlanReview {
    static let week: TimeInterval = 7 * 86_400
    /// Strength holds for about the first 3 weeks without training (Bosquet et al., 2013).
    static let breakDuration: TimeInterval = 3 * week
    /// How many reps the first set back has to miss its target by before the later sets get lighter.
    static let shortReps = 2
    /// A day that finishes less than this share of its planned weight × reps missed its target.
    private static let targetPercent = 90

    // MARK: Reviewing a workout

    /// Runs right before `workout` starts. `adjustForBreak` is false when the lifter doesn't want breaks reviewed.
    static func review(_ workout: Workout, in program: Program, at date: Date, adjustForBreak: Bool) {
        for row in workout.liftExercises where row.canBeReviewed {
            guard let exercise = row.exercise, let grid = LoadGrid(exercise: exercise) else { continue }
            if adjustForBreak, let lastTrained = breakStart(for: row, in: program, at: date) {
                welcomeBack(row, exercise: exercise, lastTrained: lastTrained)
            }
            if let lastWeek = previousMiss(for: row, in: program) { applyMiss(to: row, lastWeek: lastWeek, grid: grid) }
        }
    }

    /// Missed targets already show in the week's preview, before its workouts start.
    static func reviewMisses(in workouts: [Workout], program: Program) {
        for workout in workouts where workout.status == .planned {
            review(workout, in: program, at: .now, adjustForBreak: false)
        }
    }

    // MARK: Returning after a break

    /// When `row`'s lift was last trained, if that was 3 weeks ago or more.
    static func breakStart(for row: WorkoutExercise, in program: Program, at date: Date) -> Date? {
        guard let exercise = row.exercise, let lastTrained = program.lastTrained(exercise, at: date),
              date.timeIntervalSince(lastTrained) >= breakDuration else { return nil }
        return lastTrained
    }

    /// The plan stays as written. The mark lets the first set decide the weight of the later ones
    /// (see `easeLaterSets`).
    private static func welcomeBack(_ row: WorkoutExercise, exercise: Exercise, lastTrained: Date) {
        defer { row.backFromBreakValue = true }
        // A lift last trained too long ago for the plan to have a weight starts from its max back then.
        guard row.workingSets.allSatisfy({ $0.weightTenthsPlannedPounds == nil }),
              let maxPounds = LiftMax.beforeBreak(for: exercise, excluding: row, lastTrained: lastTrained) else { return }
        if row.liftKind == .strength {
            guard let program = row.programWeek?.programValue else { return }
            let plan = LiftPlanner.strengthPlan(maxPounds: maxPounds, at: LiftPlanner.position(of: row.programWeek, in: program), exercise: exercise)
            row.replacePlannedWarmups(plan.warmups)
            row.replacePlannedWorkingSets(plan.working)
            row.setProgression(rirTarget: row.rirTarget, code: row.progressionCode, note: plan.note)
            row.powerJackLoadTargetValue = maxPounds
        } else {
            row.useStartingWeights(StartingWeights.plan(maxPounds: maxPounds, exercise: exercise))
        }
    }

    /// The weight for a later set planned at `weight`, once the first set back did `reps` of its `target`.
    /// From Epley's formula (see `LiftRules.oneRepMax`): the share of the weight that fits the reps done.
    static func eased(_ weight: Int, reps: Int, target: Int, grid: LoadGrid) -> Int {
        guard target - reps >= shortReps else { return weight }
        let share = Double(30 + reps) / Double(30 + target)
        let lightest = Double(WeightUnit.tenthsPounds(fromKilograms: grid.minimumKilograms))
        return lowered(weight, to: max(Double(weight) * share, lightest), atMost: weight, grid: grid)
    }

    // MARK: Missing the target twice

    static func missed(planned: Int, completed: Int) -> Bool {
        completed * 100 < planned * targetPercent
    }

    /// Last week's row for the same lift on the same day, when that day missed its target in each of the last two weeks.
    static func previousMiss(for row: WorkoutExercise, in program: Program) -> WorkoutExercise? {
        guard let day = row.workoutValue, let week = row.programWeek, week.weekKind != .deload,
              let exercise = row.exercise, week.order >= 2 else { return nil }
        let earlier = [week.order - 1, week.order - 2].compactMap { order in
            program.programWeeks.first { $0.order == order }?.workouts.first { $0.homeOrder == day.homeOrder }
        }
        guard earlier.count == 2, earlier.allSatisfy({ missed(exercise, in: $0) }) else { return nil }
        return day.slotPairs(with: earlier[0]).first { $0.0 === row }?.1
    }

    /// Counts every row of `exercise`. A deload, a skipped day, a substitute or a plan with no weights isn't a miss.
    private static func missed(_ exercise: Exercise, in workout: Workout) -> Bool {
        let rows = workout.liftExercises.filter { $0.exercise === exercise }
        let targets = rows.map { $0.originalWorkingVolumeValue ?? $0.prescribedVolume }
        guard workout.status == .complete, workout.programWeekValue?.weekKind != .deload,
              rows.allSatisfy({ $0.substitute == nil }), targets.allSatisfy({ $0 > 0 }) else { return false }
        let done = rows.flatMap(\.workingSets).filter { $0.status == .complete }
        let volumes = done.compactMap { set in set.weightTenthsPounds.flatMap { weight in set.reps.map { weight * $0 } } }
        guard !done.isEmpty, volumes.count == done.count else { return false }
        return missed(planned: targets.reduce(0, +), completed: volumes.reduce(0, +))
    }

    /// Last week's weight becomes the most this week plans. A hypertrophy lift also steps down once when last
    /// week's sets point lower.
    private static func applyMiss(to row: WorkoutExercise, lastWeek: WorkoutExercise, grid: LoadGrid) {
        let lastMax = row.liftKind != .strength ? lastWeek.sessionMax?.pounds : nil
        for (set, last) in row.setsBesideLastWeek(lastWeek) {
            guard let planned = set.weightTenthsPlannedPounds, let last else { continue }
            var target = Double(last)
            if let lastMax, let reps = set.repsPlanned ?? row.exercise?.repRange.lowerBound {
                let oneStepDown = grid.moved(WeightUnit.kilograms(fromTenthsPounds: last), bySteps: -1)
                let suggested = StartingWeights.workingPounds(maxPounds: lastMax, reps: reps) * 10
                target = min(target, max(suggested, Double(WeightUnit.tenthsPounds(fromKilograms: oneStepDown))))
            }
            set.weightTenthsPlannedPounds = lowered(planned, to: target, atMost: last, grid: grid)
        }
    }

    // MARK: Weights

    /// The load nearest `target`, never above `planned` or `cap`. When every load the lifter has is heavier
    /// than that, such as after changing gyms, the plan stays.
    static func lowered(_ planned: Int, to target: Double, atMost cap: Int, grid: LoadGrid) -> Int {
        guard target < Double(planned) else { return planned }
        let nearest = WeightUnit.tenthsPounds(fromKilograms: grid.nearest(target / 10 * WeightUnit.kilogramsPerPound))
        let limit = min(planned, cap)
        guard nearest > limit else { return nearest }
        let below = WeightUnit.tenthsPounds(fromKilograms: grid.down(WeightUnit.kilograms(fromTenthsPounds: limit) + LoadGrid.storedTolerance))
        return below <= limit ? below : planned
    }
}

extension WorkoutExercise {
    /// Planned weight × reps over its working sets, in tenths of a pound. Zero when any set has no target.
    var prescribedVolume: Int {
        let volumes = workingSets.map { ($0.weightTenthsPlannedPounds ?? 0) * ($0.repsPlanned ?? 0) }
        return volumes.contains(0) ? 0 : volumes.reduce(0, +)
    }

    /// Weighted lifts still planned as the planner left them.
    var canBeReviewed: Bool {
        status == .planned && !keepsHandChanges && !checkInPending && substitute == nil
            && exercise.map(StartingWeights.canSuggest) == true
    }

    /// Its working sets with last week's planned weight for each. Added sets go beside last week's final set.
    fileprivate func setsBesideLastWeek(_ lastWeek: WorkoutExercise?) -> [(WorkoutSet, Int?)] {
        let last = lastWeek?.workingSets ?? []
        return workingSets.enumerated().map { index, set in
            (set, last.isEmpty ? nil : last[min(index, last.count - 1)].weightTenthsPlannedPounds)
        }
    }
}

extension WorkoutExercise {
    /// On the first workout back after a break, a first set that falls short makes the sets still to do lighter.
    /// `old` and `new` are the first set's logged reps before and after a change, nil while it isn't logged, so
    /// reopening it or fixing its reps puts the weights right again. A weight the lifter typed on a later set stays.
    func easeLaterSets(after first: WorkoutSet, was old: Int?, now new: Int?) {
        guard backFromBreakValue == true, substitute == nil, first === workingSets.first,
              let target = firstSetTarget, let grid = exercise.flatMap({ LoadGrid(exercise: $0) }) else { return }
        func eased(_ weight: Int, reps: Int?) -> Int {
            reps.map { PlanReview.eased(weight, reps: $0, target: target, grid: grid) } ?? weight
        }
        for set in workingSets.dropFirst() where set.status == .active {
            // Untouched sets hold their plan, or the weight typed on the first set.
            let untouched = [set.weightTenthsPlannedPounds, first.weightTenthsPounds].compactMap { $0 }
                .first { eased($0, reps: old) == set.weightTenthsPounds }
            guard let untouched else { continue }
            set.weightTenthsPounds = eased(untouched, reps: new)
        }
    }

    /// Under the Working Sets heading while the sets still to do are lighter because of the first one.
    var easedText: String? {
        guard backFromBreakValue == true, substitute == nil, let first = workingSets.first, first.status == .complete,
              let reps = first.reps, let target = firstSetTarget, target - reps >= PlanReview.shortReps,
              workingSets.contains(where: { set in
                  set.status == .active && (set.weightTenthsPounds ?? .max) < (set.weightTenthsPlannedPounds ?? 0)
              }) else { return nil }
        return "Lighter because your first set back fell short"
    }

    private var firstSetTarget: Int? {
        workingSets.first?.repsPlanned ?? exercise?.repRange.lowerBound
    }
}

extension Program {
    /// The question to ask before starting `workout` after 3 weeks or more without any workout, or nil.
    func returnPrompt(for workout: Workout, at date: Date = .now, defaults: UserDefaults = .standard) -> String? {
        if let travel = travelProgram(holding: workout) { return travel.returnPrompt(for: workout, at: date, defaults: defaults) }
        restoreWatchHistory(defaults: defaults)
        guard Self.reviewsBreaks(defaults: defaults), status == .active, workout.status == .planned,
              let last = lastWorkout(at: date), date.timeIntervalSince(last) >= PlanReview.breakDuration,
              workout.liftExercises.contains(where: { $0.canBeReviewed && PlanReview.breakStart(for: $0, in: self, at: date) != nil })
        else { return nil }
        let weeks = Int(date.timeIntervalSince(last) / PlanReview.week)
        return "It's been \(weeks) weeks since your last workout. If your first set falls short, should the next sets get lighter?"
    }

    static func reviewsBreaks(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: AppSettings.Key.adjustAfterBreaks) as? Bool ?? true
    }
}
