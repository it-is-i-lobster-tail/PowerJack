//
//  WatchSyncStabilityTests.swift
//  PowerJackTests
//
//  The direct link between the iPhone and the watch when messages don't arrive the way they were
//  sent: late, twice, out of order, many at once, or mixed with rows iCloud brings. After every
//  exchange no logged set may be lost on either device, both must agree on every set, and at most
//  one program and one workout may be running.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct WatchSyncStabilityTests {
    private let t0 = Date.now.addingTimeInterval(-3 * 3600)

    // MARK: Snapshots late, twice or out of order

    @Test("A program the iPhone sent before the watch's log, arriving after the answer, keeps the watch's log")
    func staleProgramKeepsWatchLog() throws {
        let (devices, watchSet, watchExercise) = try startedOnWatch()
        // Sent before the watch's log reached the iPhone, say as the workout session's copy, and delivered late.
        let stale = try devices.referee.snapshot(in: devices.phoneContext)
        logOnWatch(devices, watchSet, of: watchExercise, reps: 8, at: t0)
        try devices.sendChanges()
        #expect(watchSet.status == .complete)

        try devices.onWatch { _ in try devices.replica.receive(stale, in: devices.watchContext) }

        #expect(watchSet.status == .complete)
        #expect(watchSet.reps == 8)
        // The iPhone kept it, and its next program agrees.
        #expect(try devices.onPhone(watchSet).reps == 8)
        try devices.sendProgram()
        #expect(watchSet.status == .complete && watchSet.reps == 8)
        try expectAgree(devices)
    }

    @Test("A program from before a set logged on the iPhone, arriving after the newer one, keeps the set logged on the watch")
    func olderProgramAfterNewer() throws {
        let (devices, watchSet, _) = try startedOnWatch()
        let older = try devices.referee.snapshot(in: devices.phoneContext)
        let phoneSet = try devices.onPhone(watchSet)
        logOnPhone(phoneSet, reps: 6, at: t0)
        try devices.phoneContext.save()
        try devices.sendProgram()
        #expect(watchSet.status == .complete)

        try devices.onWatch { _ in try devices.replica.receive(older, in: devices.watchContext) }

        #expect(watchSet.status == .complete)
        #expect(watchSet.reps == 6)
    }

    @Test("A program from an iPhone whose clock went back a day or more is still taken")
    func clockSetBackStillApplies() throws {
        let (devices, watchSet, _) = try startedOnWatch()
        let phoneSet = try devices.onPhone(watchSet)
        logOnPhone(phoneSet, reps: 6, at: t0)
        try devices.phoneContext.save()
        var program = try devices.referee.snapshot(in: devices.phoneContext)
        program.madeAt = program.madeAt?.addingTimeInterval(-2 * 24 * 3600)

        #expect(try devices.onWatch { _ in try devices.replica.receive(program, in: devices.watchContext) })

        #expect(watchSet.status == .complete)
        #expect(watchSet.reps == 6)
    }

    @Test("A program from before Finish Workout, arriving late, leaves the finished day finished on the watch")
    func staleProgramAfterFinish() throws {
        let (devices, _, _) = try startedOnWatch()
        let program = try devices.watchProgram
        let workout = try #require(program.nextWorkout)
        let stale = try devices.referee.snapshot(in: devices.phoneContext)
        devices.onWatch { $0.train(workout, in: program, at: t0) }
        try devices.sendChanges()
        #expect(workout.status == .complete)

        try devices.onWatch { _ in try devices.replica.receive(stale, in: devices.watchContext) }

        let running = try devices.watchContext.fetch(FetchDescriptor<Workout>()).filter { $0.status == .active }
        #expect(workout.status == .complete)
        #expect(running.isEmpty)
        try devices.sendProgram()
        #expect(workout.status == .complete)
    }

    @Test("A set the watch logged while the iPhone removed it comes back on the iPhone with the watch's log")
    func loggedOnWatchRemovedOnPhone() throws {
        let (devices, _, watchExercise) = try startedOnWatch()
        let last = try #require(watchExercise.workingSets.last)
        let setID = try #require(last.syncID)
        let phoneExercise = try #require(try devices.onPhone(last).workoutExerciseValue)
        try #require(phoneExercise.canRemoveSet(type: .working))
        phoneExercise.removeLastSet(type: .working)
        try devices.phoneContext.save()
        logOnWatch(devices, last, of: watchExercise, reps: 8, at: t0)

        try devices.sendChanges()

        let onPhone = try devices.phoneContext.fetch(FetchDescriptor<WorkoutSet>()).contains { $0.syncID == setID }
        let onWatch = try devices.watchContext.fetch(FetchDescriptor<WorkoutSet>()).contains { $0.syncID == setID }
        #expect(onPhone && onWatch)
        #expect(last.status == .complete && last.reps == 8)
        try expectAgree(devices, logged: [last])
    }

    @Test("A day each device planned apart, logged on the watch, leaves one logged row for the set on the watch")
    func dayPlannedApartKeepsOneRow() throws {
        let (devices, watchSet, watchExercise) = try startedOnWatch()
        // The iPhone planned the day's sets itself, so its rows carry their own sync IDs.
        let phoneSet = try devices.onPhone(watchSet)
        phoneSet.syncIDValue = UUID()
        try devices.phoneContext.save()
        logOnWatch(devices, watchSet, of: watchExercise, reps: 8, at: t0, together: false)

        try devices.sendChanges()

        #expect(phoneSet.status == .complete && phoneSet.reps == 8)
        let logged = watchExercise.workingSets.filter { $0.status == .complete }
        #expect(logged.count == 1)
        #expect(logged.first?.syncID == phoneSet.syncID)
        try expectAgree(devices, logged: [phoneSet])
    }

    @Test("A program ended on the iPhone still gives the watch's copy the iPhone's last values")
    func endedProgramReachesWatch() throws {
        let (devices, watchSet, _) = try startedOnWatch()
        let phoneSet = try devices.onPhone(watchSet)
        let phoneProgram = try devices.phoneProgram
        let watchProgram = try devices.watchProgram
        logOnPhone(phoneSet, reps: 6, at: t0)
        phoneProgram.stop()
        phoneProgram.stopAndCascade()
        try devices.phoneContext.save()

        try devices.sendProgram()

        #expect(phoneProgram.status == .stopped)
        #expect(watchProgram.status == .stopped)
        #expect(watchSet.status == .complete && watchSet.reps == 6 && watchSet.weightTenthsPounds == 1000)
    }

    @Test("The same answer arriving again after the watch made another change leaves that change alone")
    func repeatedAnswerAfterNewChange() throws {
        let (devices, watchSet, watchExercise) = try startedOnWatch()
        logOnWatch(devices, watchSet, of: watchExercise, reps: 8, at: t0)
        let answer = try devices.referee.receive(devices.replica.pending, in: devices.phoneContext)
        #expect(try devices.onWatch { _ in try devices.replica.receive(answer, in: devices.watchContext) })

        let second = try #require(watchExercise.workingSets.dropFirst().first)
        logOnWatch(devices, second, of: watchExercise, reps: 7, at: t0.addingTimeInterval(120))
        // The first answer again: it doesn't hold the second set, so the watch keeps its own copy.
        #expect(try !devices.onWatch { _ in try devices.replica.receive(answer, in: devices.watchContext) })
        #expect(second.status == .complete && second.reps == 7)
        #expect(devices.replica.pending.count == 1)

        try devices.sendChanges()
        #expect(devices.replica.pending.isEmpty)
        #expect(try devices.onPhone(second).reps == 7)
        try expectAgree(devices, logged: [watchSet, second])
    }

    @Test("A program applied, then skipped as a repeat, is applied again once the watch records a change")
    func recordForgetsTheLastProgram() throws {
        let (devices, watchSet, watchExercise) = try startedOnWatch()
        let snapshot = try devices.referee.snapshot(in: devices.phoneContext)
        #expect(try devices.sendProgram())

        // The lifter logs on the watch while apart; the change waits, so the old program is refused.
        logOnWatch(devices, watchSet, of: watchExercise, reps: 8, at: t0, together: false)
        #expect(try !devices.onWatch { _ in try devices.replica.receive(snapshot, in: devices.watchContext) })
        #expect(watchSet.status == .complete)

        try devices.sendChanges()
        // Sent again and again, the answer leaves the watch as it is.
        try devices.sendProgram()
        try devices.sendProgram()
        try expectAgree(devices, logged: [watchSet])
    }

    // MARK: Many changes at once

    @Test("A day trained apart, sent at once and then again, lands once and both devices agree")
    func queuedBatchSentTwice() throws {
        let devices = try TwoDevices(weeks: 3)
        try devices.sendProgram()
        let watchProgram = try devices.watchProgram
        let first = try #require(watchProgram.nextWorkout)
        devices.onWatch(together: false) { $0.train(first, in: watchProgram, at: t0) }
        // The next day started and a set logged.
        let second = try #require(watchProgram.nextWorkout)
        let exercise = try #require(second.workoutExercises.first)
        devices.onWatch(together: false) { actions in
            actions.start(second, in: watchProgram, at: t0.addingTimeInterval(7200))
            if exercise.checkInPending { actions.resolveCheckIn(of: exercise, with: .continue) }
        }
        let set = try #require(exercise.nextSet)
        logOnWatch(devices, set, of: exercise, reps: 10, at: t0.addingTimeInterval(7260), together: false)
        let batch = devices.replica.pending
        #expect(batch.count > 5)

        try devices.sendChanges()
        let once = try devices.referee.snapshot(in: devices.phoneContext)
        // The same batch again, as when the answer was lost and the watch sent it once more.
        let again = try devices.referee.receive(batch, in: devices.phoneContext)

        #expect(again.matches(once))
        #expect(try devices.onPhone(set).reps == 10)
        #expect(try devices.onPhone(set).status == .complete)
        let logged = first.workoutExercises.flatMap(\.workoutSets).filter { $0.status == .complete } + [set]
        try expectAgree(devices, logged: logged)
    }

    @Test("A batch sent again after the answer was lost never undoes a fix made on the iPhone in between")
    func resentBatchAfterLostAnswer() throws {
        let (devices, watchSet, watchExercise) = try startedOnWatch()
        logOnWatch(devices, watchSet, of: watchExercise, reps: 8, at: t0)
        let second = try #require(watchExercise.workingSets.dropFirst().first)
        logOnWatch(devices, second, of: watchExercise, reps: 8, at: t0.addingTimeInterval(120))
        // The iPhone applies the batch, but its answer never reaches the watch.
        _ = try devices.referee.receive(devices.replica.pending, in: devices.phoneContext)
        #expect(devices.replica.pending.count == 2)
        let phoneSet = try devices.onPhone(watchSet)
        phoneSet.start()
        logOnPhone(phoneSet, reps: 5, at: t0.addingTimeInterval(300))
        try devices.phoneContext.save()

        try devices.sendChanges()

        #expect(phoneSet.reps == 5)
        #expect(watchSet.reps == 5)
        try expectAgree(devices, logged: [watchSet, second])
    }

    // MARK: Sets on both devices

    @Test("Logged on both, then fixed on the iPhone after the referee ruled: the fix stands on both, through the tidy-up")
    func bothLoggedThenPhoneFixes() throws {
        let (devices, watchSet, watchExercise) = try startedOnWatch()
        let phoneSet = try devices.onPhone(watchSet)
        logOnPhone(phoneSet, reps: 6, at: t0)
        logOnWatch(devices, watchSet, of: watchExercise, reps: 8, at: t0.addingTimeInterval(30))
        try devices.sendChanges()
        #expect(watchSet.reps == 6)

        // The ruling was stamped just after both logs; the fix comes later, so it's the latest receipt.
        phoneSet.start()
        logOnPhone(phoneSet, reps: 9, at: t0.addingTimeInterval(240))
        try devices.phoneContext.save()
        try devices.sendProgram()

        #expect(watchSet.reps == 9)
        try SyncTidyUp.run(in: devices.phoneContext)
        try SyncTidyUp.run(in: devices.watchContext)
        #expect(phoneSet.reps == 9)
        #expect(watchSet.reps == 9)
        try expectAgree(devices, logged: [watchSet])
    }

    @Test("A set reopened on the iPhone reopens on the watch, and the watch's new log reaches the iPhone")
    func reopenedOnPhoneThenLoggedOnWatch() throws {
        let (devices, watchSet, watchExercise) = try startedOnWatch()
        logOnWatch(devices, watchSet, of: watchExercise, reps: 8, at: t0)
        try devices.sendChanges()
        let phoneSet = try devices.onPhone(watchSet)
        phoneSet.start()
        try #require(phoneSet.status == .active)
        try devices.phoneContext.save()

        try devices.sendProgram()
        #expect(watchSet.status == .active)

        logOnWatch(devices, watchSet, of: watchExercise, reps: 11, at: t0.addingTimeInterval(600))
        try devices.sendChanges()
        #expect(phoneSet.status == .complete)
        #expect(phoneSet.reps == 11)
        try expectAgree(devices, logged: [watchSet])
    }

    @Test("Skip Warmups on the watch keeps a warmup the iPhone already logged, on both devices")
    func skipWarmupsKeepsPhoneLoggedWarmup() throws {
        let (devices, _, watchExercise) = try startedOnWatch()
        let watchWarmup = try #require(watchExercise.warmupSets.first)
        let phoneWarmup = try devices.onPhone(watchWarmup)
        logOnPhone(phoneWarmup, reps: 10, at: t0)
        try devices.phoneContext.save()

        devices.onWatch { $0.skipWarmups(of: watchExercise) }
        #expect(watchWarmup.status == .skipped)
        try devices.sendChanges()

        #expect(phoneWarmup.status == .complete)
        #expect(watchWarmup.status == .complete)
        #expect(watchWarmup.reps == 10)
        #expect(watchExercise.warmupSets.dropFirst().allSatisfy { $0.status == .skipped })
        try expectAgree(devices, logged: [watchWarmup])
    }

    @Test("A hold started and finished on the watch logs its time on the iPhone, with no hold left running")
    func holdOnWatch() throws {
        let devices = try TwoDevices()
        let phoneProgram = try devices.phoneProgram
        let plank = Exercise(exerciseName: "Front Plank", exerciseEquipment: .bodyweight, primaryMuscleFocus: .abs, userCreated: true)
        plank.isTimed = true
        devices.phoneContext.insert(plank)
        let phoneWorkout = try #require(phoneProgram.nextWorkout)
        let added = try #require(phoneWorkout.addWorkoutExercise(exercise: plank))
        added.addInitialSets()
        try devices.phoneContext.save()
        try devices.sendProgram()

        let watchProgram = try devices.watchProgram
        let workout = try #require(watchProgram.nextWorkout)
        devices.onWatch { $0.start(workout, in: watchProgram, at: t0) }
        let timed = try #require(workout.workoutExercises.first { $0.isTimed })
        let set = try #require(timed.workingSets.first)
        // The time to hold, dialed in with the Digital Crown: 9 reps of 5 seconds.
        var entry = SetEntry(for: set, unit: .pounds)
        entry.reps = 9
        devices.onWatch { $0.enter(entry, on: set, of: timed) }
        try #require(set.canStartHold)
        devices.onWatch { $0.startHold(on: set, at: t0.addingTimeInterval(60)) }
        try devices.sendChanges()
        let phoneSet = try devices.onPhone(set)
        #expect(phoneSet.holdStartedAt == t0.addingTimeInterval(60))

        devices.onWatch { $0.finishHold(on: set, at: t0.addingTimeInterval(600)) }
        #expect(set.status == .complete)
        try devices.sendChanges()

        #expect(phoneSet.status == .complete)
        #expect(phoneSet.reps == 9)
        #expect(phoneSet.holdStartedAt == nil)
        #expect(set.holdStartedAt == nil)
        try expectAgree(devices, logged: [set])
    }

    // MARK: Exercise edits and whole workouts

    @Test("A set added on the watch while apart and logged there reaches the iPhone with its log")
    func addedSetLoggedApart() throws {
        let (devices, _, watchExercise) = try startedOnWatch()
        let program = try devices.watchProgram
        let id = UUID()
        devices.onWatch(together: false) { $0.edit(.addSet(.working, id: id), of: watchExercise, in: program) }
        var logged: [WorkoutSet] = []
        for (index, set) in watchExercise.workingSets.enumerated() {
            logOnWatch(devices, set, of: watchExercise, reps: 8 + index, at: t0.addingTimeInterval(Double(index) * 120), together: false)
            logged.append(set)
        }
        #expect(logged.last?.syncID == id)

        try devices.sendChanges()

        let phoneAdded = try devices.onPhone(try #require(logged.last))
        #expect(phoneAdded.status == .complete)
        #expect(phoneAdded.reps == 8 + logged.count - 1)
        try expectAgree(devices, logged: logged)
    }

    @Test("Removing a set on the watch that the iPhone already logged brings the set back with its log")
    func removedSetLoggedOnPhoneComesBack() throws {
        let (devices, _, watchExercise) = try startedOnWatch()
        let program = try devices.watchProgram
        let last = try #require(watchExercise.workingSets.last)
        let id = try #require(last.syncID)
        try #require(watchExercise.workingSets.count > WorkoutExercise.minSets)
        let phoneLast = try devices.onPhone(last)
        logOnPhone(phoneLast, reps: 7, at: t0)
        try devices.phoneContext.save()

        devices.onWatch { $0.edit(.removeSet(.working, id: id), of: watchExercise, in: program) }
        #expect(!watchExercise.workingSets.contains { $0.syncID == id })
        try devices.sendChanges()

        #expect(phoneLast.status == .complete)
        let back = try #require(watchExercise.workingSets.first { $0.syncID == id })
        #expect(back.status == .complete)
        #expect(back.reps == 7)
        try expectAgree(devices, logged: [back])
    }

    @Test("Skipping a workout on the watch keeps a set the iPhone logged in it that the watch never saw")
    func watchSkipKeepsUnseenPhoneLog() throws {
        let (devices, watchSet, _) = try startedOnWatch()
        let program = try devices.watchProgram
        let workout = try #require(watchSet.workoutExerciseValue?.workoutValue)
        let phoneSet = try devices.onPhone(watchSet)
        logOnPhone(phoneSet, reps: 6, at: t0)
        try devices.phoneContext.save()

        devices.onWatch { $0.skip(workout, in: program) }
        try devices.sendChanges()

        #expect(phoneSet.status == .complete && phoneSet.reps == 6)
        #expect(watchSet.status == .complete && watchSet.reps == 6)
        #expect(workout.status == .skipped)
        #expect(try devices.phoneProgram.nextWorkout?.syncID == program.nextWorkout?.syncID)
        try expectAgree(devices, logged: [watchSet])
    }

    @Test("Training every day of a week on the watch, syncing after each, plans the next week once and the same on both")
    func throughAWeekBoundary() throws {
        let devices = try TwoDevices(weeks: 2)
        try devices.sendProgram()
        let watchProgram = try devices.watchProgram
        let weekOne = try #require(watchProgram.programWeeks.first)
        var logged: [WorkoutSet] = []
        var day = 0
        while let workout = watchProgram.nextWorkout, workout.programWeekValue === weekOne {
            devices.onWatch { $0.train(workout, in: watchProgram, at: t0.addingTimeInterval(Double(day) * 86_400 - 7 * 86_400)) }
            logged += workout.workoutExercises.flatMap(\.workoutSets).filter { $0.status == .complete }
            try devices.sendChanges()
            // The answer arrives twice, as it does over the message and the context.
            try devices.sendProgram()
            try expectAgree(devices, logged: logged)
            day += 1
        }

        let phoneWeekTwo = try #require(try devices.phoneProgram.programWeeks.dropFirst().first)
        let watchWeekTwo = try #require(try devices.watchProgram.programWeeks.dropFirst().first)
        #expect(!phoneWeekTwo.workouts.isEmpty)
        #expect(watchWeekTwo.workouts.map(\.syncID) == phoneWeekTwo.workouts.map(\.syncID))

        // Week 2 starts on the watch.
        let next = try #require(try devices.watchProgram.nextWorkout)
        #expect(next.programWeekValue === watchWeekTwo)
        let exercise = try #require(next.workoutExercises.first)
        devices.onWatch { actions in
            actions.start(next, in: watchProgram, at: .now.addingTimeInterval(-600))
            if exercise.checkInPending { actions.resolveCheckIn(of: exercise, with: .continue) }
        }
        let set = try #require(exercise.nextSet)
        logOnWatch(devices, set, of: exercise, reps: 8, at: .now.addingTimeInterval(-300))
        try devices.sendChanges()
        try expectAgree(devices, logged: logged + [set])
    }

    // MARK: iCloud mixed with the direct link

    @Test("iCloud bringing the iPhone's own rows while a watch log waits: after the exchange one copy of each row holds the log")
    func iCloudRowsWhileLogWaits() throws {
        let (devices, watchSet, watchExercise) = try startedOnWatch()
        let setID = try #require(watchSet.syncID)
        logOnWatch(devices, watchSet, of: watchExercise, reps: 8, at: t0, together: false)
        // iCloud brings the iPhone's rows, from before the watch's log reached it.
        try ICloud.bring(devices.phoneProgram, into: devices.watchContext, asSnapshotCopies: false)
        devices.replica.forgetApplied()

        try devices.sendChanges()

        let watch = devices.watchContext
        #expect(try watch.fetchCount(FetchDescriptor<Program>()) == 1)
        #expect(try Workout.fromSnapshot(in: watch).isEmpty)
        #expect(try WorkoutSet.fromSnapshot(in: watch).isEmpty)
        let rows = try watch.fetch(FetchDescriptor<WorkoutSet>()).filter { $0.syncID == setID }
        #expect(rows.count == 1)
        #expect(rows.first?.status == .complete && rows.first?.reps == 8)
        try expectAgree(devices)
    }

    @Test("Stale rows iCloud brings are skipped with the program until the watch forgets it, then match the iPhone")
    func iCloudStaleRowsThenForget() throws {
        let (devices, watchSet, _) = try startedOnWatch()
        let setID = try #require(watchSet.syncID)
        // The iPhone logs; the watch already has that program.
        logOnPhone(try devices.onPhone(watchSet), reps: 6, at: t0)
        try devices.phoneContext.save()
        try devices.sendProgram()
        // iCloud then brings a copy of the iPhone's rows made before that log.
        let phone = devices.phoneContext
        let phoneSet = try devices.onPhone(watchSet)
        phoneSet.start()
        let stale = try ICloud.bring(devices.phoneProgram, into: devices.watchContext, asSnapshotCopies: false)
        phoneSet.reps = 6
        phoneSet.weightTenthsPounds = 1000
        phoneSet.workoutExerciseValue?.completeSet(phoneSet, at: t0)
        try phone.save()
        let staleSet = try #require(stale.programWeeks.flatMap(\.workouts).flatMap(\.workoutExercises).flatMap(\.workoutSets).first { $0.syncID == setID })
        #expect(staleSet.status == .active)
        let rows: () throws -> [WorkoutSet] = {
            try devices.watchContext.fetch(FetchDescriptor<WorkoutSet>()).filter { $0.syncID == setID }
        }

        // The iPhone's program is the one already applied, so it's skipped and the stale row stays.
        try devices.sendProgram()
        #expect(try rows().count == 2)

        devices.replica.forgetApplied()
        try devices.sendProgram()

        #expect(try rows().count == 1)
        #expect(try rows().allSatisfy { $0.status == .complete && $0.reps == 6 })
        #expect(try devices.watchContext.fetchCount(FetchDescriptor<Program>()) == 1)
        try expectAgree(devices)
    }

    // MARK: Travel plans and paused workouts

    @Test("A travel workout trained on the watch reaches the iPhone's travel plan and leaves the paused program alone")
    func travelWorkoutOnWatch() throws {
        let devices = try TwoDevices()
        let program = try devices.phoneProgram
        let exercises = try devices.phoneContext.fetch(FetchDescriptor<Exercise>())
        let builder = TravelPlanBuilder(program: program, equipment: .hotel, minutes: 30, daysPerWeek: 2, exercises: exercises)
        let plan = try #require(builder.build())
        let calendar = Calendar.current
        let end = try #require(calendar.date(byAdding: .day, value: 10, to: .now))
        let trip = try #require(program.startTrainingTrip(until: end, skipRestOfWeek: false, plan: plan, equipment: .hotel,
                                                          minutes: 30, at: .now.addingTimeInterval(-600), calendar: calendar))
        let travel = try #require(trip.travelProgram)
        try devices.phoneContext.save()
        try devices.sendProgram()

        let watchPrograms = try devices.watchContext.fetch(FetchDescriptor<Program>())
        let watchTravel = try #require(watchPrograms.training)
        #expect(watchTravel.isTravel && watchTravel.syncID == travel.syncID)
        let workout = try #require(watchTravel.nextWorkout)
        devices.onWatch { $0.train(workout, in: watchTravel, at: .now.addingTimeInterval(-3000)) }
        let logged = workout.workoutExercises.flatMap(\.workoutSets).filter { $0.status == .complete }
        #expect(!logged.isEmpty)
        try devices.sendChanges()

        let phoneTravelWorkout = try #require(travel.programWeeks.flatMap(\.workouts).first { $0.syncID == workout.syncID })
        #expect(phoneTravelWorkout.status == .complete)
        #expect(program.programWeeks.flatMap(\.workouts).allSatisfy { $0.status == .planned })
        #expect(travel.status == .active && program.status == .active)
        try expectAgree(devices, logged: logged)
    }

    @Test("A set logged on the watch ends a pause made on the iPhone, and both count the same paused time")
    func phonePauseEndedByWatchLog() throws {
        let (devices, watchSet, watchExercise) = try startedOnWatch()
        let phoneWorkout = try #require(try devices.onPhone(watchSet).workoutExerciseValue?.workoutValue)
        phoneWorkout.pause(at: t0.addingTimeInterval(60))
        try devices.phoneContext.save()
        try devices.sendProgram()
        let watchWorkout = try #require(watchExercise.workoutValue)
        #expect(watchWorkout.isPaused)

        logOnWatch(devices, watchSet, of: watchExercise, reps: 8, at: t0.addingTimeInterval(600))
        #expect(!watchWorkout.isPaused)
        try devices.sendChanges()

        #expect(!phoneWorkout.isPaused)
        #expect(phoneWorkout.pausedSeconds == 540)
        #expect(watchWorkout.pausedSeconds == phoneWorkout.pausedSeconds)
        // The same answer again changes nothing.
        try devices.sendProgram()
        #expect(watchWorkout.pausedSeconds == 540)
        try expectAgree(devices, logged: [watchSet])
    }

    // MARK: Helpers

    /// A workout started on the watch and on the iPhone, and its first working set on the watch.
    private func startedOnWatch() throws -> (TwoDevices, WorkoutSet, WorkoutExercise) {
        let devices = try TwoDevices()
        try devices.sendProgram()
        let watchProgram = try devices.watchProgram
        let workout = try #require(watchProgram.nextWorkout)
        devices.onWatch { $0.start(workout, in: watchProgram, at: t0.addingTimeInterval(-60)) }
        try devices.sendChanges()
        let workoutExercise = try #require(workout.workoutExercises.first { !$0.checkInPending })
        return (devices, try #require(workoutExercise.workingSets.first), workoutExercise)
    }

    private func logOnWatch(_ devices: TwoDevices, _ workoutSet: WorkoutSet, of workoutExercise: WorkoutExercise, reps: Int, at date: Date, together: Bool = true) {
        var entry = SetEntry(for: workoutSet, unit: .pounds)
        entry.weight = 100
        entry.reps = reps
        devices.onWatch(together: together) { $0.log(entry, on: workoutSet, of: workoutExercise, at: date) }
    }

    private func logOnPhone(_ workoutSet: WorkoutSet, reps: Int, at date: Date) {
        workoutSet.reps = reps
        workoutSet.weightTenthsPounds = 1000
        workoutSet.workoutExerciseValue?.completeSet(workoutSet, at: date)
    }

    /// After an exchange: nothing pending, one watch row for each of the iPhone's sets holding the same
    /// status, weight and reps, every set in `logged` still logged on both, and at most one program
    /// (besides a travel plan) and one workout running on each device.
    private func expectAgree(_ devices: TwoDevices, logged: [WorkoutSet] = [], sourceLocation: SourceLocation = #_sourceLocation) throws {
        #expect(devices.replica.pending.isEmpty, sourceLocation: sourceLocation)
        let phonePrograms = try devices.phoneContext.fetch(FetchDescriptor<Program>()).filter { $0.status == .active }
        let phoneSets = phonePrograms.flatMap(\.programWeeks).flatMap(\.workouts).flatMap(\.workoutExercises).flatMap(\.workoutSets)
        let watchSets = Dictionary(grouping: try devices.watchContext.fetch(FetchDescriptor<WorkoutSet>()).filter { $0.syncID != nil }) { $0.syncID! }
        for phoneSet in phoneSets {
            let id = try #require(phoneSet.syncID, sourceLocation: sourceLocation)
            let rows = watchSets[id] ?? []
            #expect(rows.count == 1, "set \(id) has \(rows.count) rows on the watch", sourceLocation: sourceLocation)
            guard let watchSet = rows.first else { continue }
            #expect(watchSet.status == phoneSet.status, "set \(id) status", sourceLocation: sourceLocation)
            #expect(watchSet.reps == phoneSet.reps, "set \(id) reps", sourceLocation: sourceLocation)
            #expect(watchSet.weightTenthsPounds == phoneSet.weightTenthsPounds, "set \(id) weight", sourceLocation: sourceLocation)
        }
        let phoneByID = Dictionary(phoneSets.compactMap { set in set.syncID.map { ($0, set) } }, uniquingKeysWith: { first, _ in first })
        for set in logged {
            let id = try #require(set.syncID, sourceLocation: sourceLocation)
            #expect(phoneByID[id]?.status == .complete, "set \(id) lost on the iPhone", sourceLocation: sourceLocation)
            #expect(watchSets[id]?.contains { $0.status == .complete } == true, "set \(id) lost on the watch", sourceLocation: sourceLocation)
        }
        for context in [devices.phoneContext, devices.watchContext] {
            let running = try context.fetch(FetchDescriptor<Program>()).filter { $0.status == .active && !$0.isTravel }
            #expect(running.count <= 1, "\(running.count) programs running", sourceLocation: sourceLocation)
            let workouts = try context.fetch(FetchDescriptor<Workout>()).filter { $0.status == .active }
            #expect(workouts.count <= 1, "\(workouts.count) workouts running", sourceLocation: sourceLocation)
        }
    }
}
