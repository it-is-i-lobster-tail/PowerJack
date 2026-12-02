//
//  StrengthPlanner.swift
//  PowerJack
//
//  Writes the weeks of Strengthen programs. It reads the program's weeks into the rules' value types,
//  runs them, and writes the plans back onto the next week's exercises.
//

import Foundation
import OSLog
import SwiftData

enum StrengthPlanner: WeekPlanner {
    /// The time the planner reads as now, when it closes a week or sets up a new program. Nil is now; tests
    /// set it to replay programs on a simulated calendar.
    @TaskLocal static var currentDate: Date?

    /// Program.init runs this before the program is saved, so lift records can't be read yet: week 1
    /// is planned by feel here, and `prepareToStart` reloads each workout from the records as it starts.
    static func setUpFirstWeek(_ week: ProgramWeek, in program: Program) {
        week.setBlock(kind: .build, blockWeek: 1)
        plan(week, history: [], state: StrengthState(), at: currentDate ?? .now)
    }

    /// Closes the week before `week`, logs the lift records and plans `week` from them.
    static func build(_ week: ProgramWeek, in program: Program) {
        guard let index = buildIndex(of: week, in: program) else { return }
        let weeks = program.programWeeks
        let now = currentDate ?? .now
        let source = weeks[index - 1]
        let state = close(source, in: program, at: now)

        copyDays(of: source, into: week) { workoutExercise, sourceExercise, _ in
            // Last week's warmups carry over until the plan writes its own (5.7).
            for warmup in sourceExercise.warmupSets.prefix(WorkoutExercise.maxWarmupSets) {
                workoutExercise.addPlannedSet(
                    type: .warmup,
                    plannedReps: warmup.progressionReps ?? warmup.repsPlanned,
                    plannedWeightTenthsPounds: warmup.progressionWeightTenthsPounds ?? warmup.progressionPlannedWeightTenthsPounds
                )
            }
        }
        week.setBlock(kind: state.clock.upcoming, blockWeek: state.clock.blockWeek)
        plan(week, history: Array(weeks[..<index].reversed()), state: state, at: now)
        Logger.program.info("Built strength week \(index + 1): \(state.clock.upcoming.rawValue), block week \(state.clock.blockWeek)")
    }

    /// A program's last week, or the week it stopped in, has no next week to build, but its sessions still
    /// move the lift records and the block clock, which carry over to the next program (4, 9.5, 15.1).
    static func close(_ week: ProgramWeek, in program: Program) {
        close(week, in: program, at: currentDate ?? .now)
    }

    /// A stopped program's week closed when it stopped. Resuming takes that log back, so the records and the
    /// block clock stand where they did before it, and the week folds in once, when it really ends.
    static func reopen(_ week: ProgramWeek, in program: Program) {
        guard let weekID = week.syncID, let context = program.modelContext else { return }
        do {
            for log in try StrengthLog.written(for: weekID, in: context) {
                context.delete(log)
            }
        } catch {
            Logger.program.error("Could not take back a resumed week's strength log: \(error.localizedDescription)")
        }
    }

    /// Folds a finished week into the lift records and logs them (the weekly loop, steps 1-4).
    @discardableResult
    private static func close(_ week: ProgramWeek, in program: Program, at now: Date) -> StrengthState {
        var state = StrengthLog.latestState(in: program.modelContext)
        // A first week skipped before any workout of it started never took the clock's week, but it was that
        // week all the same, so a deload that was due still counts as done (10.5).
        if week.order == 0, !week.workouts.contains(where: isTrained) {
            week.setBlock(kind: state.clock.upcoming, blockWeek: state.clock.blockWeek)
        }
        fitBlock(&state.clock, weekIndex: week.order, in: program)
        StrengthWeekClose.close(&state, week: closedWeek(week, at: now))
        fitBlock(&state.clock, weekIndex: week.order + 1, in: program)
        if let context = program.modelContext {
            context.insert(StrengthLog(date: now, state: state, sessionID: week.syncID))
            do {
                try StrengthLog.rotate(in: context)
            } catch {
                Logger.program.error("Could not rotate the strength log: \(error.localizedDescription)")
            }
        }
        return state
    }

    /// Runs the rules that depend on what happened since the week was planned: a lift's first week loads
    /// from its record, a break restarts it lighter (12.1), and pain lowers it or opens a check-in (15).
    static func prepareToStart(_ workout: Workout, in program: Program, at date: Date) {
        forEachStartPlan(of: workout, in: program, at: date, updateBlock: true) { entry, start in
            var plan = start.plan
            if plan != start.stored || start.roleChanged {
                // A break or pain moves the working load, and the warm-ups follow it (5.7).
                if start.role != .accessory {
                    plan.warmups = StrengthPrescriber.warmups(
                        for: plan, slot: start.context, record: start.record
                    )
                }
                write(plan, to: entry, role: start.role)
            }
            if start.needsCheckIn, let pain = start.record.pain.ratings.last.flatMap(LevelOfPain.init(rawValue:)) {
                entry.requireCheckIn(sourcePain: pain)
            }
        }
    }

    struct PreviewStability {
        var targets: Set<Int> = []
        var counts: Set<Int> = []
        var normalBench: Set<Int> = []
    }

    /// Forecast only: a preview must never rewrite the session or advance the block.
    static func previewStability(_ workout: Workout, in program: Program, at date: Date) -> PreviewStability {
        var stable = PreviewStability()
        forEachStartPlan(of: workout, in: program, at: date, updateBlock: false) { entry, start in
            guard !start.needsCheckIn, !start.roleChanged else { return }
            if start.plan.sets.count == start.stored.sets.count { stable.counts.insert(entry.order) }
            if start.plan.sets == start.stored.sets {
                stable.targets.insert(entry.order)
                if start.plan.kind == .normal && entry.shownExercise?.catalogID == StrengthLifts.benchID {
                    stable.normalBench.insert(entry.order)
                }
            }
        }
        return stable
    }

    private struct StartPlan {
        let plan: StrengthSlotPlan
        let stored: StrengthSlotPlan
        let role: StrengthRole
        let roleChanged: Bool
        let needsCheckIn: Bool
        let context: StrengthSlotContext
        let record: StrengthLiftRecord
    }

    private static func forEachStartPlan(
        of workout: Workout, in program: Program, at date: Date, updateBlock: Bool,
        apply: (WorkoutExercise, StartPlan) -> Void
    ) {
        guard let week = program.programWeek(containing: workout) else { return }
        let earlierWeeks = Array(program.programWeeks.filter { $0.order < week.order }.reversed())
        var state = StrengthLog.latestState(in: program.modelContext)
        let slots = slotsByExercise(in: week)

        // This week's finished sessions move pain and the break clock, as the week's close will.
        var returnBands: [String: Int] = [:]
        let finished = week.workouts.filter { $0 !== workout && $0.isFinished }.flatMap(\.liftExercises)
        let sessions = finished.compactMap { workoutExercise in
            slots[ObjectIdentifier(workoutExercise)].map { ($0, session(of: workoutExercise, role: $0.role)) }
        }
        for (slot, session) in sessions.sorted(by: { ($0.1.date ?? .distantPast) < ($1.1.date ?? .distantPast) }) {
            StrengthPain.record(&state[slot.key].pain, session: session)
            if session.plan.kind == .returnWeek1, session.trained { returnBands[slot.key] = session.plan.returnBand }
        }
        // A new program starts where the block clock left off, until something in its first week is trained.
        if updateBlock, week.order == 0, !week.workouts.contains(where: { $0 !== workout && isTrained($0) }) {
            week.setBlock(kind: state.clock.upcoming, blockWeek: state.clock.blockWeek)
        }
        fitBlock(&state.clock, weekIndex: week.order, in: program)

        for workoutExercise in workout.liftExercises where workoutExercise.status == .planned {
            guard
                let slot = slots[ObjectIdentifier(workoutExercise)],
                let exercise = workoutExercise.exercise
            else { continue }
            let history = slotHistory(of: workoutExercise, in: workout, weeks: earlierWeeks, slots: slot)
            let record = state[slot.key]
            let context = slotContext(slot, exercise: exercise, history: history, state: state)
            let stored = storedPlan(of: workoutExercise, role: slot.role)
            // A swap earlier in the week can make an accessory a priority lift, or the reverse: such a slot plans
            // afresh for its new role.
            let roleChanged = workoutExercise.strengthRole.map { $0 != slot.role } ?? false
            var plan = history.isEmpty || roleChanged
                ? StrengthPrescriber.plan(context, record: record, clock: state.clock, at: date)
                : stored
            // An exercise switched to bodyweight since its week was planned drops its weights (1.3).
            if context.grid == nil { plan.sets = plan.sets.map(\.repsOnly) }

            if slot.role != .accessory, let grid = context.grid, plan.kind != .returnWeek1 {
                // A lift the records show trained in the last 14 days is not on a break, which spares searching every
                // set it ever had for training in other programs.
                let breakBand = record.lastTrained != nil && returnBand(since: record.lastTrained, at: date) == nil
                    ? nil
                    : returnBand(since: [record.lastTrained, lastCompleted(exercise, before: workout)].compactMap { $0 }.max(), at: date)
                let band = returnBands[slot.key] ?? breakBand
                if let band {
                    let preBreak = history.first { ($0.plan.kind == .normal || $0.plan.kind == .calibration) && $0.hasLoad }
                    StrengthSessionRules.applyReturn(
                        band: band,
                        to: &plan,
                        preBreakKg: preBreak?.plan.intendedKg,
                        e1rmKg: record.e1rmKg,
                        curve: context.curve,
                        grid: grid
                    )
                }
            }
            let needsCheckIn = StrengthPain.apply(
                record.pain,
                to: &plan,
                lastSession: history.first(where: \.trained),
                grid: context.grid
            )
            apply(workoutExercise, StartPlan(
                plan: plan, stored: stored, role: slot.role, roleChanged: roleChanged,
                needsCheckIn: needsCheckIn, context: context, record: record
            ))
        }
    }

    /// Plans `workouts` again from the lift records the week was planned with. `prepareToStart` still runs
    /// the break and pain rules as each one starts.
    static func replan(_ workouts: [Workout], of week: ProgramWeek, in program: Program) {
        var state = StrengthLog.latestState(in: program.modelContext)
        fitBlock(&state.clock, weekIndex: week.order, in: program)
        let earlierWeeks = Array(program.programWeeks.filter { $0.order < week.order }.reversed())
        plan(week, history: earlierWeeks, state: state, at: currentDate ?? .now, writing: workouts)
        Logger.program.info("Replanned \(workouts.count) strength workouts of week \(week.order + 1)")
    }

    // MARK: Planning

    /// Sizes the clock's block to fit the program, for the week at `weekIndex`, so the program ends on a
    /// deload (9.1). A block carried over from the last program counts its weeks before this one.
    private static func fitBlock(_ clock: inout StrengthClock, weekIndex: Int, in program: Program) {
        clock.blockTrainWeeks = ProgramBlocks.buildWeeks(
            blockWeek: clock.blockWeek,
            at: weekIndex,
            programWeeks: program.programLengthWeeks
        )
    }

    /// Plans every slot of `week`, and writes the plans of `workouts`, or of the whole week when nil.
    private static func plan(
        _ week: ProgramWeek,
        history: [ProgramWeek],
        state: StrengthState,
        at now: Date,
        writing workouts: [Workout]? = nil
    ) {
        let slots = slotsByExercise(in: week)
        // Every slot is planned, even ones not written, so a lift's heavy and moderate slots still pair up.
        var plans: [(workoutExercise: WorkoutExercise, slot: Slot, plan: StrengthSlotPlan)] = []
        for workout in week.workouts {
            for workoutExercise in workout.liftExercises {
                guard
                    let slot = slots[ObjectIdentifier(workoutExercise)],
                    let exercise = workoutExercise.exercise
                else { continue }
                let sessions = slotHistory(of: workoutExercise, in: workout, weeks: history, slots: slot)
                let context = slotContext(slot, exercise: exercise, history: sessions, state: state)
                plans.append((workoutExercise, slot, StrengthPrescriber.plan(context, record: state[slot.key], clock: state.clock, at: now)))
            }
        }
        // When a lift's heavy and moderate slots share a load, the heavy one keeps the lower reps (adopted fix 4).
        for index in plans.indices where plans[index].slot.zone == .heavy {
            let heavy = plans[index]
            guard let moderate = plans.first(where: { $0.slot.key == heavy.slot.key && $0.slot.zone == .moderate })?.plan,
                  heavy.plan.topSets == 0, moderate.topSets == 0,
                  heavy.plan.loadKg != nil, heavy.plan.loadKg == moderate.loadKg,
                  heavy.plan.targetReps > moderate.targetReps
            else { continue }
            plans[index].plan.repOffset = moderate.targetReps - heavy.plan.reps
            plans[index].plan.sets = StrengthSlotPlan.uniform(heavy.plan.sets.count, reps: moderate.targetReps, loadKg: heavy.plan.loadKg)
        }
        for (workoutExercise, slot, plan) in plans {
            guard workouts?.contains(where: { $0 === workoutExercise.workoutValue }) ?? true else { continue }
            workoutExercise.clearPlannedProgression()
            write(plan, to: workoutExercise, role: slot.role)
        }
    }

    private static func write(_ plan: StrengthSlotPlan, to workoutExercise: WorkoutExercise, role: StrengthRole) {
        let loaded = role != .accessory
        workoutExercise.replacePlannedWorkingSets(plan.sets.map { ($0.reps, $0.loadKg.map { WeightUnit.tenthsPounds(fromKilograms: $0) }) })
        if let warmups = plan.warmups {
            workoutExercise.replacePlannedWarmups(warmups.map { ($0.reps, $0.loadKg.map { WeightUnit.tenthsPounds(fromKilograms: $0) }) })
        }
        workoutExercise.setProgression(rirTarget: loaded ? plan.rir : nil, code: plan.code, note: note(for: plan))
        workoutExercise.setStrengthTargets(
            role: role,
            reps: loaded ? plan.reps : nil,
            repOffset: loaded ? plan.repOffset : nil,
            intendedLoadKg: plan.intendedKg,
            topSets: plan.topSets
        )
    }

    /// The line under an exercise's aim that says why its plan looks the way it does, and a spotter reminder on a
    /// near-max squat or bench top set (5.2).
    static func note(for plan: StrengthSlotPlan) -> String? {
        let why: String? = switch plan.kind {
        case .calibration where plan.loadKg == nil && plan.topSets > 0:
            "Top set: work up to a weight you could lift \(plan.repsToFailure) times. Do \(plan.reps). Back-off sets follow from it."
        case .calibration where plan.loadKg == nil:
            "Pick a weight you could lift \(plan.repsToFailure) times. Do \(plan.reps)."
        case .deload: "Lighter week: easier on purpose so you can recover."
        case .microDeload: "One lighter week for this lift."
        case .returnWeek1, .returnWeek2: "Back from a break, a little lighter."
        case .painLighter: "Lighter while the pain settles."
        case .painCut: "Eased off for pain. It builds back with each pain-free session."
        case .normal where plan.rules.contains("11.5"): "Changed up to get past a plateau."
        default: nil
        }
        let spotter = plan.rules.contains("5.2") && plan.topSets > 0 ? "Heavy top set: use a spotter or set the safety arms." : nil
        let lines = [why, spotter].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    // MARK: Reading the program

    struct Slot {
        var key: String
        var role: StrengthRole
        var zone: StrengthZone?
        /// Which of this exercise's slots in its workout it is, for matching across weeks.
        var occurrence: Int
    }

    /// Every exercise of the week with its role. A priority lift's slots alternate heavy and moderate
    /// in workout order (5.3).
    static func slotsByExercise(in week: ProgramWeek) -> [ObjectIdentifier: Slot] {
        let priorityKeys = StrengthLifts.priorityKeys(in: week.workouts.map { $0.liftExercises.compactMap(\.exercise) })
        var slots: [ObjectIdentifier: Slot] = [:]
        var liftSlots: [String: Int] = [:]
        for workout in week.workouts {
            var occurrences: [String: Int] = [:]
            for workoutExercise in workout.liftExercises {
                guard let exercise = workoutExercise.exercise else { continue }
                let key = StrengthLifts.key(for: exercise)
                let role = StrengthLifts.role(of: exercise, priorityKeys: priorityKeys)
                liftSlots[key, default: 0] += 1
                let zone: StrengthZone? = role == .primary
                    ? (liftSlots[key, default: 1].isMultiple(of: 2) ? .moderate : .heavy)
                    : nil
                slots[ObjectIdentifier(workoutExercise)] = Slot(key: key, role: role, zone: zone, occurrence: occurrences[key, default: 0])
                occurrences[key, default: 0] += 1
            }
        }
        return slots
    }

    /// The same slot in earlier weeks, newest first: same day, same exercise, same place among its repeats.
    private static func slotHistory(
        of workoutExercise: WorkoutExercise,
        in workout: Workout,
        weeks: [ProgramWeek],
        slots slot: Slot
    ) -> [StrengthSession] {
        weeks.compactMap { week in
            guard let earlierWorkout = week.workouts.first(where: { $0.order == workout.order }) else { return nil }
            let matches = earlierWorkout.liftExercises.filter { $0.exercise === workoutExercise.exercise }
            guard matches.indices.contains(slot.occurrence) else { return nil }
            return session(of: matches[slot.occurrence], role: slot.role)
        }
    }

    private static func slotContext(_ slot: Slot, exercise: Exercise, history: [StrengthSession], state: StrengthState) -> StrengthSlotContext {
        let parent = exercise.catalogID.flatMap { StrengthLifts.variants[$0] }.map { variant in
            (record: state[variant.parentID], ratio: variant.ratio)
        }
        return StrengthSlotContext(
            key: slot.key,
            role: slot.role,
            zone: slot.zone,
            curve: StrengthLifts.curve(for: exercise),
            grid: LoadGrid(exercise: exercise),
            needsSpotter: StrengthLifts.needsSpotter(exercise),
            repRange: exercise.repRange,
            history: history,
            parent: parent
        )
    }

    private static func closedWeek(_ week: ProgramWeek, at now: Date) -> StrengthClosedWeek {
        let slots = slotsByExercise(in: week)
        let entries = week.workouts.flatMap(\.liftExercises).compactMap { workoutExercise -> StrengthClosedWeek.Entry? in
            guard let slot = slots[ObjectIdentifier(workoutExercise)], let exercise = workoutExercise.exercise else { return nil }
            return StrengthClosedWeek.Entry(
                key: slot.key,
                role: slot.role,
                zone: slot.zone,
                curve: StrengthLifts.curve(for: exercise),
                session: session(of: workoutExercise, role: slot.role)
            )
        }
        return StrengthClosedWeek(
            entries: entries,
            priorityKeys: StrengthLifts.priorityKeys(in: week.workouts.map { $0.liftExercises.compactMap(\.exercise) }),
            kind: week.weekKind ?? .build,
            closedAt: now
        )
    }

    /// The plan written on a slot. Slots the planner never wrote (a swapped exercise) read as by-feel weeks.
    private static func storedPlan(of workoutExercise: WorkoutExercise, role: StrengthRole) -> StrengthSlotPlan {
        let parsed = StrengthSlotPlan.parse(code: workoutExercise.progressionCode)
        let sets = workoutExercise.workingSets.map {
            StrengthPlannedSet(reps: $0.repsPlanned, loadKg: $0.progressionPlannedWeightTenthsPounds.map { WeightUnit.kilograms(fromTenthsPounds: $0) })
        }
        // An accessory stores no target, so its reps are its first set's, or the bottom of its range.
        let fallbackReps = role == .accessory ? workoutExercise.exercise?.repRange.lowerBound : nil
        var plan = StrengthSlotPlan(
            kind: parsed?.kind ?? (role == .accessory ? .accessory : .calibration),
            reps: workoutExercise.targetReps ?? sets.first?.reps ?? fallbackReps ?? StrengthRules.repsMinNormal,
            rir: workoutExercise.rirTarget ?? 2,
            sets: sets,
            repOffset: workoutExercise.repOffset ?? 0,
            intendedKg: workoutExercise.intendedLoadKg,
            returnBand: parsed?.returnBand ?? 0,
            rules: parsed?.rules ?? []
        )
        plan.topSets = workoutExercise.topSets
        return plan
    }

    private static func session(of workoutExercise: WorkoutExercise, role: StrengthRole) -> StrengthSession {
        let working = workoutExercise.workingSets
        return StrengthSession(
            plan: storedPlan(of: workoutExercise, role: role),
            sets: working.map {
                StrengthSession.LoggedSet(
                    loadKg: $0.progressionWeightTenthsPounds.map { WeightUnit.kilograms(fromTenthsPounds: $0) },
                    reps: $0.progressionReps,
                    plannedLoadKg: $0.progressionPlannedWeightTenthsPounds.map { WeightUnit.kilograms(fromTenthsPounds: $0) },
                    completed: $0.status == .complete
                )
            },
            // A top set is rated on its own, right after it; the feedback's rating is the last set's.
            rir: workoutExercise.topSets > 0
                ? (workoutExercise.topSetRepsInReserve ?? workoutExercise.feedback?.repsInReserve)?.rawValue
                : workoutExercise.feedback?.repsInReserve?.rawValue,
            pain: workoutExercise.feedback?.levelOfPain.rawValue,
            date: working.filter { $0.status == .complete }.compactMap(\.completedAt).max(),
            plannedRole: workoutExercise.strengthRole
        )
    }

    /// A working set of the workout was done.
    private static func isTrained(_ workout: Workout) -> Bool {
        workout.liftExercises.contains { $0.completedWorkingSets > 0 }
    }

    /// The break band (12.2) for a lift last trained at `lastTrained`, or `nil` when it isn't on a break.
    private static func returnBand(since lastTrained: Date?, at date: Date) -> Int? {
        StrengthSessionRules.daysOff(since: lastTrained, at: date).flatMap { StrengthSessionRules.returnBand(daysOff: $0) }
    }

    /// When the exercise last had a working set done, in any program, so training in other styles counts.
    private static func lastCompleted(_ exercise: Exercise, before workout: Workout) -> Date? {
        (exercise.workoutExercisesValue ?? [])
            .filter { $0.workoutValue !== workout }
            .flatMap(\.workingSets)
            .filter { $0.status == .complete }
            .compactMap(\.completedAt)
            .max()
    }

    // MARK: In session

    /// 6.2: a working set short of its target reps lowers the prefilled loads of the sets still to do.
    /// Sets the lifter already changed keep their weight. A top set's back-offs follow its rating instead.
    /// A one-time substitute's loads aren't the plan's, so its sets keep the weights they were given.
    static func didComplete(_ workoutSet: WorkoutSet, in workoutExercise: WorkoutExercise) {
        guard
            workoutExercise.strengthRole != nil,
            workoutExercise.substitute == nil,
            !workoutSet.isWarmup,
            !workoutExercise.isTopSet(workoutSet),
            workoutSet.status == .complete,
            let planned = workoutSet.repsPlanned,
            let reps = workoutSet.reps, reps < planned,
            let load = workoutSet.weightTenthsPounds,
            let exercise = workoutExercise.exercise,
            let grid = LoadGrid(equipment: exercise.equipment)
        else { return }

        for later in workoutExercise.workingSets where later.order > workoutSet.order && later.status == .active {
            // Weeks picked by feel have no planned load, so the short set's own load stands in for it.
            let plannedLoad = later.weightTenthsPlannedPounds ?? load
            guard [nil, plannedLoad, load].contains(later.weightTenthsPounds) else { continue }
            let cut = StrengthSessionRules.loadAfterMiss(
                setLoadKg: WeightUnit.kilograms(fromTenthsPounds: load),
                missingReps: planned - reps,
                plannedKg: WeightUnit.kilograms(fromTenthsPounds: plannedLoad),
                grid: grid
            )
            later.weightTenthsPounds = WeightUnit.tenthsPounds(fromKilograms: cut)
        }
    }
}

extension StrengthPlanner {
    /// 5.10: once the top set is rated, the back-offs still to do take their share of the weight it was lifted at,
    /// 2.5% more for each rep easier than its aim (up to 2) and 4% less for each rep harder or missed (up to 3).
    /// Back-offs the lifter already changed keep their weight. By-feel weeks get their back-off weights here.
    static func didRateTopSet(in workoutExercise: WorkoutExercise) {
        guard
            workoutExercise.strengthRole == .primary,
            workoutExercise.substitute == nil,
            workoutExercise.topSets > 0,
            let rated = workoutExercise.topSetRepsInReserve?.rawValue,
            let top = workoutExercise.workingSets.first, top.status == .complete,
            let reps = top.reps, reps > 0,
            let lifted = top.weightTenthsPounds,
            let exercise = workoutExercise.exercise,
            let grid = LoadGrid(equipment: exercise.equipment)
        else { return }
        let backs = workoutExercise.workingSets.dropFirst(workoutExercise.topSets)
        let liftedKg = WeightUnit.kilograms(fromTenthsPounds: lifted)
        let backKg = StrengthSessionRules.backOffLoad(
            topKg: liftedKg,
            share: backShare(top: top, back: backs.first),
            reps: reps,
            plannedReps: top.repsPlanned ?? reps,
            rated: rated,
            aim: workoutExercise.rirTarget ?? StrengthRules.rirMin,
            grid: grid
        )
        for back in backs where back.status == .active {
            guard [nil, back.weightTenthsPlannedPounds].contains(back.weightTenthsPounds) else { continue }
            back.weightTenthsPounds = WeightUnit.tenthsPounds(fromKilograms: backKg)
        }
    }

    /// The back-offs' planned share of the top set, or the by-feel default when either had no planned weight.
    private static func backShare(top: WorkoutSet, back: WorkoutSet?) -> Double {
        guard let topPlanned = top.weightTenthsPlannedPounds, topPlanned > 0, let backPlanned = back?.weightTenthsPlannedPounds else {
            return StrengthRules.backShareByFeel
        }
        return Double(backPlanned) / Double(topPlanned)
    }
}

extension WorkoutExercise {
    /// Strengthen rests 3:00 after priority lift sets and 2:15 after their close variants (5.6), unless the
    /// exercise has its own rest. Keyed off the slot's role, which only StrengthPlanner sets, so the rest
    /// timer never reaches up to the Program.
    var strengthRestDuration: Duration? {
        guard shownExercise?.customRestTime == nil else { return nil }
        switch strengthRole {
        case .primary: return .seconds(StrengthRules.restPrimarySeconds)
        case .secondary: return .seconds(StrengthRules.restSecondarySeconds)
        case .accessory, nil: return nil
        }
    }
}
