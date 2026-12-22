import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct AdaptiveWatchTests {
    private let phone = PowerJackSeed.makeInMemoryContainer()
    private let watch = PowerJackSeed.makeInMemoryContainer()
    private let date = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded(.down) - 3600)

    enum Start: CaseIterable { case phone, watchYes, watchNo }

    @Test("A Watch start without a decision keeps both the normal plan and the phone setting")
    func legacyWatch() throws {
        let suite = "AdaptiveWatchTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let (_, program) = try programs()
        program.assignSyncIDs()
        let workout = try #require(program.nextWorkout)
        let normal = loads(workout)
        let path = try #require(RowPath(workout))
        let change = WatchChange(id: 1, install: UUID(), date: date, together: false, row: path, action: .startWorkout)
        #expect(change.apply(to: program, in: phone.mainContext, defaults: defaults))
        #expect(Program.reviewsBreaks(defaults: defaults))
        #expect(workout.liftExercises.allSatisfy { $0.returnForecast == nil })
        #expect(loads(workout) == normal)
    }

    @Test("A new PowerJack program uses the previous program's history on both devices", arguments: Start.allCases)
    func mixedReturn(start: Start) throws {
        try WeightUnit.$pinned.withValue(.pounds) {
            try StrengthLoadSteps.$pinned.withValue([.barbell: 5, .dumbbell: 2.5]) {
                try OwnedLoads.$pinned.withValue([:]) {
                    try replay(start)
                }
            }
        }
    }

    private func replay(_ start: Start) throws {
        let suite = "AdaptiveWatchTests.\(UUID().uuidString)"
        let phoneDefaults = try #require(UserDefaults(suiteName: suite + ".phone"))
        let watchDefaults = try #require(UserDefaults(suiteName: suite + ".watch"))
        defer {
            phoneDefaults.removePersistentDomain(forName: suite + ".phone")
            watchDefaults.removePersistentDomain(forName: suite + ".watch")
        }
        let referee = PhoneReferee(defaults: phoneDefaults)
        let replica = WatchReplica(defaults: watchDefaults)
        let (prior, program) = try programs()
        let records = prior.syncState
        let day = try #require(program.nextWorkout)
        let normal = loads(day)
        let prompt = try #require(program.returnPrompt(for: day, at: date, defaults: phoneDefaults))
        try #require(day.liftExercises.map(\.liftKind) == [.strength, .focus, .other])
        #expect(day.liftExercises.first?.liftMaxPounds == 240)

        // Send the running program across the wire. The previous program stays on the phone.
        let data = try SyncPayload.encode(referee.snapshot(in: phone.mainContext))
        let snapshot = try SyncPayload.decode(ProgramSnapshot.self, from: data)
        _ = try replica.receive(snapshot, in: watch.mainContext)
        let received = try watch.mainContext.fetch(FetchDescriptor<Program>())
        #expect(received.count == 1)
        let remote = try #require(received.active)
        let cache = try #require(AdaptiveHistory.cached(for: remote.syncID, defaults: watchDefaults))
        #expect(cache == snapshot.adaptiveHistory)
        #expect(cache.performances.count == 3)
        #expect(AdaptiveHistory.cached(for: prior.syncID, defaults: watchDefaults) == nil)
        let copy = try #require(remote.nextWorkout)
        // Exercise both entry points after the transient copy is lost, independent
        // of how long this version of SwiftData retains a fetched model.
        remote.watchHistory = nil
        #expect(remote.returnPrompt(for: copy, at: date, defaults: watchDefaults) == prompt)
        #expect(remote.watchHistory == cache)
        remote.watchHistory = nil
        if start == .phone {
            program.prepareToStart(day, at: date, adjustForBreak: true, defaults: phoneDefaults)
            day.startAndCascade(at: date)
            _ = try replica.receive(referee.snapshot(in: phone.mainContext), in: watch.mainContext)
        } else {
            let accept = start == .watchYes
            let actions = WatchActions(replica: replica, together: false)
            actions.start(copy, in: remote, at: date, adjustForBreak: accept)
            #expect(remote.watchHistory == cache)
            #expect(Program.reviewsBreaks(defaults: watchDefaults) == accept)
            #expect(Program.reviewsBreaks(defaults: phoneDefaults))
            #expect(replica.pending.first?.adjustForBreak == accept)
            let volumes = copy.liftExercises.map(\.originalWorkingVolumeValue)
            let forecasts = copy.liftExercises.map(\.returnForecast)
            #expect(volumes == copy.liftExercises.map { Optional($0.prescribedVolume) })
            try trainOffline(copy, in: remote, actions: actions)

            // A watch relaunch reloads the queue, including the original Start answer.
            let relaunched = WatchReplica(defaults: watchDefaults)
            let changes = relaunched.pending
            #expect(changes == replica.pending)
            let answer = try referee.receive(changes, in: phone.mainContext)
            #expect(Program.reviewsBreaks(defaults: phoneDefaults) == accept)
            #expect(day.liftExercises.map(\.originalWorkingVolumeValue) == volumes)
            #expect(day.liftExercises.map(\.returnForecast) == forecasts)
            #expect(day.liftExercises.map(\.completedWorkingSets) == [3, 3, 2])
            #expect(day.liftExercises.allSatisfy { $0.feedback?.repsInReserve == .two })
            #expect(loads(day) == loads(copy))
            let duplicate = try referee.receive(changes, in: phone.mainContext)
            #expect(duplicate.matches(answer))
            _ = try relaunched.receive(duplicate, in: watch.mainContext)
            #expect(relaunched.pending.isEmpty)
            #expect(Program.reviewsBreaks(defaults: watchDefaults) == accept)
            let next = try #require(program.nextWorkout)
            let later = date.addingTimeInterval(42 * 86_400)
            #expect((program.returnPrompt(for: next, at: later, defaults: phoneDefaults) != nil) == accept)
            if accept {
                let row = try #require(day.liftExercises.last?.exercise)
                let history = AdaptiveHistory(program: program, at: later)
                let nextForecast = try #require(history.forecast(for: row, maxPounds: 60, at: later))
                #expect(nextForecast.observations == 1)
            }
        }
        #expect(day.syncState == copy.syncState)
        #expect(prior.syncState == records)
        for (index, row) in day.liftExercises.enumerated() {
            let first = try #require(row.workingSets.first?.weightTenthsPlannedPounds)
            let ordinary = try #require(normal[index].compactMap { $0 }.first)
            if start == .watchNo {
                #expect(row.returnForecast == nil)
                #expect(first == ordinary)
            } else {
                #expect(row.returnForecast?.at == date)
                #expect(first < ordinary)
            }
        }
    }

    private func loads(_ workout: Workout) -> [[Int?]] {
        workout.liftExercises.map { $0.workingSets.map(\.weightTenthsPlannedPounds) }
    }

    /// The extra barbell row set contributes to completed volume without increasing the starting target.
    private func trainOffline(_ workout: Workout, in program: Program, actions: WatchActions) throws {
        for (index, row) in workout.liftExercises.enumerated() {
            if row.needsLiftMaxConfirmation { actions.confirmMax(of: row, pounds: row.liftMaxPounds) }
            if index == 1 { actions.edit(.addSet(.working, id: UUID()), of: row, in: program) }
            let weight = try #require(row.workingSets.first?.weightTenthsPounds)
            for set in row.workingSets {
                var entry = SetEntry(for: set, unit: .pounds)
                entry.weight = Double(weight) / 10
                entry.reps = index == 0 ? 5 : 8
                actions.log(entry, on: set, of: row, at: date.addingTimeInterval(Double((index + 1) * 600 + set.order * 60)))
            }
            actions.rate(row, feedback: ExerciseFeedback(repsInReserve: .two, levelOfPain: .none), topSet: nil)
        }
        actions.finish(workout, in: program)
    }

    private func programs() throws -> (Program, Program) {
        let template = TemplateProgram(templateName: "Mixed", workoutsPerWeek: 1, templateMuscleFocus: [], templateType: .powerJack)
        let day = template.addTemplateWorkout()
        let lifts: [(String, Equipment, Muscle)] = [
            ("barbell-bench-press", .barbell, .chest), ("barbell-row", .barbell, .back), ("dumbbell-curl", .dumbbell, .biceps)
        ]
        for (id, equipment, muscle) in lifts {
            let exercise = Exercise(exerciseName: id, exerciseEquipment: equipment, primaryMuscleFocus: muscle)
            exercise.catalogID = id
            day.addTemplateExercise(exercise: exercise)
        }
        let context = phone.mainContext
        context.insert(template)
        let prior = Program(programLengthWeeks: 1, templateProgram: template)
        try context.insertAndSave(prior)
        prior.start()
        let old = try #require(prior.nextWorkout)
        let last = date.addingTimeInterval(-42 * 86_400)
        old.startAndCascade(at: last.addingTimeInterval(-3600))
        for (index, row) in old.liftExercises.enumerated() {
            for set in row.workingSets {
                set.weightTenthsPounds = [2000, 1500, 500][index]
                set.reps = index == 0 ? 5 : 8
                row.completeSet(set, at: last)
            }
            row.addFeedback(feedback: ExerciseFeedback(repsInReserve: .one, levelOfPain: .none))
        }
        prior.finishWorkout(old)
        try context.save()
        let current = Program(programLengthWeeks: 3, templateProgram: template)
        try context.insertAndSave(current)
        current.start()
        let workout = try #require(current.nextWorkout)
        try #require(workout.liftExercises.count == 3)
        workout.liftExercises[1].replacePlannedWorkingSets([(8, 1400), (9, 1350)])
        workout.liftExercises[2].replacePlannedWorkingSets([(8, 500), (10, 475)])
        return (prior, current)
    }
}
