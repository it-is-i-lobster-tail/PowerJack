//
//  WatchTrainingSoakTests.swift
//  PowerJackTests
//
//  Long seeded training runs that drive the watch's actions and the iPhone's referee together over
//  many weeks, with the two devices together, apart, or out of step, to find crashes, stuck states
//  and lost sets. Every run is seeded, so a failure names the seed and step that reproduce it.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

/// A small seeded random generator. System randomness would make a failing run impossible to replay.
struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A number in 0..<1.
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }

    mutating func chance(_ probability: Double) -> Bool { unit() < probability }

    mutating func int(_ range: ClosedRange<Int>) -> Int {
        range.lowerBound + Int(next() % UInt64(range.count))
    }

    mutating func pick<T>(_ items: [T]) -> T? {
        items.isEmpty ? nil : items[int(0...(items.count - 1))]
    }
}

/// Something a run found wrong, with what led up to it.
struct SoakFinding: CustomStringConvertible {
    enum Kind: String {
        case pendingLeft = "watch still has pending changes after an exchange"
        case lostLog = "a logged set is no longer logged on the iPhone"
        case lostAfterStale = "a set the watch logged on an out-of-date copy is lost"
        case lostAfterPhoneClosed = "a set the watch logged apart is lost because the iPhone closed it first"
        case duplicateLogged = "the watch keeps a second logged set where the iPhone has its own"
        case staleAfterEnd = "the watch's copy of a finished program keeps values the iPhone replaced"
        case wrongValue = "the iPhone holds weight or reps nobody logged"
        case disagree = "the devices disagree on a set"
        case missingRow = "a set is on one device only"
        case activePrograms = "more than one active program"
        case activeWorkouts = "more than one active workout"
        case noNextWorkout = "an active program has no next workout"
        case slow = "an exchange took over 2 s"
        case stuck = "the program never finished"
        case threw = "an exchange threw"
    }

    var kind: Kind
    var seed: UInt64
    var type: TemplateType
    var step: Int
    var detail: String
    var trail: [String]

    var description: String {
        "\(type.rawValue) seed \(seed) step \(step): \(kind.rawValue). \(detail)\nLast steps:\n" + trail.joined(separator: "\n")
    }
}

/// One seeded run: the watch trains through a program while the iPhone sometimes acts too.
@MainActor
final class TrainingSoak {
    enum Link: String { case together, apart, outOfStep }

    /// A weight and reps that someone logged on a set.
    struct Logged: Hashable, CustomStringConvertible {
        var weight: Int?
        var reps: Int?
        var description: String { "\(weight ?? -1)/\(reps ?? -1)" }
    }

    let seed: UInt64
    let type: TemplateType
    let devices: TwoDevices
    private var rng: SplitMix64
    private var clock: Date
    private var link = Link.together
    private var stale: ProgramSnapshot?
    private var step = 0
    private var trail: [String] = []
    /// Every step's text, kept only while debugging a seed (SOAK_FULL_TRAIL set).
    private var fullTrail: [String] = []
    private let keepsFullTrail = ProcessInfo.processInfo.environment["SOAK_FULL_TRAIL"] != nil
    /// The step each set was last logged at, so a lost set points back to it.
    private var loggedAt: [UUID: Int] = [:]
    /// Where each logged set sat, so a log the iPhone placed in its own row of the same place still counts.
    private var loggedPlace: [UUID: Place] = [:]
    /// Sets the watch logged while it showed an out-of-date copy of the iPhone's program.
    private var loggedOnStale: Set<UUID> = []
    /// Sets the watch logged while apart from the iPhone.
    private var loggedApart: Set<UUID> = []
    /// An out-of-date snapshot was applied and no fresh one has followed yet.
    private var watchOnStaleCopy = false

    /// A set's place in the program: week, day, exercise, kind and order.
    struct Place: Hashable {
        var week: Int
        var day: Int
        var exercise: String?
        var setType: SetType
        var order: Int

        init?(_ workoutSet: WorkoutSet) {
            guard let exercise = workoutSet.workoutExerciseValue, let workout = exercise.workoutValue,
                  let week = workout.programWeekValue else { return nil }
            self.week = week.order
            day = workout.order
            self.exercise = exercise.exercise?.syncKey
            setType = workoutSet.setType
            order = workoutSet.order
        }
    }
    /// Every value logged on each set, by sync ID, on either device.
    private var logged: [UUID: Set<Logged>] = [:]
    private(set) var findings: [SoakFinding] = []
    private(set) var exchanges = 0
    private(set) var slowest: Duration = .zero

    init(type: TemplateType, seed: UInt64, weeks: Int) throws {
        self.type = type
        self.seed = seed
        rng = SplitMix64(seed: seed &* 31 &+ UInt64(type.rawValue.count))
        devices = try TwoDevices(type: type, weeks: weeks)
        // Well in the past, so a run of many weeks never logs in the future.
        clock = Date.now.addingTimeInterval(-200 * 86_400)
        try devices.sendProgram()
    }

    // MARK: Running

    /// Trains until the program ends or `maxSteps` pass, then brings the devices together a last time.
    func run(maxSteps: Int) {
        var lastProgress = (0, 0)
        var quietSteps = 0
        while step < maxSteps, phoneProgram?.status == .active {
            step += 1
            clock.addTimeInterval(Double(rng.int(20...120)))
            changeLink()
            if rng.chance(0.08) { stale = try? devices.referee.snapshot(in: devices.phoneContext) }

            if rng.chance(0.12) { phoneActs() } else { watchActs() }

            switch link {
            case .together:
                exchange()
            case .apart:
                break
            case .outOfStep:
                deliverStale()
            }

            // A run that stops moving forward is stuck.
            let progress = (finishedWorkouts(phoneProgram), loggedSets)
            if progress != lastProgress {
                lastProgress = progress
                quietSteps = 0
            } else {
                quietSteps += 1
                if quietSteps > 250 {
                    note(.stuck, "Nothing moved for 250 steps; link \(link.rawValue)")
                    break
                }
            }
        }
        link = .together
        step += 1
        trail("final exchange")
        exchange()
        exchange()
        if phoneProgram?.status == .active, findings.allSatisfy({ $0.kind != .stuck }) {
            note(.stuck, "Still active after \(maxSteps) steps, \(finishedWorkouts(phoneProgram)) workouts finished")
        }
    }

    /// The link changes now and then: mostly together, sometimes apart for a while, sometimes out of step.
    private func changeLink() {
        guard rng.chance(0.12) else { return }
        let roll = rng.unit()
        let next: Link = roll < 0.6 ? .together : (roll < 0.9 ? .apart : .outOfStep)
        if next != link {
            link = next
            trail("link \(next.rawValue)")
        }
    }

    // MARK: Watch

    private func watchActs() {
        guard let program = try? devices.watchContext.fetch(FetchDescriptor<Program>()).active,
              let workout = program.nextWorkout
        else { return }
        let together = link == .together
        devices.onWatch(together: together) { actions in
            switch workout.status {
            case .planned:
                trail("watch start day \(workout.order)")
                clock.addTimeInterval(Double(rng.int(18...40)) * 3600)
                actions.start(workout, in: program, at: clock)
            case .active:
                act(on: workout, in: program, with: actions)
            default:
                break
            }
        }
        // The watch saves after each action, as its screens do.
        try? devices.watchContext.save()
    }

    private func act(on workout: Workout, in program: Program, with actions: WatchActions) {
        let exercises = workout.workoutExercises
        let open = exercises.filter { !$0.isDone }
        // Usually the exercise the watch shows next, sometimes one the lifter swiped to.
        let exercise = rng.chance(0.85) ? open.first : rng.pick(exercises)
        let roll = rng.unit()

        if open.isEmpty || roll < 0.015 {
            finish(workout, in: program, with: actions)
            return
        }
        if roll < 0.02 {
            trail("watch skip workout")
            actions.skip(workout, in: program)
            return
        }
        if roll < 0.03 {
            trail("watch skip remaining sets")
            actions.skipRemainingSets(of: workout)
            return
        }
        guard let exercise else { return }
        let name = exercise.shownExercise?.exerciseName ?? "?"

        if exercise.checkInPending {
            let decision = rng.pick(ManualCheckInDecision.allCases) ?? .continue
            trail("watch check-in \(decision.rawValue) on \(name)")
            actions.resolveCheckIn(of: exercise, with: decision)
            return
        }
        if exercise.needsFeedback {
            rate(exercise, with: actions)
            return
        }
        if roll < 0.08 {
            edit(exercise, in: workout, program: program, with: actions)
            return
        }
        guard let workoutSet = exercise.nextSet else { return }
        if workoutSet.isWarmup, roll < 0.14 {
            trail("watch skip warmups on \(name)")
            actions.skipWarmups(of: exercise)
            return
        }
        if roll < 0.24 {
            dial(workoutSet, of: exercise, with: actions)
            return
        }
        if exercise.isTimed {
            hold(workoutSet, of: exercise, with: actions)
        } else {
            log(workoutSet, of: exercise, with: actions)
        }
    }

    private func log(_ workoutSet: WorkoutSet, of exercise: WorkoutExercise, with actions: WatchActions) {
        var entry = SetEntry(for: workoutSet, unit: .pounds)
        if entry.reps == nil { entry.reps = rng.int(5...12) }
        if entry.weightTenthsPounds == nil { entry.weight = Double(rng.int(4...40)) * 5 }
        if rng.chance(0.15) {
            // Odd values a lifter might type or dial: tiny, huge, fractional, zero.
            // The crown stops at the heaviest weight a set can log, so nothing past it is dialed here.
            entry.weight = rng.pick([0, 0.5, 2.5, 45.3, 999.9, 1_000])
            entry.reps = rng.pick([0, 1, 3, 30, 99, 100])
        }
        trail("watch log \(describe(entry)) on \(exercise.shownExercise?.exerciseName ?? "?") set \(workoutSet.order)\(workoutSet.isWarmup ? " warmup" : "")")
        actions.log(entry, on: workoutSet, of: exercise, at: clock)
        record(workoutSet)
    }

    /// Turns the Digital Crown many times, each click entering what's dialed, and sometimes logs it.
    private func dial(_ workoutSet: WorkoutSet, of exercise: WorkoutExercise, with actions: WatchActions) {
        var entry = SetEntry(for: workoutSet, unit: .pounds)
        let clicks = rng.int(5...40)
        for _ in 0..<clicks {
            if rng.chance(0.5) {
                // The crown stops at the lightest and heaviest weights a set can take.
                entry.weightSteps = min(entry.maxWeightSteps, max(0, entry.weightSteps + Double(rng.int(-3...3))))
            } else {
                entry.reps = max(1, (entry.reps ?? 8) + rng.int(-2...2))
            }
            actions.enter(entry, on: workoutSet, of: exercise)
        }
        trail("watch dial \(clicks) clicks to \(describe(entry)) on \(exercise.shownExercise?.exerciseName ?? "?") set \(workoutSet.order)")
        if rng.chance(0.5), entry.reps != nil, entry.weightTenthsPounds != nil || exercise.shownExercise?.repsOnly == true {
            trail("watch log dialed")
            actions.log(entry, on: workoutSet, of: exercise, at: clock)
            record(workoutSet)
        }
    }

    /// A timed set: start the hold, then let it run out or stop it early.
    private func hold(_ workoutSet: WorkoutSet, of exercise: WorkoutExercise, with actions: WatchActions) {
        if workoutSet.holdClock == nil {
            if workoutSet.upcomingReps == nil { actions.enter(SetEntry(for: workoutSet, unit: .pounds), on: workoutSet, of: exercise) }
            trail("watch start hold on \(exercise.shownExercise?.exerciseName ?? "?") set \(workoutSet.order)")
            actions.startHold(on: workoutSet, at: clock)
            if workoutSet.holdClock == nil { log(workoutSet, of: exercise, with: actions) }
            return
        }
        guard let clock = workoutSet.holdClock else { return }
        if rng.chance(0.6) {
            trail("watch hold runs out")
            actions.finishHold(on: workoutSet, at: clock.endsAt.addingTimeInterval(1))
            self.clock = max(self.clock, clock.endsAt.addingTimeInterval(1))
        } else {
            let at = clock.startedAt.addingTimeInterval(Double(rng.int(0...60)))
            trail("watch stop hold after \(Int(at.timeIntervalSince(clock.startedAt))) s")
            actions.stopHold(on: workoutSet, of: exercise, at: at)
            self.clock = max(self.clock, at)
        }
        record(workoutSet)
    }

    private func rate(_ exercise: WorkoutExercise, with actions: WatchActions) {
        let pain = rng.chance(0.85) ? LevelOfPain.none : (rng.pick(LevelOfPain.allCases) ?? .none)
        let feedback = exercise.templateType?.ratesRepsInReserve == true
            ? ExerciseFeedback(repsInReserve: rng.pick(RepsInReserve.allCases) ?? .two, levelOfPain: pain)
            : ExerciseFeedback(levelOfEffort: rng.pick(LevelOfEffort.allCases.filter { $0 != .none }) ?? .challenge, levelOfPain: pain)
        let topSet = exercise.topSetsNeedRating ? rng.pick(RepsInReserve.allCases) : nil
        trail("watch rate \(exercise.shownExercise?.exerciseName ?? "?") pain \(pain.rawValue)")
        actions.rate(exercise, feedback: feedback, topSet: topSet)
    }

    /// The exercise menu: add or remove a set, skip the exercise, or join or leave a superset.
    private func edit(_ exercise: WorkoutExercise, in workout: Workout, program: Program, with actions: WatchActions) {
        let name = exercise.shownExercise?.exerciseName ?? "?"
        let setType = exercise.nextSet?.setType ?? .working
        switch rng.int(0...4) {
        case 0 where !exercise.locked && exercise.canAddSet(type: setType):
            trail("watch add \(setType.rawValue) set to \(name)")
            actions.edit(.addSet(setType, id: UUID()), of: exercise, in: program)
        case 1 where !exercise.locked:
            let sets = exercise.sets(ofType: setType)
            guard sets.count > 1, exercise.canRemoveSet(type: setType), let id = sets.last?.syncID else { return }
            trail("watch remove \(setType.rawValue) set from \(name)")
            actions.edit(.removeSet(setType, id: id), of: exercise, in: program)
        case 2 where exercise.status == .active && !exercise.locked && !exercise.allSetsDone():
            trail("watch skip exercise \(name)")
            actions.edit(.skip, of: exercise, in: program)
        case 3 where workout.canEditSupersets && exercise.supersetID == nil && !exercise.isDone:
            guard let target = rng.pick(workout.supersetChoices(for: exercise))?.first, let path = RowPath(target) else { return }
            trail("watch superset \(name) with \(target.shownExercise?.exerciseName ?? "?")")
            actions.edit(.joinSuperset(target: path, id: UUID()), of: exercise, in: program)
        case 4 where exercise.supersetID != nil && !exercise.supersetPartners.isEmpty:
            guard let id = exercise.supersetID else { return }
            trail("watch leave superset \(name)")
            actions.edit(.leaveSuperset(id: id), of: exercise, in: program)
        default:
            break
        }
    }

    /// Finish Workout as the watch runs it: skip what's left, rate each partly logged exercise, then finish.
    private func finish(_ workout: Workout, in program: Program, with actions: WatchActions) {
        trail("watch finish workout day \(workout.order)")
        actions.skipRemainingSets(of: workout)
        for exercise in workout.workoutExercises where exercise.needsFeedback {
            rate(exercise, with: actions)
        }
        actions.finish(workout, in: program)
    }

    // MARK: iPhone

    /// The lifter picks up the iPhone: logs a set, starts the day, or (only when together) finishes it.
    private func phoneActs() {
        guard let program = phoneProgram, let workout = program.nextWorkout else { return }
        switch workout.status {
        case .planned:
            trail("phone start day \(workout.order)")
            program.prepareToStart(workout, at: clock)
            workout.startAndCascade(at: clock)
        case .active:
            if link == .together && rng.chance(0.1) {
                trail("phone finish workout day \(workout.order)")
                workout.skipRemainingSets()
                for exercise in workout.workoutExercises where exercise.needsFeedback {
                    exercise.answerFeedback(ExerciseFeedback(levelOfEffort: .challenge, levelOfPain: .none), topSet: exercise.topSetsNeedRating ? .two : nil)
                }
                program.finishWorkout(workout)
            } else if let exercise = workout.workoutExercises.first(where: { $0.nextSet != nil && !$0.checkInPending }),
                      let workoutSet = exercise.nextSet {
                let reps = rng.int(3...12)
                let weight = rng.int(20...400) * 5
                trail("phone log \(weight / 10) lb x \(reps) on \(exercise.shownExercise?.exerciseName ?? "?") set \(workoutSet.order)")
                exercise.log(weightTenthsPounds: weight, reps: reps, on: workoutSet, at: clock)
                record(workoutSet, byWatch: false)
            }
        default:
            break
        }
        try? devices.phoneContext.save()
    }

    // MARK: Link

    /// The watch sends what's pending and takes the iPhone's answer, then the invariants are checked.
    private func exchange() {
        let started = ContinuousClock.now
        let applied: Bool
        do {
            applied = try devices.sendChanges()
        } catch {
            note(.threw, "\(error)")
            return
        }
        let took = ContinuousClock.now - started
        exchanges += 1
        slowest = max(slowest, took)
        if took > .seconds(2) { note(.slow, "Took \(took)") }
        if !applied || !devices.replica.pending.isEmpty {
            note(.pendingLeft, "\(devices.replica.pending.count) left, applied \(applied)")
            return
        }
        watchOnStaleCopy = false
        check()
    }

    /// An old copy of the iPhone's program arrives late, as WatchConnectivity can deliver one.
    private func deliverStale() {
        guard let stale, rng.chance(0.3) else { return }
        trail("stale snapshot delivered")
        if (try? devices.onWatch({ _ in try devices.replica.receive(stale, in: devices.watchContext) })) == true {
            watchOnStaleCopy = true
        }
    }

    // MARK: Invariants

    private func check() {
        let phonePrograms = (try? devices.phoneContext.fetch(FetchDescriptor<Program>())) ?? []
        let watchPrograms = (try? devices.watchContext.fetch(FetchDescriptor<Program>())) ?? []
        for (device, programs) in [("iPhone", phonePrograms), ("watch", watchPrograms)] {
            let active = programs.filter { $0.status == .active && !$0.isTravel }
            if active.count > 1 { note(.activePrograms, "\(device) has \(active.count)") }
            for program in active {
                let running = program.programWeeks.flatMap(\.workouts).filter { $0.status == .active }
                if running.count > 1 { note(.activeWorkouts, "\(device) has \(running.count)") }
                if program.nextWorkout == nil { note(.noNextWorkout, "on the \(device)") }
            }
        }

        let phoneSets = sets(of: phonePrograms.first { $0.status != .stopped && !$0.isTravel && !$0.isFromSnapshot })
        let watchSets = sets(of: watchPrograms.first { $0.syncID == phonePrograms.first?.syncID })

        let phoneByPlace = byPlace(phoneSets)
        let ended = phonePrograms.first { !$0.isTravel }?.status != .active

        for (id, values) in logged {
            let phoneSet = phoneSets[id] ?? loggedPlace[id].flatMap { phoneByPlace[$0] }
            guard let phoneSet, phoneSet.status == .complete else {
                let kind: SoakFinding.Kind = loggedOnStale.contains(id) ? .lostAfterStale
                    : (loggedApart.contains(id) && phoneSet?.status == .skipped ? .lostAfterPhoneClosed : .lostLog)
                note(kind,
                     "Set \(id.uuidString.prefix(8)) logged at step \(loggedAt[id] ?? -1) as \(values) is not logged on the iPhone: \(place(phoneSet)). Watch: \(place(watchSets[id]))")
                continue
            }
            // A log placed in the iPhone's own row of the same place can't be matched to one value.
            guard phoneSet.syncID == id else { continue }
            if !values.contains(Logged(weight: phoneSet.weightTenthsPounds, reps: phoneSet.reps))
                && !values.contains(Logged(weight: nil, reps: phoneSet.reps)) {
                note(.wrongValue, "Set \(id.uuidString.prefix(8)): iPhone \(place(phoneSet)), logged \(values)")
            }
        }

        for (id, phoneSet) in phoneSets {
            guard let watchSet = watchSets[id] else {
                note(.missingRow, "Set \(id.uuidString.prefix(8)) is on the iPhone only: \(place(phoneSet)). Watch in its place: \(place(Place(phoneSet).flatMap { byPlace(watchSets)[$0] }))")
                continue
            }
            if phoneSet.status != watchSet.status || phoneSet.reps != watchSet.reps || phoneSet.weightTenthsPounds != watchSet.weightTenthsPounds {
                note(ended ? .staleAfterEnd : .disagree, "Set \(id.uuidString.prefix(8)): iPhone \(place(phoneSet)); watch \(place(watchSet)); logged \(logged[id].map { "\($0)" } ?? "never"); watch rows with this ID: \(rows(id, in: devices.watchContext)), iPhone rows: \(rows(id, in: devices.phoneContext))")
            }
        }
        for (id, watchSet) in watchSets where phoneSets[id] == nil {
            let other = Place(watchSet).flatMap { phoneByPlace[$0] }
            let kind: SoakFinding.Kind = watchSet.status == .complete && other?.status == .complete ? .duplicateLogged : .missingRow
            note(kind, "Set \(id.uuidString.prefix(8)) is on the watch only: \(place(watchSet)). iPhone in its place: \(place(other))")
        }
    }

    private func byPlace(_ sets: [UUID: WorkoutSet]) -> [Place: WorkoutSet] {
        var byPlace: [Place: WorkoutSet] = [:]
        for workoutSet in sets.values {
            if let place = Place(workoutSet) { byPlace[place] = workoutSet }
        }
        return byPlace
    }

    // MARK: Helpers

    private var phoneProgram: Program? {
        (try? devices.phoneContext.fetch(FetchDescriptor<Program>()))?.first { $0.syncID != nil && !$0.isTravel }
    }

    private var loggedSets: Int { logged.count }

    private func finishedWorkouts(_ program: Program?) -> Int { program?.workoutsFinished ?? 0 }

    private func sets(of program: Program?) -> [UUID: WorkoutSet] {
        var byID: [UUID: WorkoutSet] = [:]
        for workoutSet in (program?.programWeeks ?? []).flatMap(\.workouts).flatMap(\.workoutExercises).flatMap(\.workoutSets) {
            if let id = workoutSet.syncID { byID[id] = workoutSet }
        }
        return byID
    }

    /// Where a set sits, so a finding says which one went wrong.
    private func place(_ workoutSet: WorkoutSet?) -> String {
        guard let workoutSet else { return "none" }
        let exercise = workoutSet.workoutExerciseValue
        let workout = exercise?.workoutValue
        let week = workout?.programWeekValue
        return "\(exercise?.shownExercise?.exerciseName ?? "?") \(workoutSet.setType.rawValue) #\(workoutSet.order) "
            + "[\(workoutSet.status.rawValue) \(workoutSet.weightTenthsPounds ?? -1)/\(workoutSet.reps ?? -1)] "
            + "week \(week?.order ?? -1) day \(workout?.order ?? -1) [\(workout?.status.rawValue ?? "?")]"
    }

    private func rows(_ id: UUID, in context: ModelContext) -> String {
        let rows = ((try? context.fetch(FetchDescriptor<WorkoutSet>())) ?? []).filter { $0.syncID == id }
        return rows.map { "\($0.status.rawValue) \($0.weightTenthsPounds ?? -1)/\($0.reps ?? -1)\($0.isFromSnapshot ? " copy" : "")" }.joined(separator: ", ")
    }

    private func record(_ workoutSet: WorkoutSet, byWatch: Bool = true) {
        guard workoutSet.status == .complete, let id = workoutSet.syncID else { return }
        loggedPlace[id] = Place(workoutSet)
        if byWatch && watchOnStaleCopy { loggedOnStale.insert(id) }
        if byWatch && link != .together { loggedApart.insert(id) }
        loggedAt[id] = step
        logged[id, default: []].insert(Logged(weight: workoutSet.weightTenthsPounds, reps: workoutSet.reps))
    }

    private func describe(_ entry: SetEntry) -> String {
        "\(entry.weight.map { "\($0)" } ?? "-") lb x \(entry.reps.map(String.init) ?? "-")"
    }

    private func trail(_ text: String) {
        trail.append("  \(step): \(text)")
        if keepsFullTrail { fullTrail.append("  \(step): \(text)") }
        if trail.count > 14 { trail.removeFirst() }
    }

    /// Keeps the first finding of each kind, so one fault doesn't bury the rest.
    private func note(_ kind: SoakFinding.Kind, _ detail: String) {
        guard !findings.contains(where: { $0.kind == kind }) else { return }
        findings.append(SoakFinding(kind: kind, seed: seed, type: type, step: step, detail: detail, trail: keepsFullTrail ? fullTrail : trail))
    }
}

@MainActor
@Suite(.serialized)
struct WatchTrainingSoakTests {
    struct Run: CustomTestStringConvertible, Sendable {
        var type: TemplateType
        var seed: UInt64
        var weeks: Int
        var testDescription: String { "\(type.rawValue) seed \(seed), \(weeks) weeks" }
    }

    static let runs: [Run] = [
        Run(type: .hypertrophy, seed: 1, weeks: 4),
        Run(type: .hypertrophy, seed: 2, weeks: 6),
        Run(type: .strength, seed: 3, weeks: 4),
        Run(type: .strength, seed: 4, weeks: 6),
        Run(type: .powerJack, seed: 5, weeks: 4),
        Run(type: .powerJack, seed: 6, weeks: 5),
    ]

    /// Faults the soak finds that are known bugs in the app, each with why it happens. They stay
    /// recorded as known issues until the app is fixed, so the soak still fails on anything new.
    static let knownBugs: [SoakFinding.Kind: String] = [
        .duplicateLogged: "Apart, each device plans rows with its own sync IDs (a new week, or LiftPlanner.prepareToStart replacing a day's sets), and ProgramSnapshot keeps the watch's logged rows beside the iPhone's",
        .lostAfterPhoneClosed: "PhoneReferee only reopens a skipped set when the exercise is unlocked, so a log the watch made apart is dropped once the iPhone finished that workout",
        .staleAfterEnd: "Once the program ends the iPhone sends no program, so the watch's copy never takes the referee's last values",
    ]

    @Test("Seeded weeks of training on the watch and the iPhone keep both devices whole", arguments: runs)
    func soak(_ run: Run) throws {
        let soak = try TrainingSoak(type: run.type, seed: run.seed, weeks: run.weeks)
        let started = ContinuousClock.now
        soak.run(maxSteps: 2_500)
        print("Soak \(run.testDescription): \(soak.exchanges) exchanges, slowest \(soak.slowest), took \(ContinuousClock.now - started)")
        for finding in soak.findings {
            if let why = Self.knownBugs[finding.kind] {
                withKnownIssue(Comment(rawValue: why)) { Issue.record("\(finding)") }
            } else {
                Issue.record("\(finding)")
            }
        }
    }
}
