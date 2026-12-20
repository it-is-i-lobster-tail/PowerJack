//
//  LiftPlanner.swift
//  PowerJack
//
//  Writes Strength and PowerJack weeks. Strength lifts run sets of 5 from their one-rep max, building through
//  each block; every other lift progresses by Build's rules, as focus or non focus. Deloads: strength 3 × 5 at 70%,
//  hypertrophy 2 fewer sets.
//

import Foundation
import OSLog
import SwiftData

enum LiftPlanner: WeekPlanner {
    typealias PlannedSet = (reps: Int?, weightTenthsPounds: Int?)

    // MARK: WeekPlanner

    static func setUpFirstWeek(_ week: ProgramWeek, in program: Program) {
        placeInBlock(week, at: 0, in: program)
        let kinds = kinds(in: week, of: program)
        for workout in week.workouts {
            for workoutExercise in workout.liftExercises {
                guard let kind = kinds[ObjectIdentifier(workoutExercise)] else { continue }
                planFirstWeek(workoutExercise, as: kind, in: program)
            }
        }
        Logger.program.info("Set up week 1 of a lift program")
    }

    static func build(_ week: ProgramWeek, in program: Program) {
        guard let index = buildIndex(of: week, in: program) else { return }
        placeInBlock(week, at: index, in: program)
        let source = program.programWeeks[index - 1]
        let kinds = kinds(in: source, of: program)
        copyDays(of: source, into: week) { workoutExercise, sourceExercise, sourceWorkout in
            guard let kind = kinds[ObjectIdentifier(sourceExercise)] else { return }
            plan(workoutExercise, as: kind, like: sourceExercise, in: sourceWorkout, weekIndex: index, program: program)
        }
        Logger.program.info("Built lift week \(index + 1)")
    }

    static func prepareToStart(_ workout: Workout, in program: Program, at date: Date) {
        if LiftReturn.adjusting { adjustForReturn(workout, in: program, at: date) }
        // Strength lifts plan from the newest max, so a second session in the week follows the first. Back after
        // a gap, with the lifter's yes, that max moves for the gap (see `LiftReturn`).
        for workoutExercise in workout.liftExercises where workoutExercise.liftKind == .strength && workoutExercise.status == .planned {
            let ask = workoutExercise.progressionCode == WorkoutExercise.LiftCode.ask
            workoutExercise.clearPlannedProgression()
            planStrength(workoutExercise, in: program, ask: ask, at: date)
        }
    }

    static func replan(_ workouts: [Workout], of week: ProgramWeek, in program: Program) {
        let weeks = program.programWeeks
        guard let index = weeks.firstIndex(where: { $0 === week }) else { return }
        placeInBlock(week, at: index, in: program)
        if index == 0 {
            replanFirstWeek(workouts, of: week, in: program)
            return
        }
        let source = weeks[index - 1]
        let kinds = kinds(in: source, of: program)
        for workout in workouts {
            guard let sourceWorkout = source.workouts.first(where: { $0.homeOrder == workout.homeOrder }) else { continue }
            for (workoutExercise, sourceExercise) in workout.slotPairs(with: sourceWorkout)
            where !workoutExercise.keepsHandChanges {
                guard let kind = kinds[ObjectIdentifier(sourceExercise)] else { continue }
                workoutExercise.clearPlannedProgression()
                plan(workoutExercise, as: kind, like: sourceExercise, in: sourceWorkout, weekIndex: index, program: program)
            }
        }
        Logger.program.info("Replanned \(workouts.count) lift workouts of week \(index + 1)")
    }

    /// Week 1 has no week before it, so its days that haven't started are planned again as `setUpFirstWeek`
    /// plans them, keeping the sets of every lift but the strength ones.
    private static func replanFirstWeek(_ workouts: [Workout], of week: ProgramWeek, in program: Program) {
        let kinds = kinds(in: week, of: program)
        for workout in workouts {
            for workoutExercise in workout.liftExercises where !workoutExercise.keepsHandChanges {
                guard let kind = kinds[ObjectIdentifier(workoutExercise)] else { continue }
                workoutExercise.clearPlannedProgression()
                planFirstWeek(workoutExercise, as: kind, in: program)
            }
        }
        Logger.program.info("Replanned \(workouts.count) lift workouts of week 1")
    }

    // MARK: Back after a gap

    /// The hypertrophy lifts of `workout` back after 14 days or more: each is planned again as its week planned
    /// it, then its weights move by the return's share, so starting the same plan again never takes it twice.
    /// Lifts changed by hand stay as they are. Strength lifts move their max in `planStrength`.
    private static func adjustForReturn(_ workout: Workout, in program: Program, at date: Date) {
        guard let week = workout.programWeekValue, let index = program.programWeeks.firstIndex(where: { $0 === week }) else { return }
        let level = LiftingLevel.current(in: program.modelContext, now: date)
        WorkoutExercise.$keepingHandChanges.withValue(true) {
            for workoutExercise in workout.liftExercises
            where workoutExercise.liftKind != nil && workoutExercise.liftKind != .strength && !workoutExercise.keepsHandChanges {
                guard
                    let gap = LiftReturn.gap(for: workoutExercise, at: date),
                    replanForReturn(workoutExercise, in: workout, weekIndex: index, program: program)
                else { continue }
                workoutExercise.scalePlannedWeights(by: LiftReturn.factor(after: gap, level: level))
                TraceLog.record(.workout, "Adjusted \(workoutExercise.traceDescription) for \(gap.weeks) weeks away")
            }
        }
    }

    /// Plans a hypertrophy lift of `workout` again as `replan` would. False when there's nothing to plan it from.
    private static func replanForReturn(_ workoutExercise: WorkoutExercise, in workout: Workout, weekIndex index: Int, program: Program) -> Bool {
        let weeks = program.programWeeks
        if index > 0,
           let sourceWorkout = weeks[index - 1].workouts.first(where: { $0.homeOrder == workout.homeOrder }),
           let sourceExercise = workout.slotPairs(with: sourceWorkout).first(where: { $0.0 === workoutExercise })?.1,
           let kind = kinds(in: weeks[index - 1], of: program)[ObjectIdentifier(sourceExercise)], kind != .strength {
            workoutExercise.clearPlannedProgression()
            plan(workoutExercise, as: kind, like: sourceExercise, in: sourceWorkout, weekIndex: index, program: program)
            return true
        }
        if index == 0, let kind = kinds(in: weeks[0], of: program)[ObjectIdentifier(workoutExercise)], kind != .strength {
            workoutExercise.clearPlannedProgression()
            planFirstWeek(workoutExercise, as: kind, in: program)
            return true
        }
        // A lift new to the week takes its suggested weights again.
        if workoutExercise.progressionNote == StartingWeights.estimatedNote {
            workoutExercise.suggestStartingWeights()
            return true
        }
        return false
    }

    // MARK: Kinds

    /// Each lift's job in `week`, by its row. Strength programs pick strength lifts as Strengthen did. PowerJack
    /// picks its main lifts and alternates their days through the week: the 1st, 3rd, 5th… are strength and the
    /// 2nd, 4th… hypertrophy focus. A second entry of a main lift in the same workout is hypertrophy focus.
    static func kinds(in week: ProgramWeek, of program: Program) -> [ObjectIdentifier: LiftKind] {
        let rows = week.daysInHomeOrder.map { $0.liftExercises.filter { $0.exercise != nil } }
        var kinds: [ObjectIdentifier: LiftKind] = [:]
        switch program.templateType {
        case .powerJack:
            let roles = PowerJackRoles.assign(rows.map { $0.compactMap(\.exercise).map(PowerJackExercise.init) })
            for (dayRows, dayRoles) in zip(rows, roles) {
                for (row, role) in zip(dayRows, dayRoles) {
                    switch role.role {
                    case .main:
                        kinds[ObjectIdentifier(row)] = role.tag == .volume ? .focus : .strength
                    case .secondary:
                        kinds[ObjectIdentifier(row)] = .focus
                    case .accessory:
                        kinds[ObjectIdentifier(row)] = .other
                    }
                }
            }
        case .strength, .hypertrophy:
            let keys = StrengthLifts.priorityKeys(in: rows.map { $0.compactMap(\.exercise) })
            for row in rows.joined() {
                guard let exercise = row.exercise else { continue }
                switch StrengthLifts.role(of: exercise, priorityKeys: keys) {
                case .primary: kinds[ObjectIdentifier(row)] = .strength
                case .secondary: kinds[ObjectIdentifier(row)] = .focus
                case .accessory: kinds[ObjectIdentifier(row)] = .other
                }
            }
        }
        return kinds
    }

    // MARK: Planning a slot

    /// A week 1 slot: strength lifts from their max; the rest keep the template's sets, as Build does.
    private static func planFirstWeek(_ workoutExercise: WorkoutExercise, as kind: LiftKind, in program: Program) {
        if kind == .strength {
            planStrength(workoutExercise, in: program)
        } else {
            workoutExercise.setProgression(rirTarget: nil, code: code(for: kind, deload: false), note: nil)
            workoutExercise.suggestStartingWeights()
        }
    }

    private static func plan(
        _ workoutExercise: WorkoutExercise,
        as kind: LiftKind,
        like sourceExercise: WorkoutExercise,
        in sourceWorkout: Workout,
        weekIndex: Int,
        program: Program
    ) {
        let deload = program.programWeeks[weekIndex].weekKind == .deload
        if kind == .strength {
            planStrength(workoutExercise, in: program)
            return
        }
        // Hypertrophy progresses from the last build week, so a deload in between doesn't count.
        let buildWeeks = program.programWeeks[..<weekIndex].filter { $0.weekKind != .deload }
        let match = buildWeeks.last.flatMap { matching(sourceExercise, in: sourceWorkout, week: $0) }
        if let match {
            let (lastExercise, lastWorkout) = match
            if deload {
                // A deload keeps last week's weights and reps on 2 fewer sets.
                let sets = LiftRules.deloadHypertrophySets(after: lastExercise.workingSets.count)
                workoutExercise.replacePlannedWarmups(lastExercise.warmupSets.map(done))
                workoutExercise.replacePlannedWorkingSets(Array(lastExercise.workingSets.prefix(sets).map(done)))
            } else if let exercise = lastExercise.exercise {
                let focus: Set<Muscle> = kind == .focus ? [exercise.primaryMuscle] : []
                ProgressionPlanner.plan(
                    workoutExercise,
                    from: lastExercise,
                    in: lastWorkout,
                    weeks: Array(buildWeeks),
                    focusMuscles: focus,
                    credits: buildWeeks.last.map(ProgressionPlanner.muscleSetCredits) ?? [:],
                    program: program
                )
            }
        } else {
            // New to the program: two sets, as week 1's are.
            let empty: PlannedSet = (nil, nil)
            workoutExercise.replacePlannedWorkingSets(Array(repeating: empty, count: WorkoutExercise.initialSets))
        }
        workoutExercise.setProgression(
            rirTarget: deload ? LiftRules.deloadRIRTarget : nil,
            code: code(for: kind, deload: deload),
            note: deload ? "Lighter week: fewer sets, no extra reps." : nil
        )
        // A lift new to the program starts from weights suggested from its max.
        if match == nil { workoutExercise.suggestStartingWeights() }
    }

    /// Writes a strength lift's sets from its newest max. The first time a program reaches the lift, the lifter
    /// is asked to confirm that max (see `WorkoutExercise.needsLiftMaxConfirmation`).
    private static func planStrength(_ workoutExercise: WorkoutExercise, in program: Program, ask: Bool? = nil, at date: Date = .now) {
        guard let exercise = workoutExercise.exercise else { return }
        let day = position(of: workoutExercise.programWeek, in: program)
        let deload = day.deload
        let max = LiftReturn.startingMax(LiftMax.current(for: exercise, excluding: workoutExercise, now: date), for: workoutExercise, at: date)
        let settled = ask == false || program.programWeeks
            .flatMap(\.workouts)
            .flatMap(\.liftExercises)
            .contains { $0 !== workoutExercise && $0.exercise === exercise && $0.settledLiftMax }
        let plan = strengthPlan(maxPounds: max, at: day, exercise: exercise)
        workoutExercise.replacePlannedWarmups(plan.warmups)
        workoutExercise.replacePlannedWorkingSets(plan.working)
        let code: String
        if deload {
            code = WorkoutExercise.LiftCode.strengthDeload
        } else if !settled {
            code = WorkoutExercise.LiftCode.ask
        } else {
            code = max == nil ? WorkoutExercise.LiftCode.feel : WorkoutExercise.LiftCode.strength
        }
        workoutExercise.setProgression(rirTarget: deload ? LiftRules.deloadRIRTarget : LiftRules.rirTarget, code: code, note: plan.note)
        workoutExercise.powerJackLoadTargetValue = max
    }

    /// A strength lift's sets at `day`'s place in its block: ramp warmups, then the block's sets of 5 at 85% of
    /// `maxPounds` and sets of 3 at 90%, or 3 × 5 at 70% on a deload, on the exercise's load steps. With no max,
    /// the weights are left for the lifter to work up to.
    static func strengthPlan(maxPounds: Double?, at day: LiftDay, exercise: Exercise) -> (warmups: [PlannedSet], working: [PlannedSet], note: String?) {
        let scheme = LiftRules.scheme(at: day)
        guard let maxPounds else {
            let threes = scheme.threes > 0 ? ", then the 3s a little heavier" : ""
            let note = "Work up in sets of 5 to a weight that leaves about 1 rep. Do your 5s there\(threes)."
            let warmups: [PlannedSet] = LiftRules.warmups.map { ($0.reps, nil) }
            let fives: [PlannedSet] = Array(repeating: (LiftRules.workingReps, nil), count: scheme.fives)
            let threeSets: [PlannedSet] = Array(repeating: (LiftRules.heavyReps, nil), count: scheme.threes)
            return (warmups, fives + threeSets, note)
        }
        let grid = LoadGrid(exercise: exercise)
        func load(_ share: Double) -> Double {
            let kilograms = maxPounds * share * WeightUnit.kilogramsPerPound
            return grid.map { $0.nearest(kilograms) } ?? kilograms
        }
        let fiveKg = load(scheme.fiveShare)
        let five = WeightUnit.tenthsPounds(fromKilograms: fiveKg)
        let three = WeightUnit.tenthsPounds(fromKilograms: load(LiftRules.heavyShare))
        var warmups: [PlannedSet] = []
        for warmup in LiftRules.warmups {
            var kilograms = fiveKg * warmup.share
            if let grid { kilograms = max(grid.share(kilograms), grid.minimumKilograms) }
            let tenths = WeightUnit.tenthsPounds(fromKilograms: kilograms)
            // A warmup as heavy as the working sets, or the same as the one before, is left out.
            guard tenths < five, tenths != warmups.last?.weightTenthsPounds else { continue }
            warmups.append((warmup.reps, tenths))
        }
        let maxText = "\(Int(maxPounds.rounded())) lb"
        let note: String
        if day.deload {
            note = "Lighter week: 3 × 5 at 70% of your \(maxText) max."
        } else if scheme.threes > 0 {
            note = "3 × 5 at 85% and \(scheme.threes) × 3 at 90% of your \(maxText) max."
        } else {
            note = "\(scheme.fives) × 5 at 85% of your \(maxText) max."
        }
        let fives: [PlannedSet] = Array(repeating: (LiftRules.workingReps, five), count: scheme.fives)
        let threeSets: [PlannedSet] = Array(repeating: (LiftRules.heavyReps, three), count: scheme.threes)
        return (warmups, fives + threeSets, note)
    }

    /// Where `week` sits in its program's blocks: which block, which week of it, and whether it's the deload.
    static func position(of week: ProgramWeek?, in program: Program) -> LiftDay {
        guard let week, let index = program.programWeeks.firstIndex(where: { $0 === week }) else {
            return LiftDay(block: 1, week: 1, deload: false)
        }
        let layout = ProgramBlocks.layout(weeks: program.programLengthWeeks, carry: 0)
        guard layout.indices.contains(index) else { return LiftDay(block: 1, week: index + 1, deload: false) }
        let lastDeload = layout[..<index].lastIndex(of: .deload)
        return LiftDay(
            block: layout[..<index].filter { $0 == .deload }.count + 1,
            week: index - (lastDeload.map { $0 + 1 } ?? 0) + 1,
            deload: layout[index] == .deload
        )
    }

    // MARK: Helpers

    /// Labels week `index` build or deload, from blocks fit to the program's length.
    private static func placeInBlock(_ week: ProgramWeek, at index: Int, in program: Program) {
        let layout = ProgramBlocks.layout(weeks: program.programLengthWeeks, carry: 0)
        guard layout.indices.contains(index) else {
            week.setBlock(kind: .build, blockWeek: index + 1)
            return
        }
        let lastDeload = layout[..<index].lastIndex(of: .deload)
        week.setBlock(kind: layout[index], blockWeek: index - (lastDeload.map { $0 + 1 } ?? 0) + 1)
    }

    private static func code(for kind: LiftKind, deload: Bool) -> String {
        let base = kind == .focus ? WorkoutExercise.LiftCode.focus : WorkoutExercise.LiftCode.other
        return deload ? base + WorkoutExercise.LiftCode.deloadSuffix : base
    }

    /// A set as it was done, or as planned when it wasn't logged.
    private static func done(_ workoutSet: WorkoutSet) -> PlannedSet {
        (workoutSet.progressionReps ?? workoutSet.repsPlanned,
         workoutSet.progressionWeightTenthsPounds ?? workoutSet.progressionPlannedWeightTenthsPounds)
    }

    /// The same exercise at the same day and position in `week`.
    private static func matching(_ workoutExercise: WorkoutExercise, in workout: Workout, week: ProgramWeek) -> (WorkoutExercise, Workout)? {
        guard
            let olderWorkout = week.workouts.first(where: { $0.homeOrder == workout.homeOrder }),
            let older = olderWorkout.liftExercises.first(where: { $0.order == workoutExercise.order && $0.exercise === workoutExercise.exercise })
        else { return nil }
        return (older, olderWorkout)
    }
}

/// A lift's one-rep max, from every program's logs.
enum LiftMax {
    /// After a strength session, the average of its set estimates with the reps left counted on every set, rising
    /// at most the lifting level allows and never dropping when the plan was met (`LiftRules.nextMax`). Pain of
    /// moderate or worse holds the max. Hypertrophy sessions in between don't move it, so the cap always holds.
    /// Before the first strength session, the best set of the last 12 weeks in any program or import, or
    /// Strengthen's record. Deload weeks never count. Nil when there's nothing to go on.
    /// A max the lifter entered wins until a strength session started after it.
    static func current(for exercise: Exercise, excluding slot: WorkoutExercise? = nil, now: Date = .now) -> Double? {
        let sessions = sessions(of: exercise, excluding: slot)
        if let entered = entered(for: exercise, sessions: sessions) { return entered }

        if let last = sessions.last(where: { $0.row.liftKind == .strength }) {
            let planned = last.row.liftMaxPounds
            guard let estimate = LiftRules.nextMax(planned: planned, sets: last.sets, repsLeft: last.repsLeft, metPlan: last.metPlan, level: LiftingLevel.current(in: exercise.modelContext, now: now)) else { return nil }
            if last.row.feedback?.levelOfPain.rawValue ?? 0 >= LevelOfPain.moderate.rawValue, let planned {
                return min(estimate, planned)
            }
            return estimate
        }

        let cutoff = now.addingTimeInterval(-Double(LiftRules.historyDays) * 86_400)
        var best = sessions.filter { $0.date >= cutoff }.compactMap { session in
            session.sets.indices.compactMap { index in
                let set = session.sets[index]
                return LiftRules.oneRepMax(pounds: set.pounds, reps: set.reps + (index == session.sets.count - 1 ? session.repsLeft ?? 0 : 0))
            }.max()
        }.max()
        if let imported = importedBest(for: exercise, since: cutoff) {
            best = max(best ?? 0, imported)
        }
        let record = StrengthLog.latestState(in: exercise.modelContext)[StrengthLifts.key(for: exercise)]
        if let kilograms = record.e1rmKg, let trained = record.lastTrained, trained >= cutoff {
            best = max(best ?? 0, kilograms / WeightUnit.kilogramsPerPound)
        }
        return best
    }

    /// The max the lifter entered, while it still holds: until a strength session started after it.
    static func entered(for exercise: Exercise) -> Double? {
        entered(for: exercise, sessions: sessions(of: exercise, excluding: nil))
    }

    private static func entered(for exercise: Exercise, sessions: [Session]) -> Double? {
        guard let pounds = exercise.enteredMaxPoundsValue, let date = exercise.enteredMaxAtValue,
              !sessions.contains(where: { $0.row.liftKind == .strength && $0.started > date })
        else { return nil }
        return pounds
    }

    private static func sessions(of exercise: Exercise, excluding slot: WorkoutExercise?) -> [Session] {
        (exercise.workoutExercisesValue ?? [])
            .filter { $0 !== slot && $0.programWeek?.weekKind != .deload && !(slot.map($0.comesAfter) ?? false) }
            .compactMap(session)
            .sorted { $0.date < $1.date }
    }

    /// The best set estimate among imported sets (such as from FitNotes) on or after `date`.
    private static func importedBest(for exercise: Exercise, since date: Date) -> Double? {
        guard let context = exercise.modelContext, let key = exercise.syncKey else { return nil }
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        // Training days are stored as "yyyy-MM-dd", which sort like dates.
        let first = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let sets = (try? context.fetch(FetchDescriptor<ImportedSet>(predicate: #Predicate { $0.exerciseKey == key }))) ?? []
        return sets.filter { $0.trainingDay >= first }.compactMap { set -> Double? in
            guard let tenths = set.weightTenthsPounds, let reps = set.reps else { return nil }
            return LiftRules.oneRepMax(pounds: Double(tenths) / 10, reps: reps)
        }.max()
    }

    private struct Session {
        var row: WorkoutExercise
        var date: Date
        /// When its first set was logged.
        var started: Date
        var sets: [(pounds: Double, reps: Int)]
        var repsLeft: Int?
        /// Every planned working set done, each at its planned weight and reps or more.
        var metPlan: Bool
    }

    private static func session(_ row: WorkoutExercise) -> Session? {
        let done = row.workingSets.filter { $0.status == .complete }
        let sets = done.compactMap { set -> (pounds: Double, reps: Int)? in
            guard let tenths = set.progressionWeightTenthsPounds, tenths > 0, let reps = set.progressionReps, reps > 0 else { return nil }
            return (Double(tenths) / 10, reps)
        }
        let dates = done.compactMap(\.completedAt)
        guard !sets.isEmpty, let date = dates.max(), let started = dates.min() else { return nil }
        let metPlan = done.count == row.workingSets.count && done.allSatisfy { set in
            (set.progressionReps ?? 0) >= (set.repsPlanned ?? 0)
                && (set.progressionWeightTenthsPounds ?? 0) >= (set.weightTenthsPlannedPounds ?? 0)
        }
        return Session(row: row, date: date, started: started, sets: sets, repsLeft: row.feedback?.repsInReserve?.rawValue, metPlan: metPlan)
    }
}

private extension WorkoutExercise {
    /// In `slot`'s week but on a later day than `slot`'s own, though done first because a day was done early.
    /// A max plans as if the week ran in order, so such a session doesn't count yet.
    func comesAfter(_ slot: WorkoutExercise) -> Bool {
        guard let week = slot.programWeek, programWeek === week,
              let home = workoutValue?.homeOrder, let slotHome = slot.workoutValue?.homeOrder
        else { return false }
        return home > slotHome
    }
}
