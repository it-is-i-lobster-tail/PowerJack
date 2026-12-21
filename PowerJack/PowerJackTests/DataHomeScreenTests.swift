import Foundation
import SwiftData
import SwiftUI
import Testing

@testable import PowerJack

/// The Data tab opens on its summary cards, with every chart tile on the same page below them.
@MainActor
@Suite(.serialized)
struct DataHomeScreenTests {
    @Test("A chart's exact values open from live search and return to the same result")
    func inspectSearchGraph() async throws {
        let history = ChartSearchFixture.history()
        let query = ChartQuery("bench weight vs reps", history: history)
        let result = try #require(SearchGraph(query, history: history))
        let view = NavigationStack {
            ScrollView { SearchGraphCard(result: result, scope: "All history") {} }
        }
        let screen = try await HostedView(view)
        defer { screen.close() }
        try #require(await screen.waitUntil(timeout: .seconds(10)) { screen.contains(result.graph.title) },
                     "\(screen.labels)")
        try #require(await screen.scroll(toShow: "Plotted values"), "\(screen.labels)")
        try #require(await screen.tap("Plotted values"), "\(screen.labels)")
        try #require(await screen.waitUntil { screen.contains("Done") }, "\(screen.labels)")
        #expect(screen.labels.contains { $0.contains("195 lb") && $0.contains("5 reps") }, "\(screen.labels)")
        try #require(await screen.tap("Done"))
        #expect(await screen.waitUntil { !screen.contains("Done") && screen.contains("Open in Custom Graph") })
    }

    @Test("The Data home shows its cards with the chart tiles below, and no separate charts page")
    func homeAndGallery() async throws {
        let store = PowerJackStore(inMemory: true)
        let container = try #require(store.container)
        try SimulatorTrainingHistory.populate(in: container.mainContext)
        StudyHistory.forget()

        let screen = try await HostedView(ProgramDataView().modelContainer(container))
        defer { screen.close() }

        #expect(await screen.waitUntil(timeout: .seconds(10)) { screen.label(startingWith: "Strength.") != nil },
                "\(screen.labels)")
        let muscleNames = Set(Muscle.allCases.map { $0.rawValue.capitalized })
        #expect(screen.labels.contains { muscleNames.contains($0) }, "\(screen.labels)")
        #expect(screen.label(startingWith: "This week,") != nil, "\(screen.labels)")
        #expect(!screen.contains("More charts"), "\(screen.labels)")

        // The tiles sit on the home itself, and a tile opens its chart.
        #expect(await screen.scroll(toShow: "Charts"), "\(screen.labels)")
        let tile = TrainingStudy.weeklySets.genericName
        try #require(await screen.scroll(toShow: tile), "\(screen.labels)")
        #expect(await screen.tap(tile, settleFor: .milliseconds(800)))
        #expect(await screen.waitUntil { screen.contains("Customize Chart") }, "\(screen.labels)")

        #expect(await screen.goBack())
        await screen.scroll { screen.label(startingWith: "Strength.") != nil }
        let strength = try #require(screen.label(startingWith: "Strength."))
        #expect(await screen.tap(strength, settleFor: .milliseconds(800)))
        #expect(await screen.waitUntil { screen.label(startingWith: "Estimated max") != nil }, "\(screen.labels)")

        #expect(await screen.goBack())
        let muscle = try #require(screen.labels.first { muscleNames.contains($0) })
        #expect(await screen.tap(muscle, settleFor: .milliseconds(800)))
        #expect(await screen.waitUntil { screen.labels.contains { $0.contains("Usual week") } }, "\(screen.labels)")
    }

    @Test("The last day of a six-row month opens its workouts")
    func calendarShowsLastRow() async throws {
        let today = DataSummaryTests.date(12, 5)
        let lastDay = DataSummaryTests.date(11, 30)
        var session = DataSummaryTests.session(lastDay, [(5, 200)])
        session.routine = "Monday strength"
        let summary = DataSummary(sessions: [session], today: today, calendar: DataSummaryTests.calendar)
        let workouts = try #require(summary.workouts)
        let screen = try await HostedView(NavigationStack { WorkoutWeekPage(workouts: workouts, unit: .pounds) })
        defer { screen.close() }
        #expect(await screen.tap("Previous month"))
        // The calendar labels its days in the summary's own time zone, not the device's.
        let label = lastDay.formatted(workouts.dateStyle.weekday(.wide).month(.wide).day().year())
        try #require(await screen.tap(label), "\(screen.labels)")
        #expect(await screen.waitUntil { screen.label(startingWith: "Monday strength") != nil }, "\(screen.labels)")
    }

    @Test("One more bench rep after a weight PR appears on the summary, Data and bench page")
    func benchRepRecord() async throws {
        let directory = URL.temporaryDirectory.appending(path: "BenchPR-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let configuration = ModelConfiguration(schema: PowerJackSchema.schema,
                                               url: directory.appending(path: "Bench.store"), cloudKitDatabase: .none)
        let container = try ModelContainer(for: PowerJackSchema.schema, configurations: [configuration])
        let context = container.mainContext
        let bench = Exercise(exerciseName: "Bench", exerciseEquipment: .barbell, primaryMuscleFocus: .chest)
        bench.assignSyncID()
        context.insert(bench)
        let template = TemplateProgram(templateName: "Bench", workoutsPerWeek: 3, templateMuscleFocus: [.chest])
        template.templateWorkoutsValue = (0..<3).map { order in
            let workout = TemplateWorkout(order: order)
            workout.templateExercisesValue = [TemplateExercise(exercise: bench, order: 0)]
            return workout
        }
        context.insert(template)
        let program = Program(programLengthWeeks: 4, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        let week = try #require(program.programWeeks.first)
        let today = Date.now
        for (index, workout) in week.workouts.enumerated() {
            let end = today.addingTimeInterval(Double(index - 2) * 86_400)
            workout.startAndCascade(at: end.addingTimeInterval(-300))
            let slot = try #require(workout.workoutExercises.first)
            for set in slot.workingSets where set.status == .active {
                set.reps = index == 2 ? 6 : 5
                set.weightTenthsPounds = index == 0 ? 1850 : 1900
                slot.completeSet(set, at: end)
            }
            program.finishWorkout(workout)
            // Finishing uses the wall clock. Put the earlier workouts on their own days.
            workout.assignSyncIDs()
            var state = try #require(workout.syncState)
            state.endedAt = end
            workout.apply(state, exercises: [:])
            try context.save()
        }

        let last = try #require(week.workouts.last)
        let history = StudyHistory(context: ModelContext(container), unit: .pounds)
        let key = HistoryParts.workoutKey(last, in: week, of: program)
        let records = WorkoutSummaryRecords(workout: key, history: history)
        #expect(records.entries.map(\.improvement) == [.count(1)])
        let summary = try await HostedView(NavigationStack {
            ExerciseSummaryView(setCounts: last.completedSetsByMuscle, records: records, onContinue: {})
        })
        #expect(summary.labels.contains { $0.contains("190 lb × 6 reps") }, "\(summary.labels)")
        #expect(summary.labels.contains { $0.contains("+1 rep") })
        summary.close()

        let reopened = try ModelContainer(for: PowerJackSchema.schema, configurations: [configuration])
        StudyHistory.forget()
        let screen = try await HostedView(ProgramDataView().modelContainer(reopened))
        defer { screen.close() }
        let link = "2 new records in the last 30 days"
        try #require(await screen.waitUntil { screen.contains(link) }, "\(screen.labels)")
        try #require(await screen.tap(link))
        let label = try #require(records.entries.first).setLabel(unit: .current)
        try #require(await screen.waitUntil { screen.labels.contains { $0.contains(label) } }, "\(screen.labels)")
        let row = try #require(screen.labels.first { $0.contains(label) })
        try #require(await screen.tap(row))
        #expect(await screen.waitUntil { screen.contains("New records") && screen.labels.contains { $0.hasPrefix(label) } },
                "\(screen.labels)")
    }

    @Test("A timed-only history opens its record from Data and from the Records list")
    func timedRecordNavigation() async throws {
        let store = PowerJackStore(inMemory: true)
        let container = try #require(store.container)
        let context = container.mainContext
        let plank = Exercise(exerciseName: "Front Plank", exerciseEquipment: .bodyweight, primaryMuscleFocus: .abs)
        plank.isTimed = true
        plank.assignSyncID()
        context.insert(plank)
        let key = try #require(plank.syncKey)
        for (daysAgo, reps) in [(40, 9), (2, 10)] {
            let row = ImportedSet()
            row.trainingDay = Date.now.addingTimeInterval(-Double(daysAgo) * 86_400).formatted(.iso8601.year().month().day())
            row.exerciseKey = key
            row.exerciseName = plank.exerciseName
            row.sourceExercise = plank.exerciseName
            row.reps = reps
            context.insert(row)
        }
        try context.save()
        StudyHistory.forget()

        let screen = try await HostedView(ProgramDataView().modelContainer(container))
        defer { screen.close() }
        let link = "1 new record in the last 30 days"
        try #require(await screen.waitUntil { screen.contains(link) }, "\(screen.labels)")
        try #require(await screen.tap(link))
        let row = try #require(screen.labels.first { $0.contains("Front Plank") && $0.contains("0:50") }, "\(screen.labels)")
        try #require(await screen.tap(row))
        #expect(await screen.waitUntil { screen.contains("New record") }, "\(screen.labels)")
        #expect(screen.labels.contains { $0.hasPrefix("0:50") })
    }

    @Test("Unstarring a favorite from its page keeps the page open, and the chart returns to All charts")
    func unfavoriteKeepsPage() async throws {
        let suite = "PowerJackUnfavoriteTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let study = TrainingStudy.weeklySets
        defaults.set(try FavoriteCharts(data: Data()).toggling(study, options: StudyOptions(), name: "Sets"),
                     forKey: FavoriteCharts.storageKey)
        let store = PowerJackStore(inMemory: true)
        let container = try #require(store.container)
        try SimulatorTrainingHistory.populate(in: container.mainContext)
        StudyHistory.forget()
        let favoriteTile = StudyHistory.current(in: container.mainContext, unit: .pounds)
            .result(for: study, options: StudyOptions()).galleryAccessibilityName(fixed: false)

        let screen = try await HostedView(ProgramDataView().defaultAppStorage(defaults).modelContainer(container))
        defer { screen.close() }
        _ = await screen.waitUntil(timeout: .seconds(10)) { screen.label(startingWith: "Strength.") != nil }

        // The starred chart shows under Favorites, not under All charts.
        try #require(await screen.scroll(toShow: "Favorites"), "\(screen.labels)")
        try #require(await screen.scroll(toShow: favoriteTile), "\(screen.labels)")
        #expect(await screen.tap(favoriteTile, settleFor: .milliseconds(800)))
        try #require(await screen.waitUntil { screen.contains("Remove from Favorites") }, "\(screen.labels)")

        // Unstarring leaves the page open with an empty star.
        #expect(await screen.tapBarButton("Remove from Favorites", settleFor: .milliseconds(800)))
        #expect(await screen.waitUntil { screen.contains("Add to Favorites") }, "\(screen.labels)")
        #expect(screen.contains("Customize Chart"), "\(screen.labels)")
        #expect(FavoriteCharts(data: defaults.data(forKey: FavoriteCharts.storageKey) ?? Data()).charts.isEmpty)

        // Back on the gallery, the chart is in All charts again.
        #expect(await screen.goBack())
        #expect(await screen.scroll(toShow: study.genericName), "\(screen.labels)")
        #expect(!screen.contains("Favorites"), "\(screen.labels)")
    }
}
