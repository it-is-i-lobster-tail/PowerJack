import Foundation
import SwiftData

extension Exercise {
    var adaptiveKey: String { syncKey ?? String(describing: persistentModelID) }

    @MainActor var adaptiveStructure: ExerciseStructure {
        #if os(watchOS)
        if let entry = ExerciseCatalog.entries.first(where: { $0.id == catalogID }) {
            return ExerciseStructure(actions: entry.profile.actions, pattern: entry.profile.family?.rawValue)
        }
        return ExerciseStructure(primary: primaryMuscle, secondary: secondaryMuscles, pattern: movementPattern?.rawValue)
        #else
        return ExerciseSearch.Document(self).structure
        #endif
    }
}

/// One lifter's completed work. A phone snapshot supplies the sessions outside the running
/// program to a watch without iCloud. The running program always contributes its live sets.
struct AdaptiveHistory: Codable, Equatable {
    struct Performance: Codable, Equatable {
        let key: String
        let date: Date
        let pounds: Double
        var painHold = false
        var forecast: AdaptiveForecast?
    }

    // Keep only the running program's companion data, separate from synced workout records.
    static let cacheKey = "sync.adaptiveHistory"
    private struct Cache: Codable {
        let programID: UUID
        let history: AdaptiveHistory
    }

    func saveForOfflineStart(programID: UUID, defaults: UserDefaults) {
        let cache = Cache(programID: programID, history: self)
        defaults.set(try? SyncPayload.encode(cache), forKey: Self.cacheKey)
    }

    static func cached(for programID: UUID?, defaults: UserDefaults = .standard) -> AdaptiveHistory? {
        guard let data = defaults.data(forKey: cacheKey), let cache = try? SyncPayload.decode(Cache.self, from: data),
              cache.programID == programID else { return nil }
        return cache.history
    }

    var performances: [Performance] = []
    var structures: [String: ExerciseStructure] = [:]
    var lastWorkout: Date?
    var grids: [String: LoadGrid] = [:]
    var maxes: [String: Double] = [:]
    var entered: [String: Date] = [:]

    func latest(_ key: String) -> Performance? {
        performances.last { $0.key == key }
    }

    static func hasGap(for exercise: Exercise, in program: Program, at date: Date) -> Bool {
        let rows = (exercise.workoutExercisesValue ?? []).filter { $0.substitute == nil }
            + (exercise.substitutedWorkoutExercisesValue ?? [])
        let last = rows.flatMap(\.workingSets).filter { $0.status == .complete }
            .compactMap(\.completedAt).filter { $0 <= date }.max()
        if let last, date.timeIntervalSince(last) < AdaptiveForecast.breakDuration { return false }
        guard LiftMax.entered(for: exercise) == nil else { return false }
        let remote = program.watchHistory
        if let entered = remote?.entered[exercise.adaptiveKey], !rows.contains(where: { row in
            row.liftKind == .strength && row.programWeek?.weekKind != .deload
                && row.workingSets.contains { $0.status == .complete && ($0.completedAt ?? .distantPast) > entered }
        }) { return false }
        let imported = importedDate(for: exercise)
        guard let latest = [last, imported, remote?.latest(exercise.adaptiveKey)?.date].compactMap({ $0 }).max() else { return false }
        return date.timeIntervalSince(latest) >= AdaptiveForecast.breakDuration
    }

    func forecast(for exercise: Exercise, maxPounds: Double, at date: Date) -> AdaptiveForecast? {
        let target = exercise.adaptiveKey
        let structure = structures[target] ?? exercise.adaptiveStructure
        let similarity = structures.mapValues { structure.similarity(to: $0) }
        let sessions = performances.map {
            AdaptiveForecast.Session(key: $0.key, date: $0.date, pounds: $0.pounds,
                                      similarity: similarity[$0.key] ?? 0, forecast: $0.forecast)
        }
        return AdaptiveForecast.predict(target: target, maxPounds: maxPounds, history: sessions, at: date)
    }

    init(program: Program, at date: Date, externalOnly: Bool = false) {
        let context = program.modelContext
        let local = program.programWeeks.flatMap(\.workouts)
        let workouts: [Workout]
        if !externalOnly, let snapshot = program.watchHistory {
            self = snapshot
            workouts = local
        } else {
            let all = (try? context?.fetch(FetchDescriptor<Workout>())) ?? local
            workouts = externalOnly ? all.filter { $0.programWeekValue?.programValue !== program } : all
            if let context { addImported(in: context, at: date) }
        }
        for workout in workouts where workout.status != .planned {
            let exercises = workout.workoutExercises
            // A completed run has no working sets. It still breaks a full-workout gap.
            if exercises.contains(where: { $0.cardioResult != nil }),
               let run = workout.endedAt ?? workout.startedAt, run <= date {
                lastWorkout = max(lastWorkout ?? run, run)
            }
            let rows = exercises.filter { !$0.isCardio && $0.completedWorkingSets > 0 }
            for group in Dictionary(grouping: rows, by: { $0.shownExercise?.adaptiveKey }).values {
                guard let exercise = group.first?.shownExercise else { continue }
                let sets = group.flatMap(\.workingSets).filter { $0.status == .complete && ($0.completedAt ?? .distantFuture) <= date }
                guard let last = sets.compactMap(\.completedAt).max() else { continue }
                lastWorkout = max(lastWorkout ?? last, last)
                guard StartingWeights.canSuggest(for: exercise) else { continue }
                let logged = sets.compactMap { set -> (pounds: Double, reps: Int)? in
                    guard let weight = set.weightTenthsPounds, weight > 0, let reps = set.reps, reps > 0 else { return nil }
                    return (Double(weight) / 10, reps)
                }
                let key = exercise.adaptiveKey
                // Only use feedback covering the logged sets available on this date.
                let lastRow = group.last { row in
                    row.workingSets.contains { $0.status == .complete && $0.completedAt == last }
                }
                let feedback = lastRow.flatMap { row in
                    row.workingSets.contains { ($0.completedAt ?? .distantPast) > date } ? nil : row.feedback
                }
                let rir = feedback?.covers(completedSets: lastRow?.completedWorkingSets ?? 0) == true
                    ? feedback?.repsInReserve?.rawValue : nil
                guard let pounds = LiftRules.oneRepMax(sets: logged, repsLeft: rir) else { continue }
                if structures[key] == nil { structures[key] = exercise.adaptiveStructure }
                performances.append(Performance(key: key, date: last, pounds: pounds,
                    painHold: (feedback?.levelOfPain.rawValue ?? 0) >= LevelOfPain.moderate.rawValue,
                    forecast: group.first(where: { $0.substitute == nil })?.returnForecast))
            }
        }
        if externalOnly {
            for exercise in local.flatMap(\.liftExercises).compactMap(\.exercise) where StartingWeights.canSuggest(for: exercise) {
                let key = exercise.adaptiveKey
                guard grids[key] == nil else { continue }
                grids[key] = LoadGrid(exercise: exercise)
                structures[key] = exercise.adaptiveStructure
                if LiftMax.entered(for: exercise) != nil { entered[key] = exercise.enteredMaxAtValue }
                if entered[key] != nil || performances.contains(where: { $0.key == key }) {
                    maxes[key] = LiftMax.current(for: exercise, now: date)
                }
            }
        }
        performances.sort { $0.date == $1.date ? $0.key < $1.key : $0.date < $1.date }
    }

    private static func day(_ text: String) -> Date? {
        try? Date.ISO8601FormatStyle(timeZone: .current).year().month().day().parse(text)
    }

    static func importedDate(for exercise: Exercise) -> Date? {
        guard let key = exercise.syncKey, let context = exercise.modelContext else { return nil }
        var query = FetchDescriptor<ImportedSet>(predicate: #Predicate {
            $0.exerciseKey == key && $0.weightTenthsPounds != nil && $0.reps != nil
        }, sortBy: [SortDescriptor(\.trainingDay, order: .reverse)])
        query.fetchLimit = 1
        return (try? context.fetch(query))?.first.flatMap { day($0.trainingDay) }
    }

    private mutating func addImported(in context: ModelContext, at date: Date) {
        guard let sets = try? context.fetch(FetchDescriptor<ImportedSet>()), !sets.isEmpty else { return }
        // An unweighted set, run or hold counts as training even without a mapped
        // exercise. Only a matched, weighted lift can supply a strength observation.
        let days = Set(sets.lazy.filter {
            ($0.reps ?? 0) > 0 || ($0.durationSeconds ?? 0) > 0 || ($0.distance ?? 0) > 0
        }.map(\.trainingDay))
        lastWorkout = days.compactMap { Self.day($0) }.filter { $0 <= date }.max()
        let exercises = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        for (key, rows) in Dictionary(grouping: sets, by: \.exerciseKey) {
            guard let exercise = exercises.first(where: { $0.syncKey == key }), StartingWeights.canSuggest(for: exercise) else { continue }
            structures[key] = exercise.adaptiveStructure
            for (text, group) in Dictionary(grouping: rows, by: \.trainingDay) {
                guard let logged = Self.day(text), logged <= date else { continue }
                let work = group.sorted { $0.sourceOrder < $1.sourceOrder }.compactMap { set -> (pounds: Double, reps: Int)? in
                    guard let weight = set.weightTenthsPounds, let reps = set.reps else { return nil }
                    return (Double(weight) / 10, reps)
                }
                guard let pounds = LiftRules.oneRepMax(sets: work, repsLeft: nil) else { continue }
                performances.append(Performance(key: key, date: logged, pounds: pounds))
            }
        }
    }
}

extension Program {
    /// SwiftData may recreate a model between receiving the snapshot and Start.
    /// Use the replica's cache on both entry points, including after a cold launch.
    func restoreWatchHistory(defaults: UserDefaults) {
        guard case nil = watchHistory, let history = AdaptiveHistory.cached(for: syncID, defaults: defaults) else { return }
        watchHistory = history
    }

    static func reviewsBreaks(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: AppSettings.Key.adjustAfterBreaks) as? Bool ?? true
    }

    func returnPrompt(for workout: Workout, at date: Date = .now, defaults: UserDefaults = .standard) -> String? {
        if let travel = travelProgram(holding: workout) { return travel.returnPrompt(for: workout, at: date, defaults: defaults) }
        restoreWatchHistory(defaults: defaults)
        guard Self.reviewsBreaks(defaults: defaults), status == .active, workout.status == .planned,
              workout.liftExercises.contains(where: { row in
                  guard row.substitute == nil, !row.checkInPending, let exercise = row.exercise, StartingWeights.canSuggest(for: exercise) else { return false }
                  return AdaptiveHistory.hasGap(for: exercise, in: self, at: date)
              }),
              let last = AdaptiveHistory(program: self, at: date).lastWorkout,
              date.timeIntervalSince(last) >= AdaptiveForecast.breakDuration else { return nil }
        let weeks = Int(date.timeIntervalSince(last) / 604_800)
        return "It's been a while, should weights be adjusted for your \(weeks) week gap since your last workout?"
    }
}
