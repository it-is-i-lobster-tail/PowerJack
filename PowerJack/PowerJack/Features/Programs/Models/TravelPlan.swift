//
//  TravelPlan.swift
//  PowerJack
//
//  A training trip's plan, built from both engines: the lifter's own lifts that the trip's equipment
//  allows, stand-ins for the rest found the way One-Time Substitute finds them, then Build for Me's
//  code-only builder fits them into the days and time, using them first. It works without Apple
//  Intelligence. Turning it on makes the trip's travel plan: a hidden Hypertrophy program.
//

import Foundation
import SwiftData

struct TravelPlan {
    /// Each day's exercises, in order.
    let days: [[Exercise]]
    let focus: [Muscle]
    /// The mirror list's lifts the plan used.
    let ownLifts: Set<String>

    /// Every lift it uses, by `StrengthLifts.key(for:)`.
    var ids: Set<String> { Set(days.joined().map(StrengthLifts.key(for:))) }
}

@MainActor
struct TravelPlanBuilder {
    let program: Program
    let equipment: TravelEquipment
    let minutes: Int
    let daysPerWeek: Int
    /// Every exercise there is.
    let exercises: [Exercise]
    /// The lifter's usual equipment, for a full gym.
    var gym = EquipmentChoice()

    /// The trip's equipment as Build for Me's equipment filter reads it.
    func request(excluding excluded: Set<String> = []) -> TemplateRequest {
        let kinds: Set<Equipment>
        let setups: Set<ExerciseFilters.Setup>
        switch equipment {
        case .hotel:
            kinds = [.dumbbell, .bodyweight, .cable]
            setups = [.bench]
        case .dumbbells:
            kinds = [.dumbbell, .bodyweight]
            setups = []
        case .bodyweight:
            kinds = [.bodyweight]
            setups = []
        case .fullGym:
            kinds = TemplateRequest.allEquipment.subtracting(gym.offKinds)
            setups = TemplateRequest.allSetups.subtracting(gym.offSetups)
        }
        return TemplateRequest(
            type: .hypertrophy,
            workoutsPerWeek: daysPerWeek,
            focus: focus,
            equipment: kinds,
            missingEquipmentNames: equipment == .fullGym ? gym.offPieces : [],
            setups: setups,
            sessionMinutes: minutes,
            excludedIDs: excluded
        )
    }

    // MARK: - What the lifter has been training

    /// The template's focus muscles, then the ones with the most logged sets in this program, up to four.
    var focus: [Muscle] {
        var sets: [Muscle: Int] = [:]
        for row in rows {
            if let muscle = row.exercise?.primaryMuscleFocus { sets[muscle, default: 0] += row.completedWorkingSets }
        }
        let trained = Muscle.allCases.filter { sets[$0, default: 0] > 0 }.sorted { sets[$0, default: 0] > sets[$1, default: 0] }
        return Array((program.templateMuscleFocus + trained).uniqued().prefix(TemplateProgramDraft.maximumFocusMuscles))
    }

    /// The program's own lifts, the most often done first: by the workouts that logged a working set
    /// of each, then by where they first come in the program.
    var regulars: [Exercise] {
        var done: [PersistentIdentifier: Int] = [:]
        var order: [Exercise] = []
        for row in rows {
            guard let exercise = row.exercise, !exercise.isCardio, !exercise.isArchived else { continue }
            if done[exercise.persistentModelID] == nil { order.append(exercise) }
            done[exercise.persistentModelID, default: 0] += row.completedWorkingSets > 0 ? 1 : 0
        }
        return order.enumerated().sorted { first, second in
            let a = done[first.element.persistentModelID, default: 0], b = done[second.element.persistentModelID, default: 0]
            return a != b ? a > b : first.offset < second.offset
        }.map(\.element)
    }

    /// Every planned row of the program, in week and day order.
    private var rows: [WorkoutExercise] {
        program.programWeeks.flatMap(\.workouts).flatMap(\.workoutExercises)
    }

    // MARK: - Mirror list

    /// Each regular lift the equipment allows, else the best stand-in One-Time Substitute's search finds
    /// with the same main muscle and movement pattern that the equipment allows. Lifts with neither drop out.
    func mirrorList(for request: TemplateRequest) -> [Exercise] {
        let usable = exercises.filter { !$0.isArchived && !$0.isCardio }
        let byKey = Dictionary(usable.map { ($0.searchKey, $0) }, uniquingKeysWith: { first, _ in first })
        // Only structure and history rank a search with no words, so it needs no text model.
        let index = ExerciseSearch.Index(usable.map(ExerciseSearch.Document.init), encoder: nil)
        var mirror: [Exercise] = []
        for exercise in regulars {
            if request.allows(BuilderExercise(exercise)) {
                if !mirror.contains(where: { $0 === exercise }) { mirror.append(exercise) }
                continue
            }
            let standIns = index.rank(ExerciseQuery(""), context: .replacing(source: exercise.searchKey, sameEquipment: false))
                .compactMap { byKey[$0.key] }
                .filter { standIn in
                    standIn.primaryMuscleFocus == exercise.primaryMuscleFocus
                        && Self.samePattern(standIn.movementPattern, exercise.movementPattern)
                        && request.allows(BuilderExercise(standIn))
                        && !mirror.contains { $0 === standIn }
                }
            if let standIn = standIns.first { mirror.append(standIn) }
        }
        return mirror
    }

    /// Squats, lunges and the leg press stand in for each other, so a leg press can become a goblet or
    /// split squat. Other patterns match exactly. A lift with no pattern takes any of its main muscle's.
    static func samePattern(_ standIn: MovementPattern?, _ lift: MovementPattern?) -> Bool {
        guard let lift else { return true }
        let legs: Set<MovementPattern> = [.squat, .splitSquatLunge, .legPress]
        return standIn == lift || (standIn.map(legs.contains) == true && legs.contains(lift))
    }

    // MARK: - Building

    /// The plan, or nil when the equipment can't fill a day. A Rebuild passes the turn it's on and the
    /// last plan: it leaves out one stand-in or extra at a time, a different one first each turn, and
    /// takes the first new plan that keeps every lift the lifter does at home. With none, the last stays.
    func build(turn: Int = 0, after last: TravelPlan? = nil) -> TravelPlan? {
        let base = request()
        let mirror = mirrorList(for: base)
        guard let last else { return build(request: base, mirror: mirror) }
        let used = last.ids
        let kept = used.intersection(regulars.map(StrengthLifts.key(for:)))
        let others = used.subtracting(kept).sorted()
        for offset in others.indices {
            let left = others[(turn + offset) % others.count]
            if let plan = build(request: base.excluding([left]), mirror: mirror), kept.isSubset(of: plan.ids),
               plan.days.map { $0.map(StrengthLifts.key(for:)) } != last.days.map({ $0.map(StrengthLifts.key(for:)) }) {
                return plan
            }
        }
        return last
    }

    private func build(request: TemplateRequest, mirror: [Exercise]) -> TravelPlan? {
        let ordered = BuildForMeView.inBuildOrder(exercises)
        let snapshot = ordered.map { BuilderExercise($0, uses: ($0.workoutExercisesValue ?? []).count) }
        let preferred = mirror.map { BuilderExercise($0, uses: ($0.workoutExercisesValue ?? []).count) }
        guard case .plan(let plan) = PlanBuilder(request: request, exercises: snapshot, preferred: preferred).build() else { return nil }
        let byID = Dictionary(ordered.map { (StrengthLifts.key(for: $0), $0) }, uniquingKeysWith: { first, _ in first })
        let days = plan.days.map { $0.exerciseIDs.compactMap { byID[$0] } }
        let mirrorIDs = Set(preferred.map(\.id))
        return TravelPlan(days: days, focus: request.focus,
                          ownLifts: Set(plan.days.flatMap(\.exerciseIDs)).intersection(mirrorIDs))
    }
}

// MARK: - Turning it on

extension Program {
    static let travelPlanName = "Travel"

    /// Starts a training trip: pauses this program like a break, and makes the trip's travel plan, a
    /// hidden Hypertrophy program as many weeks long as the trip, running from today.
    @discardableResult
    func startTrainingTrip(until end: Date, skipRestOfWeek: Bool, plan: TravelPlan, equipment: TravelEquipment,
                           minutes: Int, at date: Date = .now, calendar: Calendar = .current) -> Trip? {
        guard let context = modelContext, !plan.days.isEmpty,
              let trip = startTrip(until: end, skipRestOfWeek: skipRestOfWeek, at: date, calendar: calendar) else { return nil }

        let template = TemplateProgram(templateName: Self.travelPlanName, workoutsPerWeek: plan.days.count,
                                       templateMuscleFocus: plan.focus, templateType: .hypertrophy)
        template.hiddenValue = true
        for day in plan.days {
            let workout = template.addTemplateWorkout()
            for exercise in day { workout.addTemplateExercise(exercise: exercise) }
        }
        context.insert(template)

        let travel = Program(programLengthWeeks: trip.weeks(from: date, calendar: calendar), templateProgram: template)
        travel.isTravelValue = true
        context.insert(travel)
        trip.train(on: travel, equipment: equipment, minutes: minutes, daysPerWeek: plan.days.count)
        travel.start()
        travel.seedStartingWeights()
        TraceLog.record(.workout, "Started a training trip in \(traceDescription)")
        return trip
    }

    /// Each lift starts from the lifter's own last sets of it. A stand-in never done starts blank.
    private func seedStartingWeights() {
        for row in programWeeks.first?.workouts.flatMap(\.workoutExercises) ?? [] {
            guard let exercise = row.exercise else { continue }
            for type in [SetType.warmup, .working] {
                let weights = exercise.usesBands ? [] : WorkoutExercise.lastWeights(of: exercise, type: type, excluding: row)
                let bands = exercise.usesBands ? WorkoutExercise.lastBands(of: exercise, type: type, excluding: row) : []
                for (index, workoutSet) in row.sets(ofType: type).enumerated() {
                    if !weights.isEmpty { workoutSet.weightTenthsPlannedPounds = weights[min(index, weights.count - 1)] }
                    if !bands.isEmpty { workoutSet.bandPlannedID = bands[min(index, bands.count - 1)] }
                }
            }
        }
    }
}
