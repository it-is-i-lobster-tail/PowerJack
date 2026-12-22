//
//  ProgressionPlanner.swift
//  PowerJack
//
//  Builds a program week from the week before it, using its template type's progression rules.
//

import Foundation
import OSLog

enum ProgressionPlanner {
    /// Fills an empty `week` by copying the previous week's structure and progressing every exercise.
    static func build(_ week: ProgramWeek, in program: Program) {
        guard let weekIndex = buildIndex(of: week, in: program) else { return }
        let sourceWeek = program.programWeeks[weekIndex - 1]
        let credits = muscleSetCredits(in: sourceWeek)

        let weeks = Array(program.programWeeks[..<weekIndex])
        let focus = Set(program.templateMuscleFocus)
        copyDays(of: sourceWeek, into: week) { workoutExercise, sourceExercise, sourceWorkout in
            plan(workoutExercise, from: sourceExercise, in: sourceWorkout, weeks: weeks, focusMuscles: focus, credits: credits, program: program)
        }
        AdaptiveReview.reviewMisses(in: week.workouts, program: program)
        Logger.program.info("Built ProgramWeek \(weekIndex + 1) from week \(weekIndex)")
    }

    /// Week 1 is copied from the template, so its lifts start from weights suggested from their history.
    static func setUpFirstWeek(_ week: ProgramWeek, in program: Program) {
        for workout in week.workouts {
            for workoutExercise in workout.liftExercises {
                workoutExercise.suggestStartingWeights()
            }
        }
    }

    /// Week 1 is copied from the template, so there's no week before it to progress from.
    static func canReplan(_ week: ProgramWeek, in program: Program) -> Bool {
        week.order > 0
    }

    /// Plans each of `workouts` again from the same day of the week before, as `build` would now.
    /// Exercises that day didn't have keep their sets.
    static func replan(_ workouts: [Workout], of week: ProgramWeek, in program: Program) {
        let weeks = program.programWeeks
        guard let weekIndex = weeks.firstIndex(where: { $0 === week }), weekIndex > 0 else {
            Logger.program.warning("Can only replan a ProgramWeek that follows another week.")
            return
        }
        let sourceWeek = weeks[weekIndex - 1]
        let credits = muscleSetCredits(in: sourceWeek)
        // These rules don't use blocks, so a week the Build engine wrote drops its block.
        week.clearBlock()

        let earlierWeeks = Array(weeks[..<weekIndex])
        let focus = Set(program.templateMuscleFocus)
        for workout in workouts {
            guard let sourceWorkout = sourceWeek.workouts.first(where: { $0.homeOrder == workout.homeOrder }) else { continue }
            for (workoutExercise, sourceExercise) in workout.slotPairs(with: sourceWorkout)
            where !workoutExercise.keepsHandChanges {
                workoutExercise.clearPlannedProgression()
                plan(workoutExercise, from: sourceExercise, in: sourceWorkout, weeks: earlierWeeks, focusMuscles: focus, credits: credits, program: program)
            }
        }
        AdaptiveReview.reviewMisses(in: workouts, program: program)
        Logger.program.info("Replanned \(workouts.count) workouts of ProgramWeek \(weekIndex + 1)")
    }

    /// Writes the planned sets of `workoutExercise` from `sourceExercise`, the same slot in the last of `weeks`.
    /// `weeks` are the weeks it progresses from, oldest first; `focusMuscles` add sets after one clean week.
    static func plan(
        _ workoutExercise: WorkoutExercise,
        from sourceExercise: WorkoutExercise,
        in sourceWorkout: Workout,
        weeks: [ProgramWeek],
        focusMuscles: Set<Muscle>,
        credits: [Muscle: Double],
        program: Program
    ) {
        guard let exercise = sourceExercise.exercise else { return }
        let weekIndex = weeks.count
        let rules = program.templateType.progressionRules
        // The slot in each week so far, newest first, back to the last week it held a different exercise.
        var slots: [(exercise: WorkoutExercise, week: Int)] = [(sourceExercise, weekIndex - 1)]
        for index in stride(from: weekIndex - 2, through: 0, by: -1) {
            guard let match = matchingExercise(for: sourceExercise, in: sourceWorkout, week: weeks[index]) else { break }
            slots.append((match, index))
        }
        func input(at position: Int, carry: Int) -> ProgressionInput {
            let slot = slots[position]
            let previous = slots.indices.contains(position + 1) ? slots[position + 1] : nil
            return ProgressionInput(
                current: history(slot.exercise, programWeek: slot.week + 1),
                previous: previous.map { history($0.exercise, programWeek: $0.week + 1) },
                exercise: info(exercise),
                focusMuscles: focusMuscles,
                currentWeekMuscleSetCredits: position == 0 ? credits : muscleSetCredits(in: weeks[slot.week]),
                repCarryHalves: carry
            )
        }
        // A bodyweight exercise banks half reps from week to week, so its earlier weeks are replayed to find them.
        var carry = 0
        if exercise.repsOnly {
            for position in slots.indices.dropFirst().reversed() {
                carry = rules(input(at: position, carry: carry)).repCarryHalves
            }
        }
        let prescription = rules(input(at: 0, carry: carry))

        // Warmups repeat what was logged last week, including how many. They never progress.
        let sourceWarmups = sourceExercise.warmupSets
        let warmupCount = sourceWarmups.isEmpty ? WorkoutExercise.initialWarmupSets : sourceWarmups.count
        workoutExercise.replacePlannedWarmups((0..<warmupCount).map { index in
            let warmup = sourceWarmups.indices.contains(index) ? sourceWarmups[index] : nil
            return (
                reps: warmup.flatMap { $0.progressionReps ?? $0.repsPlanned },
                weightTenthsPounds: warmup.flatMap { $0.progressionWeightTenthsPounds ?? $0.progressionPlannedWeightTenthsPounds }
            )
        })
        workoutExercise.replacePlannedWorkingSets(prescription.sets.prefix(WorkoutExercise.maxSets).map {
            (reps: $0.plannedReps, weightTenthsPounds: $0.plannedWeightTenthsPounds)
        })
        let checkInPain = prescription.checkInSourcePain ?? unresolvedCheckInPain(
            for: sourceExercise,
            in: sourceWorkout,
            earlierWeeks: weeks[..<(weekIndex - 1)].reversed()
        )
        if let sourcePain = checkInPain {
            workoutExercise.requireCheckIn(sourcePain: sourcePain)
        }
    }

    /// Completed working set credits per muscle for one week (primary 1, secondary 0.5).
    static func muscleSetCredits(in week: ProgramWeek) -> [Muscle: Double] {
        var credits: [Muscle: Double] = [:]
        for workout in week.workouts {
            for workoutExercise in workout.liftExercises {
                let completed = Double(workoutExercise.completedWorkingSets)
                guard completed > 0, let exercise = workoutExercise.exercise else { continue }
                let perSet = ProgressionEngine.setCredits(
                    primary: exercise.primaryMuscle,
                    secondary: exercise.secondaryMuscles
                )
                for (muscle, credit) in perSet {
                    credits[muscle, default: 0] += credit * completed
                }
            }
        }
        return credits
    }

    /// Only working sets count toward progression.
    static func history(_ workoutExercise: WorkoutExercise, programWeek: Int) -> ProgressionHistory {
        ProgressionHistory(
            programWeek: programWeek,
            status: workoutExercise.status,
            pain: workoutExercise.feedback?.levelOfPain,
            effort: workoutExercise.feedback?.levelOfEffort,
            checkIn: workoutExercise.checkIn,
            checkInSourcePain: workoutExercise.checkInSourcePain,
            sets: workoutExercise.workingSets.map {
                ProgressionSet(
                    plannedReps: $0.repsPlanned,
                    plannedWeightTenthsPounds: $0.progressionPlannedWeightTenthsPounds,
                    actualReps: $0.progressionReps,
                    actualWeightTenthsPounds: $0.progressionWeightTenthsPounds,
                    status: $0.status
                )
            }
        )
    }

    static func info(_ exercise: Exercise) -> ProgressionExerciseInfo {
        ProgressionExerciseInfo(
            minReps: exercise.repRange.lowerBound,
            maxReps: exercise.repRange.upperBound,
            primaryMuscle: exercise.primaryMuscle,
            secondaryMuscles: exercise.secondaryMuscles,
            // A band exercise plans its bands as loads (see `BandList.rung`).
            repsOnly: exercise.repsOnly && !exercise.usesBands,
            addsToBodyweight: exercise.addsToBodyweight,
            loadGrid: LoadGrid(exercise: exercise)
        )
    }

    /// Severe pain from the last time this exercise was completed, when every run since was skipped.
    /// Skipping a workout must not erase a check-in.
    static func unresolvedCheckInPain(
        for sourceExercise: WorkoutExercise,
        in sourceWorkout: Workout,
        earlierWeeks: some Sequence<ProgramWeek>
    ) -> LevelOfPain? {
        var candidate = sourceExercise
        var olderWeeks = earlierWeeks.makeIterator()
        while candidate.status != .complete {
            guard
                let week = olderWeeks.next(),
                let older = matchingExercise(for: sourceExercise, in: sourceWorkout, week: week)
            else {
                return nil
            }
            candidate = older
        }
        guard
            candidate !== sourceExercise,
            let pain = candidate.feedback?.levelOfPain,
            pain.rawValue >= LevelOfPain.severe.rawValue
        else {
            return nil
        }
        return pain
    }

    /// The same exercise at the same workout and exercise position in an earlier week.
    private static func matchingExercise(
        for workoutExercise: WorkoutExercise,
        in workout: Workout,
        week: ProgramWeek
    ) -> WorkoutExercise? {
        guard
            let olderWorkout = week.workouts.first(where: { $0.homeOrder == workout.homeOrder }),
            let olderExercise = olderWorkout.liftExercises.first(where: { $0.order == workoutExercise.order }),
            olderExercise.exercise === workoutExercise.exercise
        else {
            return nil
        }
        return olderExercise
    }
}
