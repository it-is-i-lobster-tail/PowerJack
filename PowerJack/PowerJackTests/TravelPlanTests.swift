//
//  TravelPlanTests.swift
//  PowerJackTests
//
//  Training trips: the mirror list keeps the lifter's lifts or finds stand-ins, Build for Me fits them
//  into short sessions and single days, the paused program hands its workouts to the travel plan, and
//  the trip's end drops what's left of it.
//

import Foundation
import SwiftData
import Testing
@testable import PowerJack

@MainActor
struct TravelPlanTests {
    /// Held by the suite instance so models stay valid for the whole test.
    private let container = PowerJackSeed.makeInMemoryContainer()

    /// The lookups that take no date read the clock, so the trips start today.
    private let calendar = Calendar.current

    /// Today at 10 AM, when the trips start.
    private var dec3: Date { day(3, hour: 10) }
    /// "Day 3" is today, "day 10" a week from now.
    private func day(_ day: Int, hour: Int = 0) -> Date {
        let today = calendar.startOfDay(for: .now)
        return calendar.date(byAdding: DateComponents(day: day - 3, hour: hour), to: today)!
    }

    // MARK: - Mirror list

    @Test("The mirror list keeps lifts the equipment allows and finds stand-ins for the rest")
    func mirrorList() throws {
        let program = try makeProgram()
        let builder = try builder(for: program, equipment: .hotel)
        let mirror = builder.mirrorList(for: builder.request()).compactMap(\.catalogID)

        // Dumbbell and cable lifts stay as they are.
        #expect(mirror.contains("dumbbell-lateral-raise"))
        #expect(mirror.contains("lat-pulldown"))
        // The barbell bench becomes a press for the chest on a dumbbell and bench, the leg press a squat or lunge.
        #expect(!mirror.contains("barbell-bench-press") && !mirror.contains("leg-press"))
        let exercises = try context.fetch(FetchDescriptor<Exercise>())
        let standIns = exercises.filter { mirror.contains($0.catalogID ?? "") }
        #expect(standIns.contains { $0.primaryMuscle == .chest && $0.movementPattern == .horizontalPress && $0.equipment == .dumbbell })
        #expect(standIns.contains { $0.primaryMuscle == .quads && [.squat, .splitSquatLunge].contains($0.movementPattern) })
        #expect(standIns.allSatisfy { builder.request().allows(BuilderExercise($0)) })
    }

    @Test("Regular lifts rank by how often they were done, and a lift with no stand-in drops out")
    func regularsAndDrops() throws {
        let program = try makeProgram()
        // Week 1, then day 1 of week 2: lateral raises done twice, lat pulldowns once.
        try finishNext(in: program)
        try finishNext(in: program)
        try finishNext(in: program)
        let builder = try builder(for: program, equipment: .bodyweight)
        let regulars = builder.regulars.compactMap(\.catalogID)
        #expect(regulars.first == "dumbbell-lateral-raise")

        let mirror = builder.mirrorList(for: builder.request())
        // Bodyweight only has no lateral raise of any kind.
        #expect(!mirror.contains { $0.primaryMuscle == .shoulders && $0.movementPattern == .lateralRaise })
        #expect(mirror.allSatisfy { $0.equipment == .bodyweight || $0.equipment == .loadableBodyweight })
    }

    @Test("Each equipment answer maps onto the builder's equipment filter")
    func equipmentMapping() throws {
        let program = try makeProgram()
        let hotel = try builder(for: program, equipment: .hotel).request()
        #expect(hotel.equipment == [.dumbbell, .bodyweight, .cable] && hotel.setups == [.bench])
        let dumbbells = try builder(for: program, equipment: .dumbbells).request()
        #expect(dumbbells.equipment == [.dumbbell, .bodyweight] && dumbbells.setups.isEmpty)
        let bodyweight = try builder(for: program, equipment: .bodyweight).request()
        #expect(bodyweight.equipment == [.bodyweight] && bodyweight.setups.isEmpty)

        var gym = EquipmentChoice()
        gym.toggle(.machine)
        var full = try builder(for: program, equipment: .fullGym)
        full.gym = gym
        let request = full.request()
        #expect(!request.equipment.contains(.machine) && request.equipment.contains(.barbell) && request.setups == TemplateRequest.allSetups)
        #expect(request.type == .hypertrophy)
    }

    // MARK: - Builder

    @Test("One day a week builds one full-body day; 20 minutes holds 3 exercises, 30 holds 4")
    func shortSessionsAndOneDay() throws {
        let program = try makeProgram()
        let oneDay = try #require(try builder(for: program, equipment: .hotel, minutes: 20, days: 1).build())
        #expect(oneDay.days.count == 1)
        #expect(oneDay.days[0].count == 3)

        let thirty = try #require(try builder(for: program, equipment: .hotel, minutes: 30, days: 3).build())
        #expect(thirty.days.count == 3)
        #expect(thirty.days.allSatisfy { $0.count <= 4 && $0.count >= 3 })

        // A full gym's single 60-minute day trains the full body.
        let full = try #require(try builder(for: program, equipment: .fullGym, minutes: 60, days: 1).build())
        let muscles = Set(full.days[0].map(\.primaryMuscle))
        #expect(full.days[0].count <= 6)
        #expect(muscles.contains(.chest) && muscles.contains(.back) && muscles.contains(.quads))
        #expect(!muscles.isDisjoint(with: [.hamstrings, .glutes]))
    }

    @Test("The builder rules hold for the short sessions, and the request keeps 20 and 30 minutes")
    func rulesAtShortSessions() throws {
        for minutes in [20, 30] {
            let request = TemplateRequest(workoutsPerWeek: 1, equipment: [.dumbbell, .bodyweight, .cable], setups: [.bench], sessionMinutes: minutes)
            #expect(request.sessionMinutes == minutes && request.workoutsPerWeek == 1)
            let builder = PlanBuilder(request: request, exercises: BuilderExercise.catalog)
            let plan = try #require({ if case .plan(let plan) = builder.build() { plan } else { nil } }())
            #expect(plan.days.count == 1)
            #expect((3...TemplateRules.maximumExercises(forMinutes: minutes)).contains(plan.days[0].exerciseIDs.count))
            #expect(TemplateRules.maximumExercises(forMinutes: minutes) == (minutes == 20 ? 3 : 4))
            #expect(builder.rules.violations(plan).isEmpty, "\(builder.rules.violations(plan))")
        }
        // The form's own lengths are unchanged.
        #expect(TemplateRequest(sessionMinutes: 50).sessionMinutes == 45)
    }

    @Test("The plan uses the mirror list first, and Rebuild keeps the lifter's own lifts")
    func preferredAndRebuild() throws {
        let program = try makeProgram()
        let builder = try builder(for: program, equipment: .hotel, minutes: 45, days: 2)
        let plan = try #require(builder.build())
        let used = Set(plan.days.joined().compactMap(\.catalogID))
        #expect(used.contains("dumbbell-lateral-raise") && used.contains("lat-pulldown"))
        #expect(!plan.ownLifts.isEmpty)

        let rebuilt = try #require(builder.build(turn: 1, after: plan))
        let rebuiltIDs = Set(rebuilt.days.joined().map(StrengthLifts.key(for:)))
        #expect(rebuiltIDs.isSuperset(of: plan.ownLifts.subtracting(standInKeys(builder))))
        #expect(rebuilt.days.count == 2)
    }

    // MARK: - Routing

    @Test("A training trip hands the paused program's workouts to the travel plan")
    func routing() throws {
        let program = try makeProgram()
        try finishNext(in: program)
        let paused = try #require(program.ownNextWorkout)
        let weeks = program.programWeeks.count
        let trip = try startTrainingTrip(on: program, until: day(17))
        let travel = try #require(trip.travelProgram)

        #expect(travel.isTravel && travel.status == .active && travel.programLengthWeeks == 2)
        #expect(travel.templateProgram?.hiddenValue == true && travel.templateType == .hypertrophy)
        #expect(travel.workoutsPerWeek == 2)
        let first = try #require(travel.ownNextWorkout)
        #expect(program.nextWorkout === first)
        #expect(program.workoutToStart() === first)
        #expect(program.weekNumber(containing: first) == nil)
        #expect(program.programWeek(containing: first) === travel.programWeeks.first)
        // The paused program keeps its place and its weeks; the list and lookups see only it.
        #expect([program, travel].active === program)
        #expect(try context.fetch(FetchDescriptor<Program>(predicate: Program.ownRows)).allSatisfy { !$0.isTravel })

        // Start and Finish through the paused program go to the travel plan.
        program.prepareToStart(first)
        first.startAndCascade()
        #expect(program.nextWorkout === first)
        try logAll(first)
        program.finishWorkout(first)
        #expect(first.status == .complete)
        let second = try #require(program.nextWorkout)
        #expect(travel.programWeeks[0].workouts.contains { $0 === second })
        #expect(program.ownNextWorkout === paused && paused.status == .planned)
        #expect(program.programWeeks.count == weeks)

        // Skip goes there too, and finishing the week builds the next travel week.
        program.skipWorkout(second)
        #expect(second.status == .skipped)
        #expect(travel.programWeeks[1].workouts.count == 2)
        #expect(program.nextWorkout === travel.programWeeks[1].workouts.first)
    }

    @Test("Starting weights come from the lifter's own history; a stand-in never done starts blank")
    func startingWeights() throws {
        let program = try makeProgram()
        try finishNext(in: program)
        let trip = try startTrainingTrip(on: program, until: day(10), equipment: .fullGym)
        let travel = try #require(trip.travelProgram)
        let rows = travel.programWeeks[0].workouts.flatMap(\.workoutExercises)
        func hasHistory(_ row: WorkoutExercise) -> Bool {
            row.exercise.map { !WorkoutExercise.lastWeights(of: $0, type: .working, excluding: row).isEmpty } ?? false
        }
        // Day 1's lifts were logged at 100 lb.
        #expect(rows.contains(where: hasHistory))
        for row in rows {
            #expect(row.workingSets.allSatisfy { $0.weightTenthsPlannedPounds == (hasHistory(row) ? 1000 : nil) })
        }
    }

    @Test("The trip's end drops unfinished travel workouts, and the paused week picks up")
    func tripEndDropsTravel() throws {
        let program = try makeProgram()
        try finishNext(in: program)
        let paused = try #require(program.ownNextWorkout)
        let trip = try startTrainingTrip(on: program, until: day(10))
        let travel = try #require(trip.travelProgram)
        let first = try #require(program.nextWorkout)
        first.startAndCascade()
        try logAll(first)
        program.finishWorkout(first)

        program.endFinishedTrips(at: day(10, hour: 9))

        #expect(travel.status == .stopped)
        #expect(first.status == .complete)
        let dropped = travel.programWeeks.flatMap(\.workouts).filter { $0 !== first }
        // Dropped, not skipped: they never ran and never will.
        #expect(!dropped.isEmpty && dropped.allSatisfy { [.planned, .stopped].contains($0.status) })
        #expect(program.nextWorkout === paused && program.workoutToStart(at: day(10, hour: 9)) === paused)
        #expect(program.status == .active)
    }

    @Test("A training trip started during a paused workout skips it, and the travel workouts start as usual")
    func trainingTripDuringAWorkout() throws {
        let program = try makeProgram()
        let underway = try #require(program.nextWorkout)
        underway.startAndCascade()
        let logged = try #require(underway.workoutExercises.first?.workoutSets.first)
        logged.reps = 10
        logged.weightTenthsPounds = 1000
        logged.complete()
        underway.pause()

        let trip = try startTrainingTrip(on: program, until: day(10))
        let travel = try #require(trip.travelProgram)

        #expect(underway.status == .skipped && logged.status == .complete && logged.reps == 10)
        let first = try #require(program.workoutToStart(at: dec3))
        #expect(travel.programWeeks.flatMap(\.workouts).contains { $0 === first })
        first.startAndCascade()
        try logAll(first)
        program.finishWorkout(first)
        #expect(underway.status == .skipped && logged.status == .complete)
        #expect(program.ownNextWorkout.map { $0.order == 1 && $0.status == .planned } == true)
    }

    @Test("A travel workout underway when the end day comes carries on, then the plan drops")
    func workoutPastTheEndDay() throws {
        let program = try makeProgram()
        let trip = try startTrainingTrip(on: program, until: day(10))
        let travel = try #require(trip.travelProgram)
        let first = try #require(program.nextWorkout)
        first.startAndCascade()

        // End Travel Now while the workout runs: it carries on.
        program.endTripNow(trip)
        #expect(!trip.isCurrent())
        #expect(travel.status == .active)
        #expect(program.workoutToStart() === first)

        try logAll(first)
        program.finishWorkout(first)
        #expect(travel.status == .stopped)
        #expect(program.nextWorkout === program.ownNextWorkout)
        // Ended the day it began, the trip still shows, since the lifter trained on it.
        #expect(program.shownTrips.count == 1)
    }

    @Test("Change End Day: later adds travel weeks, earlier trims weeks not started")
    func changeEndDay() throws {
        let program = try makeProgram()
        let trip = try startTrainingTrip(on: program, until: day(17))
        let travel = try #require(trip.travelProgram)
        #expect(travel.programWeeks.count == 2)

        trip.change(end: day(31), skipRestOfWeek: false)
        program.fitTravelPlan(of: trip, calendar: calendar)
        #expect(travel.programWeeks.count == 4 && travel.programLengthWeeks == 4)

        trip.change(end: day(6), skipRestOfWeek: false)
        program.fitTravelPlan(of: trip, calendar: calendar)
        #expect(travel.programWeeks.count == 1 && travel.programLengthWeeks == 1)
        #expect(travel.programWeeks[0].workouts.count == 2)
    }

    @Test("Stopping the program ends its trip and drops the travel plan; deleting it deletes both")
    func stopAndDelete() throws {
        let program = try makeProgram()
        let trip = try startTrainingTrip(on: program, until: day(17))
        let travel = try #require(trip.travelProgram)
        try context.save()

        program.stop()
        program.stopAndCascade()
        #expect(travel.status == .stopped && !trip.isCurrent())

        program.delete()
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Trip>()) == 0)
        #expect(try context.fetch(FetchDescriptor<Program>()).isEmpty)
    }

    @Test("The watch gets the travel plan beside the paused program, and trains on it")
    func watchGetsTheTravelPlan() throws {
        let program = try makeProgram()
        let trip = try startTrainingTrip(on: program, until: day(17))
        let travel = try #require(trip.travelProgram)
        try context.save()

        let snapshot = try ProgramSnapshot.make(in: context, applied: [:])
        #expect(snapshot.program?.syncID == program.syncID)
        #expect(snapshot.travel?.syncID == travel.syncID && snapshot.travel?.isTravel == true)
        #expect(!snapshot.notRunning.contains(try #require(travel.syncID)))

        // The watch's copies: both run, the travel plan is the one to train on, and the tidy-up stops neither.
        let watch = PowerJackSeed.makeInMemoryContainer().mainContext
        try snapshot.apply(to: watch)
        let copies = try watch.fetch(FetchDescriptor<Program>())
        #expect(copies.count == 2 && copies.allSatisfy { $0.status == .active })
        #expect(copies.training?.isTravel == true && copies.active?.isTravel == false)
        try SyncTidyUp.run(in: watch, running: program.syncID)
        #expect(try watch.fetch(FetchDescriptor<Program>()).allSatisfy { $0.status == .active })
    }

    // MARK: - Runs

    @Test("Run lengths and days: none at 20 minutes, 15 at 30, 20 at 45 and 60; 1 day of 1 or 2, days 1 and 3 of 3 or 4")
    func runRules() {
        #expect([20, 30, 45, 60].map(TravelPlanBuilder.runMinutes(forSession:)) == [0, 15, 20, 20])
        #expect([1, 2, 3, 4].map(TravelPlanBuilder.runDays(forDaysPerWeek:)) == [[0], [0], [0, 2], [0, 2]])
    }

    @Test("Run days end with a run and lift less; the other days lift as usual; 20 minutes never runs")
    func runDaysInThePlan() throws {
        let program = try makeProgram()
        var thirty = try builder(for: program, equipment: .hotel, minutes: 30, days: 3)
        thirty.addsRun = true
        let plan = try #require(thirty.build())
        #expect(plan.runDays == [0, 2] && plan.runMinutes == 15)
        // 15 minutes of lifting holds 3 exercises, the full 30 holds 4.
        #expect(plan.days[0].count == 3 && plan.days[2].count == 3)
        #expect(plan.days[1].count <= 4)

        var sixty = try builder(for: program, equipment: .fullGym, minutes: 60, days: 2)
        sixty.addsRun = true
        let longer = try #require(sixty.build())
        #expect(longer.runDays == [0] && longer.runMinutes == 20)
        #expect(longer.days[0].count <= TemplateRules.maximumExercises(forMinutes: 40))

        var twenty = try builder(for: program, equipment: .hotel, minutes: 20, days: 2)
        twenty.addsRun = true
        let short = try #require(twenty.build())
        #expect(short.runDays.isEmpty && short.runMinutes == 0)
    }

    @Test("A run day's travel workout ends with a timed Wind Run step, and next week keeps it")
    func runStepInTheTravelPlan() throws {
        let program = try makeProgram()
        var builder = try builder(for: program, equipment: .hotel, minutes: 30, days: 2)
        builder.addsRun = true
        let plan = try #require(builder.build())
        let trip = try #require(program.startTrainingTrip(until: day(17), skipRestOfWeek: false, plan: plan, equipment: .hotel,
                                                          minutes: 30, at: dec3, calendar: calendar))
        let travel = try #require(trip.travelProgram)
        #expect(trip.runs)

        let week = travel.programWeeks[0].workouts
        let run = try #require(week[0].workoutExercises.last)
        #expect(run.isCardio && run.cardioPlan == .time(minutes: 15))
        #expect(week[0].liftExercises.count == plan.days[0].count)
        #expect(week[1].workoutExercises.allSatisfy { !$0.isCardio })

        // Finishing the week builds the next one with the run still last on day 1.
        for workout in week {
            program.skipWorkout(workout)
        }
        let next = try #require(travel.programWeeks[1].workouts.first)
        #expect(next.workoutExercises.last?.cardioPlan == .time(minutes: 15))
    }

    // MARK: - Days a week

    @Test("Days a week stop at the program's own days, the days away not counting today or the day back, and four")
    func mostDaysPerWeek() {
        func most(_ workoutsPerWeek: Int, backOn end: Int, from start: Date? = nil) -> Int {
            TravelPlanBuilder.mostDaysPerWeek(workoutsPerWeek: workoutsPerWeek, from: start ?? dec3, to: day(end), calendar: calendar)
        }
        // Back tomorrow: no day between to train.
        #expect(most(3, backOn: 4) == 0)
        // Back in two days leaves one, in four days three.
        #expect(most(3, backOn: 5) == 1)
        #expect(most(5, backOn: 7) == 3)
        // A week away: the program's own days, up to four.
        #expect(most(2, backOn: 10) == 2)
        #expect(most(3, backOn: 10) == 3)
        #expect(most(6, backOn: 10) == 4)
        #expect(most(6, backOn: 31) == TravelPlanBuilder.mostDaysPerWeek)
        // The time of day doesn't count: late tonight is still today.
        #expect(most(6, backOn: 6, from: day(3, hour: 23)) == 2)
        // An end day before today never goes below zero.
        #expect(most(3, backOn: 2) == 0)
    }

    // MARK: - Editing by hand

    @Test("The plan's draft holds each day's exercises in order, with the run last on run days")
    func planDraft() throws {
        let program = try makeProgram()
        var builder = try builder(for: program, equipment: .hotel, minutes: 30, days: 3)
        builder.addsRun = true
        let plan = try #require(builder.build())
        let draft = plan.draft(in: context)

        #expect(draft.workoutsPerWeek == plan.days.count)
        for (index, day) in draft.templateWorkoutDrafts.enumerated() {
            let lifts = day.templateExerciseDrafts.filter { !$0.exercise.isCardio }
            #expect(lifts.map(\.exercise.persistentModelID) == plan.days[index].map(\.persistentModelID))
            let run = day.templateExerciseDrafts.last.flatMap { $0.exercise.isCardio ? $0.cardio : nil }
            #expect(run == (plan.runDays.contains(index) ? .time(minutes: plan.runMinutes) : nil))
        }
    }

    @Test("Turn On keeps the days as they were changed by hand, supersets and all")
    func handEditedDays() throws {
        let program = try makeProgram()
        let plan = try #require(try builder(for: program, equipment: .hotel, minutes: 45, days: 2).build())
        var days = plan.draft(in: context)
        let curl = try catalog("dumbbell-curl")
        // Day 1 loses its first exercise and gains a curl stacked with its new first one. Day 2 is left alone.
        days.templateWorkoutDraftsValue[0].removeTemplateExercises(at: IndexSet(integer: 0))
        let addedDraft = days.templateWorkoutDraftsValue[0].addTemplateExerciseDraft(exercise: curl)
        let added = try #require(addedDraft)
        let first = try #require(days.templateWorkoutDraftsValue[0].blocks.first)
        days.templateWorkoutDraftsValue[0].startSuperset(with: first)
        let superset = try #require(days.templateWorkoutDraftsValue[0].supersets.first)
        let curlBlock = try #require(days.templateWorkoutDraftsValue[0].blocks.first { $0.id == added.id })
        days.templateWorkoutDraftsValue[0].add(curlBlock, to: superset)

        let trip = try #require(program.startTrainingTrip(until: day(17), skipRestOfWeek: false, plan: plan, days: days,
                                                          equipment: .hotel, minutes: 45, at: dec3, calendar: calendar))
        let travel = try #require(trip.travelProgram)
        let week = travel.programWeeks[0].workouts
        #expect(trip.daysPerWeek == 2 && week.count == 2)
        let edited = days.templateWorkoutDrafts.map { $0.templateExerciseDrafts.map(\.exercise.persistentModelID) }
        #expect(week.map { $0.workoutExercises.compactMap { $0.exercise?.persistentModelID } } == edited)
        let stacked = week[0].workoutExercises.filter { $0.supersetID != nil }
        #expect(stacked.count == 2 && Set(stacked.map(\.supersetID)).count == 1)
        #expect(stacked.contains { $0.exercise?.catalogID == "dumbbell-curl" })
    }

    // MARK: - Helpers

    private var context: ModelContext { container.mainContext }

    private func catalog(_ id: String) throws -> Exercise {
        try #require(try context.fetch(FetchDescriptor<Exercise>()).first { $0.catalogID == id })
    }

    /// Two days: barbell bench, leg press and lateral raises, then lat pulldowns and barbell rows.
    private func makeProgram() throws -> Program {
        try ExerciseCatalog.seed(in: context)
        let template = TemplateProgram(templateName: "Physique", workoutsPerWeek: 2, templateMuscleFocus: [.chest, .back])
        let dayOne = template.addTemplateWorkout()
        for id in ["dumbbell-lateral-raise", "barbell-bench-press", "leg-press"] { dayOne.addTemplateExercise(exercise: try catalog(id)) }
        let dayTwo = template.addTemplateWorkout()
        for id in ["lat-pulldown", "barbell-row"] { dayTwo.addTemplateExercise(exercise: try catalog(id)) }
        context.insert(template)
        let program = Program(programLengthWeeks: 4, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        return program
    }

    private func builder(for program: Program, equipment: TravelEquipment, minutes: Int = 30, days: Int = 3) throws -> TravelPlanBuilder {
        TravelPlanBuilder(program: program, equipment: equipment, minutes: minutes, daysPerWeek: days,
                          exercises: try context.fetch(FetchDescriptor<Exercise>()))
    }

    private func standInKeys(_ builder: TravelPlanBuilder) -> Set<String> {
        let regulars = Set(builder.regulars.map(StrengthLifts.key(for:)))
        return Set(builder.mirrorList(for: builder.request()).map(StrengthLifts.key(for:))).subtracting(regulars)
    }

    private func startTrainingTrip(on program: Program, until end: Date, equipment: TravelEquipment = .hotel) throws -> Trip {
        let plan = try #require(try builder(for: program, equipment: equipment, minutes: 30, days: 2).build())
        return try #require(program.startTrainingTrip(until: end, skipRestOfWeek: false, plan: plan, equipment: equipment,
                                                      minutes: 30, at: dec3, calendar: calendar))
    }

    private func logAll(_ workout: Workout) throws {
        for exercise in workout.workoutExercises {
            for set in exercise.workoutSets {
                set.reps = 10
                set.weightTenthsPounds = 1000
                set.complete()
            }
            exercise.addFeedback(feedback: ExerciseFeedback(levelOfEffort: .challenge, levelOfPain: .none))
            exercise.completeAndCascade()
        }
    }

    /// Does the next workout: every set logged at 100 lb and rated, then finished.
    private func finishNext(in program: Program) throws {
        let workout = try #require(program.nextWorkout)
        workout.startAndCascade()
        try logAll(workout)
        program.finishWorkout(workout)
    }
}
