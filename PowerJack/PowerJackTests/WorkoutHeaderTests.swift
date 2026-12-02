import SwiftData
import SwiftUI
import Testing
@testable import PowerJack

@MainActor
@Suite(.serialized)
struct WorkoutHeaderTests {
    private let bench = Exercise(exerciseName: "Bench", exerciseEquipment: .barbell, primaryMuscleFocus: .chest)

    @Test("The pill always shows the name, and a rest timer takes the equipment's place")
    func headerStates() async throws {
        let view = WorkoutHeader(pages: [.exercise(bench)], pageScroll: ExercisePageScroll())
        let idle = try await HostedView(view)
        let equipment = Equipment.barbell.displayName
        #expect(idle.contains("Bench, \(equipment)"))
        idle.close()

        for remaining in [45.0, -1.0] {
            let now = Date.now
            let timer = WorkoutHeaderRest(period: RestPeriod(startedAt: now.addingTimeInterval(-60),
                endsAt: now.addingTimeInterval(remaining), exerciseName: "Bench", setNumber: 2, setCount: 3), onTap: {})
            let screen = try await HostedView(view.environment(\.workoutHeaderRest, timer))
            defer { screen.close() }
            let label = try #require(screen.labels.first { $0.contains(remaining > 0 ? "Rest " : "Start set") })
            #expect(label.contains("Bench"))
            // The timer takes the equipment's place.
            #expect(!label.contains(equipment))
        }
    }

    @Test("The pill width follows the swipe between exercise pages")
    func swipeWidthFollowsPages() async throws {
        let row = Exercise(exerciseName: "Row", exerciseEquipment: .dumbbell, primaryMuscleFocus: .back)
        let pages: [WorkoutPageHeader] = [.exercise(bench), .exercise(row)]
        let scroll = ExercisePageScroll()
        let screen = try await HostedView(WorkoutHeader(pages: pages, pageScroll: scroll))
        defer { screen.close() }
        let first = "Bench, \(Equipment.barbell.displayName)"
        let start = try #require(screen.frame(of: first)).width
        scroll.position = 1
        await screen.settle()
        let end = try #require(screen.frame(of: "Row, \(Equipment.dumbbell.displayName)")).width
        scroll.position = 0.5
        await screen.settle()
        let middle = try #require(screen.frame(of: first)).width
        #expect(abs(middle - (start + end) / 2) < 2)
    }

    @Test("A long name and three-digit heart rate fit in the toolbar slot", arguments: [
        "Chest Supported Dumbbell Row", String(repeating: "W", count: 30)
    ])
    func longExerciseTitle(name: String) async throws {
        let exercise = Exercise(exerciseName: name, exerciseEquipment: .dumbbell, primaryMuscleFocus: .back)
        let textProbe = TextTruncationProbe()
        let heartRate = WorkoutHeartRate.shared
        heartRate.receive([HeartRateSample(id: UUID(), date: .now, bpm: 118)])
        defer { heartRate.clear() }
        let screen = try await HostedView(
            WorkoutHeader(pages: [.exercise(exercise)], pageScroll: ExercisePageScroll(), showsHeartRate: true)
                .frame(width: 200)
                .textRenderer(textProbe)
        )
        defer { screen.close() }
        let pill = try #require(screen.frame(of: "\(name), Dumbbell, Heart rate, 118 beats per minute"))
        #expect(pill.width <= 201)
        #expect(abs(pill.midX - screen.window.bounds.midX) < 1)
        #expect(!textProbe.truncated.isEmpty)
        #expect(!textProbe.truncated.contains(true))
    }

    @Test("The pill keeps its size as the heart rate changes and drops out")
    func steadyAsHeartRateChanges() async throws {
        let heartRate = WorkoutHeartRate.shared
        defer { heartRate.clear() }
        let screen = try await HostedView(
            WorkoutHeader(pages: [.exercise(bench)], pageScroll: ExercisePageScroll(), showsHeartRate: true)
        )
        defer { screen.close() }
        let name = "Bench, \(Equipment.barbell.displayName)"

        func pill(_ bpm: Int?) async throws -> CGRect {
            await screen.settle()
            let label = [name, bpm.map { "Heart rate, \($0) beats per minute" }].compactMap(\.self).joined(separator: ", ")
            return try #require(screen.frame(of: label), "\(screen.labels)")
        }

        heartRate.receive([HeartRateSample(id: UUID(), date: .now, bpm: 61)])
        let low = try await pill(61)
        heartRate.receive([HeartRateSample(id: UUID(), date: .now, bpm: 199)])
        // The average moves on the next display tick.
        #expect(await screen.waitUntil(timeout: .seconds(3)) { heartRate.bpm == 130 })
        let high = try await pill(130)
        #expect(high == low)

        // Every reading expires at once: the slot stays, so the pill doesn't shrink.
        heartRate.clear()
        heartRate.receive([HeartRateSample(id: UUID(), date: .now.addingTimeInterval(-9.7), bpm: 140)])
        try await Task.sleep(for: .milliseconds(600))
        #expect(heartRate.bpm == nil)
        #expect(heartRate.hasReading)
        #expect(try await pill(nil) == low)
    }

    @Test("The pill stays centered on screen when the bars fade", arguments: [nil, 61.0, 142.0])
    func centeredWhenIdle(bpm: Double?) async throws {
        let (container, workout) = try makeStartedWorkout()

        let heartRate = WorkoutHeartRate.shared
        if let bpm { heartRate.receive([HeartRateSample(id: UUID(), date: .now, bpm: bpm)]) }
        defer { heartRate.clear() }
        UserDefaults.standard.set(true, forKey: AppSettings.Key.fadeIdleControls)
        defer { UserDefaults.standard.removeObject(forKey: AppSettings.Key.fadeIdleControls) }
        let idle = IdleControls()
        let screen = try await HostedView(
            NavigationStack {
                Color.clear.navigationDestination(isPresented: .constant(true)) { WorkoutDetailView(workout: workout) }
            }
            .environment(idle)
            .modelContainer(container)
        )
        defer { screen.close() }
        let label = ["Pull Up", Equipment.bodyweight.displayName, bpm.map { "Heart rate, \(Int($0)) beats per minute" }]
            .compactMap(\.self).joined(separator: ", ")
        let shown = try #require(screen.frame(of: label), "\(screen.labels)")
        #expect(await screen.waitUntil(timeout: .seconds(6)) { idle.isHidden })
        await screen.settle(.milliseconds(600))
        let faded = try #require(screen.frame(of: label))
        #expect(abs(shown.midX - screen.window.bounds.midX) < 1)
        #expect(abs(faded.midX - screen.window.bounds.midX) < 1)
    }

    @Test("With the fade setting off, the bars stay")
    func staysVisibleWhenFadeIsOff() async throws {
        let (container, workout) = try makeStartedWorkout()
        let idle = IdleControls()
        let screen = try await HostedView(
            NavigationStack {
                Color.clear.navigationDestination(isPresented: .constant(true)) { WorkoutDetailView(workout: workout) }
            }
            .environment(idle)
            .modelContainer(container)
        )
        defer { screen.close() }
        let faded = await screen.waitUntil(timeout: .seconds(5)) { idle.isHidden }
        #expect(!faded)
    }

    private func makeStartedWorkout() throws -> (ModelContainer, Workout) {
        let container = PowerJackSeed.makeInMemoryContainer()
        let context = container.mainContext
        let template = TemplateProgram(templateName: "Test", workoutsPerWeek: 1, templateMuscleFocus: [.back])
        let day = template.addTemplateWorkout()
        for name in ["Pull Up", "Chest Supported Dumbbell Row"] {
            let exercise = Exercise(exerciseName: name, exerciseEquipment: .bodyweight, primaryMuscleFocus: .back,
                                    minReps: 6, maxReps: 12)
            context.insert(exercise)
            day.addTemplateExercise(exercise: exercise)
        }
        context.insert(template)
        let program = Program(programLengthWeeks: 1, templateProgram: template)
        try context.insertAndSave(program)
        program.start()
        let workout = try #require(program.nextWorkout)
        workout.startAndCascade()
        try context.save()
        return (container, workout)
    }

    @Test("A superset member's pill names its superset before the equipment")
    func supersetLabel() async throws {
        let superset = WorkoutPageSuperset(letter: "A", color: .blue, partners: ["Row"])
        let screen = try await HostedView(
            WorkoutHeader(pages: [.exercise(bench, superset: superset)], pageScroll: ExercisePageScroll())
        )
        defer { screen.close() }
        #expect(screen.contains("Bench, Superset with Row, \(Equipment.barbell.displayName)"))
    }

    @Test("Review keeps its own title")
    func reviewHeader() async throws {
        let screen = try await HostedView(WorkoutHeader(pages: [.review], pageScroll: ExercisePageScroll()))
        defer { screen.close() }
        #expect(screen.contains("Review"))
    }
}
