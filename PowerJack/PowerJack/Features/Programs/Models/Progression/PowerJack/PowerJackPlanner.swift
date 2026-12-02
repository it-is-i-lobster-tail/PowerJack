//
//  PowerJackPlanner.swift
//  PowerJack
//
//  Writes PowerJack weeks into SwiftData: reads the program's logs into `PowerJackEngine` and
//  applies the plan it returns. Loads are stored in tenths of a pound.
//

import Foundation
import OSLog

enum PowerJackPlanner: WeekPlanner {
    /// "Now" for the engine's day windows, such as R2.5's 14 days. Nil is the clock; tests set it to
    /// replay programs on a simulated calendar.
    @TaskLocal static var now: Date?

    /// Week 1 is copied from the template with 2 sets each. The engine replaces its sets.
    static func setUpFirstWeek(_ week: ProgramWeek, in program: Program) {
        apply(firstPlan(for: week, in: program), to: week)
    }

    /// The engine's plan for a program's week 1, from the exercises copied into it.
    static func firstPlan(for week: ProgramWeek, in program: Program) -> PowerJackWeekPlan {
        let exercises = week.workouts.map { $0.liftExercises.compactMap(\.exercise) }
        return PowerJackEngine.firstWeek(
            exercises.map { $0.map { Self.exercise($0) } },
            warmupsDisabled: week.workouts.map { $0.liftExercises.map(\.warmupsDisabled) },
            context: context(for: program, exercises: exercises.flatMap { $0 }, before: week)
        )
    }

    /// Builds the empty `week` from every week before it.
    static func build(_ week: ProgramWeek, in program: Program) {
        guard let index = buildIndex(of: week, in: program) else { return }
        let closed = Array(program.programWeeks[..<index])
        let source = closed[index - 1]
        guard let plan = nextPlan(after: closed, in: program) else { return }

        copyDays(of: source, into: week)
        apply(plan, to: week)
        Logger.program.info("Built PowerJack week \(index + 1): \(plan.header.type.rawValue), block \(plan.header.blockNumber)")
    }

    /// The engine's plan for the week after `closed`, which are every week of the program before it.
    /// Training already logged in `week`, the one being planned, is left out.
    static func nextPlan(after closed: [ProgramWeek], in program: Program, for week: ProgramWeek? = nil) -> PowerJackWeekPlan? {
        guard let source = closed.last else { return nil }
        let exercises = source.workouts.flatMap { $0.liftExercises.compactMap(\.exercise) }
        return PowerJackEngine.nextWeek(
            after: weekLogs(closed, programWeeks: program.programLengthWeeks),
            context: context(for: program, exercises: exercises, before: week)
        )
    }

    /// Plans `workouts` again as the engine planned their week: week 1 from its own exercises, later weeks
    /// from every week before. Each exercise takes the plan of the same exercise on the same day.
    static func replan(_ workouts: [Workout], of week: ProgramWeek, in program: Program) {
        let weeks = program.programWeeks
        guard let index = weeks.firstIndex(where: { $0 === week }) else { return }
        let source = index == 0 ? week : weeks[index - 1]
        let plan: PowerJackWeekPlan? = index == 0
            ? firstPlan(for: week, in: program)
            : nextPlan(after: Array(weeks[..<index]), in: program, for: week)
        guard let plan else { return }

        for workout in workouts {
            guard
                let dayIndex = source.workouts.firstIndex(where: { $0.order == workout.order }),
                plan.workouts.indices.contains(dayIndex)
            else { continue }
            let sourceWorkout = source.workouts[dayIndex]
            // The plan has an entry for each of the day's exercises that has one.
            let planned = sourceWorkout.liftExercises.filter { $0.exercise != nil }
            let entries = plan.workouts[dayIndex]
            for (workoutExercise, sourceExercise) in workout.slotPairs(with: sourceWorkout)
            where !workoutExercise.keepsHandChanges {
                guard let entryIndex = planned.firstIndex(where: { $0 === sourceExercise }),
                      entries.indices.contains(entryIndex)
                else { continue }
                workoutExercise.clearPlannedProgression()
                write(entries[entryIndex], in: plan.header, to: workoutExercise)
            }
        }
        Logger.program.info("Replanned \(workouts.count) PowerJack workouts of week \(index + 1)")
    }

    // MARK: Writing the plan

    private static func apply(_ plan: PowerJackWeekPlan, to week: ProgramWeek) {
        week.setBlock(kind: plan.header.type == .deload ? .deload : .build, blockWeek: plan.header.blockWeek)
        for (workout, entries) in zip(week.workouts, plan.workouts) {
            for (workoutExercise, entry) in zip(workout.liftExercises, entries) {
                write(entry, in: plan.header, to: workoutExercise)
            }
        }
    }

    private static func write(_ entry: PowerJackEntryPlan, in header: PowerJackWeekPlanHeader, to workoutExercise: WorkoutExercise) {
        let snapped = snappedToOwnedWeights(entry, deload: header.type == .deload, grid: workoutExercise.exercise.flatMap { LoadGrid(exercise: $0) })
        workoutExercise.replacePlannedWarmups(snapped.warmups.map { tenths($0) })
        workoutExercise.replacePlannedWorkingSets(snapped.sets.map { tenths($0) })
        workoutExercise.setProgression(
            // A deload aims at reps left on every set (R6.3).
            rirTarget: header.type == .deload ? PowerJackRules.deloadRIR : entry.target,
            code: entry.reasons.last?.rawValue,
            note: note(for: entry, in: header)
        )
        workoutExercise.setPowerJackPlan(entry)
        if let pain = entry.checkInPain {
            workoutExercise.requireCheckIn(sourcePain: pain)
        }
    }

    /// With only owned weights listed, the planned loads move onto them: working sets to the nearest weight,
    /// and back-off sets, deloads and warm-ups down to one at or under the plan (or the lightest). Warm-ups that
    /// land on the same weight, or on the first working set's, are dropped. Even steps keep the engine's loads.
    static func snappedToOwnedWeights(_ entry: PowerJackEntryPlan, deload: Bool, grid: LoadGrid?) -> PowerJackEntryPlan {
        guard let grid, grid.owned != nil else { return entry }
        func snap(_ pounds: Double?, down: Bool) -> Double? {
            pounds.map { pounds in
                let kilograms = pounds * WeightUnit.kilogramsPerPound
                let load = down ? grid.share(kilograms) : grid.nearest(kilograms)
                return Double(WeightUnit.tenthsPounds(fromKilograms: load)) / 10
            }
        }
        var snapped = entry
        for index in snapped.sets.indices {
            let backOff = entry.topSets > 0 && index >= entry.topSets
            snapped.sets[index].load = snap(entry.sets[index].load, down: deload || backOff)
        }
        let firstLoad = snapped.sets.first?.load
        var warmups: [PowerJackSetPlan] = []
        for warmup in entry.warmups {
            var set = warmup
            set.load = snap(warmup.load, down: true)
            if let load = set.load {
                if let firstLoad, load >= firstLoad { continue }
                if warmups.last?.load == load { continue }
            }
            warmups.append(set)
        }
        snapped.warmups = warmups
        return snapped
    }

    private static func tenths(_ set: PowerJackSetPlan) -> (reps: Int?, weightTenthsPounds: Int?) {
        (set.reps, set.load.map { Int(($0 * 10).rounded()) })
    }

    /// The line under the aim on the exercise screen. The aim itself covers deloads and rep-outs.
    private static func note(for entry: PowerJackEntryPlan, in header: PowerJackWeekPlanHeader) -> String? {
        if header.type == .deload { return "Lighter week: don't add reps." }
        let topSet = entry.topSets > 0 ? "Set 1 is your heavy top set." : nil
        if entry.calibrating, entry.sets.first?.load == nil {
            return [topSet, "Pick weights that leave about 3 reps."].compactMap { $0 }.joined(separator: " ")
        }
        return topSet
    }

    // MARK: Reading the logs

    /// `week`, when given, is the week being planned: what's been logged in it so far isn't history yet.
    static func context(for program: Program, exercises: [Exercise], before week: ProgramWeek? = nil) -> PowerJackContext {
        let byID = Dictionary(exercises.map { (AnyHashable(ObjectIdentifier($0)), $0) }, uniquingKeysWith: { first, _ in first })
        var cache: [AnyHashable: [PowerJackExposure]] = [:]
        return PowerJackContext(
            programWeeks: program.programLengthWeeks,
            focusMuscles: Set(program.templateMuscleFocus),
            now: Self.now ?? .now,
            history: { id in
                if let cached = cache[id] { return cached }
                let exposures = (byID[id]?.workoutExercisesValue ?? [])
                    .filter { week == nil || $0.workoutValue?.programWeekValue !== week }
                    .compactMap { Self.exposure($0) }
                    .sorted { $0.date < $1.date }
                cache[id] = exposures
                return exposures
            }
        )
    }

    static func exercise(_ exercise: Exercise) -> PowerJackExercise {
        let traits = PowerJackExercise.traits(
            catalogID: exercise.catalogID,
            primary: exercise.primaryMuscle,
            fatigue: exercise.fatigueLevel
        )
        return PowerJackExercise(
            id: AnyHashable(ObjectIdentifier(exercise)),
            pattern: traits.0,
            multiJoint: traits.1,
            // A band exercise plans its bands as loads, and never as a main lift.
            repsOnly: exercise.repsOnly && !exercise.usesBands,
            addsToBodyweight: exercise.addsToBodyweight,
            usesBands: exercise.usesBands,
            isBarbell: exercise.equipment == .barbell,
            fatigue: exercise.fatigueLevel,
            primary: exercise.primaryMuscle,
            secondaries: exercise.secondaryMuscles
        )
    }

    private static func exposure(_ workoutExercise: WorkoutExercise) -> PowerJackExposure? {
        guard let entry = entry(workoutExercise), let date = entry.lastCompletedAt else { return nil }
        let week = workoutExercise.workoutValue?.programWeekValue
        let isPowerJack = week?.programValue?.templateType == .powerJack
        return PowerJackExposure(
            date: date,
            entry: entry,
            weekType: isPowerJack ? (week?.weekKind == .deload ? .deload : .build) : nil,
            tag: workoutExercise.powerJackTag
        )
    }

    private static func entry(_ workoutExercise: WorkoutExercise) -> PowerJackEntryLog? {
        guard let exercise = workoutExercise.exercise else { return nil }
        let feedback = workoutExercise.feedback
        // A set added in the session has no planned reps: it's held to the last planned set's (R4.2), of its
        // own part, so a set added after the TOP sets is a BACK set, never held to TOP reps.
        let topSets = workoutExercise.topSets
        var lastPlannedReps: Int?
        return PowerJackEntryLog(
            exercise: Self.exercise(exercise),
            sets: workoutExercise.workingSets.enumerated().map { index, set in
                if index == topSets { lastPlannedReps = nil }
                lastPlannedReps = set.repsPlanned ?? lastPlannedReps
                return PowerJackSetLog(
                    plannedReps: set.repsPlanned ?? lastPlannedReps,
                    plannedLoad: set.progressionPlannedWeightTenthsPounds.map(pounds),
                    reps: set.progressionReps,
                    load: set.progressionWeightTenthsPounds.map(pounds),
                    isComplete: set.status == .complete,
                    isSkipped: set.status == .skipped,
                    completedAt: set.completedAt
                )
            },
            topSets: topSets,
            target: workoutExercise.rirTarget,
            loadTarget: workoutExercise.powerJackLoadTargetValue,
            topLoadTarget: workoutExercise.powerJackTopLoadTargetValue,
            calibrating: workoutExercise.calibrating,
            rir: feedback?.repsInReserve?.rawValue,
            topRIR: workoutExercise.topSetRepsInReserve?.rawValue,
            legacyEffort: feedback?.repsInReserve == nil ? feedback?.levelOfEffort : nil,
            pain: feedback?.levelOfPain,
            warmupsDisabled: workoutExercise.warmupsDisabled,
            role: workoutExercise.powerJackRole.map { PowerJackSlotRole(role: $0, tag: workoutExercise.powerJackTag) },
            unplanned: workoutExercise.powerJackRoleValue == nil
        )
    }

    private static func pounds(_ tenthsPounds: Int) -> Double { Double(tenthsPounds) / 10 }

    /// Each closed week with its block number, block week and target column replayed (R5.1).
    static func weekLogs(_ weeks: [ProgramWeek], programWeeks: Int) -> [PowerJackWeekLog] {
        var logs = weeks.map { week in
            PowerJackWeekLog(
                type: week.weekKind == .deload ? .deload : .build,
                workouts: week.workouts.map { workout in
                    PowerJackWorkoutLog(
                        entries: workout.liftExercises.compactMap { entry($0) },
                        skipped: workout.status == .skipped && workout.completedWorkingSets == 0
                    )
                }
            )
        }
        let replayed = PowerJackCalendar.replay(logs, programWeeks: programWeeks)
        for index in logs.indices {
            (logs[index].blockNumber, logs[index].blockWeek, logs[index].column) = replayed[index]
        }
        return logs
    }
}
