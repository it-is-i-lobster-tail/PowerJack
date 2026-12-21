//
//  ExerciseStripTests.swift
//  PowerJackTests
//
//  The exercise strip under a workout follows the exercise on screen.
//

import SwiftData
import SwiftUI
import Testing
@testable import PowerJack

@MainActor
@Suite(.serialized)
struct ExerciseStripTests {
    private let container = PowerJackSeed.makeInMemoryContainer()
    private let router = ProgramsRouter()
    private static let exerciseCount = 6

    @Test("A new workout opens with the first exercise centered in the bottom strip")
    func firstExerciseStartsCentered() async throws {
        let (_, workout) = try makeStartedWorkout()
        let screen = try await HostedView(workoutScreen(workout))
        defer { screen.close() }

        let strip = try #require(await stripScrollView(in: screen))
        #expect(strip.convert(strip.bounds, to: screen.window).minY > screen.window.bounds.midY)
        #expect(await screen.waitUntil { isCardCentered(0, in: strip, screen: screen) }, "offset \(strip.contentOffset.x)")
    }

    @Test("The strip's cards go away on Review, so nothing sits over Finish Workout")
    func stripHidesOnReview() async throws {
        let (_, workout) = try makeStartedWorkout()
        let names = workout.workoutExercises.map { $0.exercise?.exerciseName ?? "" }
        let screen = try await HostedView(workoutScreen(workout))
        defer { screen.close() }

        let strip = try #require(await stripScrollView(in: screen))
        let pager = try #require(screen.horizontalScrollViews.first { $0 !== strip })
        #expect(await screen.waitUntil { isCardCentered(0, in: strip, screen: screen) })
        // Step along the strip the way a lifter would, ending on Review.
        for name in names.dropFirst() + ["Review"] {
            await screen.tap(name)
        }
        #expect(await screen.waitUntil { pagerPage(pager) == names.count })
        #expect(await screen.waitUntil { !isCardCentered("Review", in: strip, screen: screen) })
        // Finish Workout is the last row of the list, so it is clear once the list is scrolled to its end.
        await scrollReviewListToEnd(in: screen)
        #expect(screen.frame(of: "Finish Workout") != nil)
    }

    @Test("Resuming a workout mid-way scrolls the strip to the current exercise")
    func resumeScrollsStripToCurrentExercise() async throws {
        let (program, workout) = try makeStartedWorkout()
        // The first four are done, so the lifter resumes on the fifth.
        workout.workoutExercises.prefix(4).forEach { $0.skipRemainingSets() }
        try container.mainContext.save()
        #expect(workout.currentExerciseIndex == 4)

        // Back on the program's page, then Resume pushes the workout again.
        router.showDetailOnly(program)
        let screen = try await HostedView(programScreen())
        // Pop first, so nothing still on the stack reads the program after its container goes away.
        defer {
            router.popToRoot()
            screen.close()
        }
        router.showSession(program)

        let strip = try #require(await stripScrollView(in: screen))
        #expect(await screen.waitUntil { isCardCentered(4, in: strip, screen: screen) }, "offset \(strip.contentOffset.x)")
    }

    @Test("Start set returns to the exact exercise due next even with earlier exercises unfinished",
          arguments: [false, true])
    func timerReturnsToCurrentMember(superset: Bool) async throws {
        let (program, workout) = try makeStartedWorkout()
        let exercises = workout.workoutExercises
        let a = UUID()
        for member in exercises.prefix(2) { member.setSuperset(a) }
        let members = superset ? Array(exercises[3...4]) : [exercises[3]]
        if superset {
            let b = UUID()
            for member in members { member.setSuperset(b) }
            // Only the second partner has another warmup after their first round.
            members[0].removeLastSet(type: .warmup)
        }
        for member in members {
            member.completeSet(try #require(member.warmupSets.first))
        }
        #expect(workout.currentRest != nil)
        #expect(workout.currentSet?.workoutExercise === members.last)
        #expect(workout.currentExerciseIndex == (superset ? 4 : 3))
        let card = superset ? "Lift 5" : "Lift 4"

        // Opening the workout via the timer and tapping again from another page use the same destination.
        router.showDetailOnly(program)
        let screen = try await HostedView(programScreen())
        defer { router.popToRoot(); screen.close() }
        router.showCurrentExercise(of: program)
        let strip = try #require(await stripScrollView(in: screen))
        let pager = try #require(screen.horizontalScrollViews.first { $0 !== strip })
        #expect(await screen.waitUntil { isCardCentered(card, in: strip, screen: screen) })
        // Review is a page with no unfinished superset, so going there leaves the set due next alone.
        // The strip hides its cards on Review, so the pager shows where the lifter is.
        #expect(await screen.tap("Review"))
        let start = CGFloat(exercises.count) * pager.bounds.width
        try #require(await screen.waitUntil { abs(pager.contentOffset.x - start) < 1 })
        // Observe every offset so a short animation cannot finish between waitUntil polls.
        let target = CGFloat(workout.currentExerciseIndex) * pager.bounds.width
        var crossedOtherPages = false
        let observation = pager.observe(\.contentOffset, options: .new) { _, change in
            guard let x = change.newValue?.x else { return }
            if abs(x - start) > 1 && abs(x - target) > 1 { crossedOtherPages = true }
        }
        defer { observation.invalidate() }
        router.showCurrentExercise(of: program)
        #expect(await screen.waitUntil { isCardCentered(card, in: strip, screen: screen) })
        #expect(await screen.waitUntil { abs(pager.contentOffset.x - target) < 1 })
        #expect(!crossedOtherPages, "Returning from the timer should jump directly to the exercise")
    }

    @Test("A rest previews the timer exercise without losing the page for an ordinary resume",
          arguments: [false, true])
    func timerPreview(openTimer: Bool) async throws {
        let (program, workout) = try makeStartedWorkout()
        let exercises = workout.workoutExercises
        exercises[0].skipRemainingSets()
        let pull = exercises[2]
        pull.completeSet(try #require(pull.warmupSets.first))
        let rest = try #require(workout.currentRest)
        let phase = TestScenePhase()
        router.restore(activeProgram: program)
        let screen = try await HostedView(ProgramStack(router: router, phase: phase).modelContainer(container))
        defer { router.popToRoot(); screen.close() }
        let strip = try #require(await stripScrollView(in: screen))
        let pager = try #require(screen.horizontalScrollViews.first { $0 !== strip })
        func showing(_ index: Int) -> Bool {
            abs(pager.contentOffset.x - CGFloat(index) * pager.bounds.width) < 1 &&
                isCardCentered(index, in: strip, screen: screen)
        }
        try #require(await screen.tap("Lift 1"))
        try #require(await screen.waitUntil { showing(0) })
        phase.value = .background
        #expect(await screen.waitUntil { showing(2) })
        #expect(workout.currentRest == rest)
        phase.value = .inactive
        await screen.settle()
        #expect(showing(2))
        if openTimer { router.showCurrentExercise(of: program) }
        phase.value = .active
        #expect(await screen.waitUntil { showing(openTimer ? 2 : 0) })
        await screen.settle()
        #expect(showing(openTimer ? 2 : 0))
        #expect(workout.currentRest == rest)
    }

    @Test("Tapping strip cards quickly leaves the pager and the strip on the last tap")
    func fastChipTapsStayInSync() async throws {
        let (_, workout) = try makeStartedWorkout()
        let names = workout.workoutExercises.map { $0.exercise?.exerciseName ?? "" }
        let screen = try await HostedView(workoutScreen(workout))
        defer { screen.close() }

        // Each tap lands while the last one is still scrolling, back and forth.
        for index in [2, 1, 3, 2] {
            await screen.tap(names[index], settleFor: .milliseconds(40))
        }

        let strip = try #require(await stripScrollView(in: screen))
        let pager = try #require(screen.horizontalScrollViews.first { $0 !== strip })
        #expect(await screen.waitUntil { isCardCentered(2, in: strip, screen: screen) }, "strip offset \(strip.contentOffset.x)")
        #expect(await screen.waitUntil { pagerPage(pager) == 2 }, "pager page \(pagerPage(pager))")
    }

    @Test("Half a swipe moves the strip half a card")
    func stripFollowsTheSwipe() async throws {
        let (_, workout) = try makeStartedWorkout()
        let screen = try await HostedView(workoutScreen(workout))
        defer { screen.close() }

        let strip = try #require(await stripScrollView(in: screen))
        let pager = try #require(screen.horizontalScrollViews.first { $0 !== strip })
        #expect(await screen.waitUntil { isCardCentered(0, in: strip, screen: screen) })

        // Hold the pages halfway between the first and second exercise, as a finger would.
        pager.setContentOffset(CGPoint(x: pager.bounds.width / 2, y: 0), animated: false)

        #expect(await screen.waitUntil { isMidway(between: "Lift 1", and: "Lift 2", in: strip, screen: screen) }, "offset \(strip.contentOffset.x)")
    }

    @Test("A card looks fully selected on its page, half way between two pages, and plain a page away")
    func cardFocusFollowsThePages() {
        #expect(ExercisePreviewStrip.focus(ofCard: 1, pagePosition: 1) == 1)
        #expect(ExercisePreviewStrip.focus(ofCard: 1, pagePosition: 0.5) == 0.5)
        #expect(ExercisePreviewStrip.focus(ofCard: 1, pagePosition: 1.5) == 0.5)
        #expect(ExercisePreviewStrip.focus(ofCard: 1, pagePosition: 0) == 0)
        #expect(ExercisePreviewStrip.focus(ofCard: 1, pagePosition: 3) == 0)
    }

    @Test("An idle page swipe reveals the incoming edge and unwinds when reversed")
    func swipeRevealFollowsFinger() {
        let scroll = ExercisePageScroll()
        scroll.swipeStartPage = 1
        for offset in [0.25, 0.6, 0.25, 0, -0.4, -1, 0, 1] {
            scroll.position = 1 + offset
            #expect(abs(scroll.swipeOffset(lastPage: 2) - offset) < 0.001)
        }
        // Rubber-banding at either end has no incoming page.
        scroll.swipeStartPage = 0
        scroll.position = -0.2
        #expect(scroll.swipeOffset(lastPage: 2) == 0)
        scroll.swipeStartPage = 2
        scroll.position = 2.2
        #expect(scroll.swipeOffset(lastPage: 2) == 0)
        scroll.swipeStartPage = nil
        scroll.position = 1.5
        #expect(scroll.swipeOffset(lastPage: 2) == 0)
    }

    @Test("Scrubbing halfway moves the workout before the strip settles")
    func stripScrubsThePager() async throws {
        let (_, workout) = try makeStartedWorkout()
        let scroll = ExercisePageScroll()
        let screen = try await HostedView(ScrubScreen(workout: workout, scroll: scroll).modelContainer(container))
        defer { screen.close() }
        let strip = try #require(await stripScrollView(in: screen))
        let pager = try #require(screen.horizontalScrollViews.first { $0 !== strip })
        #expect(await screen.waitUntil { isCardCentered(0, in: strip, screen: screen) })
        let cards = try cardFrames(["Lift 1", "Lift 2"], in: strip, screen: screen)
        let halfCard = (cards[1].midX - cards[0].midX) / 2

        // Hold the strip between snap targets, before any change to the selected index.
        scroll.isDrivenByStrip = true
        scroll.stripPhase = .interacting
        await screen.settle()
        strip.setContentOffset(CGPoint(x: strip.contentOffset.x + halfCard, y: 0), animated: false)
        #expect(await screen.waitUntil {
            abs(pager.contentOffset.x - pager.bounds.width / 2) < 2 && abs(scroll.position - 0.5) < 0.01
        })
    }

    @Test("A card's name grows smoothly from caption size a page away to callout size on its page")
    func nameSizeFollowsThePages() {
        let resting = ExercisePreviewStrip.textScale(focus: 0, dynamicTypeSize: .large)
        #expect(abs(resting - 12.0 / 16.0) < 0.001)
        #expect(ExercisePreviewStrip.textScale(focus: 1, dynamicTypeSize: .large) == 1)

        // Every small step of a swipe changes the size a little, never a jump.
        let steps = stride(from: 0.0, through: 1.0, by: 0.05).map { ExercisePreviewStrip.textScale(focus: $0, dynamicTypeSize: .large) }
        for (smaller, bigger) in zip(steps, steps.dropFirst()) {
            #expect(bigger > smaller)
            #expect(bigger - smaller < 0.02)
        }

        // Past the strip's Dynamic Type cap, the name stops changing.
        #expect(ExercisePreviewStrip.textScale(focus: 0, dynamicTypeSize: .accessibility5)
            == ExercisePreviewStrip.textScale(focus: 0, dynamicTypeSize: .xxxLarge))
    }

    @Test("Long names fit in focused and neighboring cards", arguments: [DynamicTypeSize.large, .xxxLarge])
    func fullPreviewNames(size: DynamicTypeSize) async throws {
        let (_, workout) = try makeStartedWorkout()
        let exercises = workout.workoutExercises
        exercises[0].exercise?.exerciseName = "Chest Supported Dumbbell Row"
        exercises[1].exercise?.exerciseName = String(repeating: "W", count: 30)
        exercises[1].skipRemainingSets()
        let scroll = ExercisePageScroll()
        let textProbe = TextTruncationProbe()
        let screen = try await HostedView(
            ExercisePreviewStrip(workoutExercises: Array(exercises.prefix(3)),
                                 screenWidth: 320, pageScroll: scroll, selectedExerciseIndex: .constant(0))
                .frame(width: 320)
                .environment(\.dynamicTypeSize, size)
                .textRenderer(textProbe)
        )
        defer { screen.close() }
        for position in [0.0, 0.5, 1, 2] {
            scroll.position = position
            await screen.settle()
            #expect(textProbe.truncated.count >= 2)
            #expect(!textProbe.truncated.contains(true))
        }
    }

    @Test("Members of two- and three-exercise supersets have individual cards, pages and Review links")
    func supersetMemberPages() async throws {
        let (_, workout) = try makeStartedWorkout()
        let exercises = workout.workoutExercises
        let a = UUID(), b = UUID()
        for member in exercises[1...3] { member.setSuperset(a) }
        for member in exercises[4...5] { member.setSuperset(b) }
        let screen = try await HostedView(workoutScreen(workout))
        defer { screen.close() }
        let strip = try #require(await stripScrollView(in: screen))
        let pager = try #require(screen.horizontalScrollViews.first { $0 !== strip })
        for index in 1..<exercises.count {
            let member = exercises[index]
            let name = try #require(member.shownExercise?.exerciseName)
            #expect(await screen.tap(name))
            #expect(await screen.waitUntil { isCardCentered(name, in: strip, screen: screen) && pagerPage(pager) == index })
            let partners = member.supersetPartners.compactMap { $0.shownExercise?.exerciseName }
            // The header pill names the superset, with every partner for VoiceOver.
            let superset = SupersetStyle.fullLabel(partners: partners)
            #expect(screen.labels.contains { $0.contains(superset) })
        }
        #expect(await screen.tap("Review"))
        #expect(await screen.waitUntil { pagerPage(pager) == exercises.count })
        let row = try #require(screen.label(startingWith: "Lift 3,"))
        #expect(await screen.tap(row))
        #expect(await screen.waitUntil { isCardCentered("Lift 3", in: strip, screen: screen) && pagerPage(pager) == 2 })
    }

    @Test("Checking a set pages horizontally to the next superset member")
    func followsNextMember() async throws {
        let (_, workout) = try makeStartedWorkout()
        let pair = Array(workout.workoutExercises.prefix(2))
        let groupID = UUID()
        for exercise in pair { exercise.setSuperset(groupID) }
        let screen = try await HostedView(workoutScreen(workout))
        defer { screen.close() }
        let strip = try #require(await stripScrollView(in: screen))
        let pager = try #require(screen.horizontalScrollViews.first { $0 !== strip })
        #expect(await screen.waitUntil { isCardCentered(0, in: strip, screen: screen) })
        let current = try #require(workout.currentSet)
        current.workoutExercise.completeSet(current.workoutSet)
        #expect(workout.currentSet?.workoutExercise === pair[1])
        #expect(await screen.waitUntil { isCardCentered(1, in: strip, screen: screen) && pagerPage(pager) == 1 })
    }

    @Test("Jumping to an unfinished superset updates the Live Activity and pages to its partner after logging")
    func jumpToLaterSuperset() async throws {
        let (_, workout) = try makeStartedWorkout()
        let exercises = workout.workoutExercises
        let firstGroup = UUID(), laterGroup = UUID()
        for member in exercises.prefix(2) { member.setSuperset(firstGroup) }
        for member in exercises[2...3] { member.setSuperset(laterGroup) }
        let selectedSet = try #require(exercises[2].warmupSets.first)
        selectedSet.weightTenthsPounds = 450
        selectedSet.reps = 8
        let screen = try await HostedView(workoutScreen(workout))
        defer { screen.close() }
        let strip = try #require(await stripScrollView(in: screen))
        let pager = try #require(screen.horizontalScrollViews.first { $0 !== strip })
        try #require(await screen.tap("Lift 3"))
        try #require(await screen.waitUntil { isCardCentered(2, in: strip, screen: screen) && pagerPage(pager) == 2 })
        let selected = try #require(workout.activityState())
        #expect(selected.exerciseOrder == exercises[2].order)
        #expect(selected.setOrder == selectedSet.order)

        try #require(await screen.tap("Warmup 1"), "\(screen.labels)")
        try #require(selectedSet.status == .complete)
        let followed = await screen.waitUntil { isCardCentered(3, in: strip, screen: screen) && pagerPage(pager) == 3 }
        let partner = try #require(workout.activityState())
        #expect(followed, "Pager stayed on page \(pagerPage(pager))")
        #expect(partner.exerciseOrder == exercises[3].order)
        #expect(exercises.prefix(2).allSatisfy { $0.workoutSets.allSatisfy { $0.status == .active } })
    }

    // MARK: Helpers

    private func workoutScreen(_ workout: Workout) -> some View {
        NavigationStack {
            WorkoutDetailView(workout: workout)
        }
        .modelContainer(container)
    }

    private func programScreen() -> some View {
        ProgramStack(router: router)
            .modelContainer(container)
    }

    /// Scrolls the Review list as far as a finger could: its end may be hidden under the strip
    /// (the bottom inset) even when the list is shorter than the screen.
    private func scrollReviewListToEnd(in screen: HostedView) async {
        func lists(in view: UIView) -> [UIScrollView] {
            var found = view.subviews.flatMap(lists)
            if let list = view as? UIScrollView,
               view is UICollectionView || view is UITableView,
               list.contentSize.width <= list.bounds.width + 1 {
                found.append(list)
            }
            return found
        }
        for list in lists(in: screen.window) {
            let insets = list.adjustedContentInset
            let end = max(list.contentSize.height + insets.bottom - list.bounds.height, -insets.top)
            list.setContentOffset(CGPoint(x: list.contentOffset.x, y: end), animated: false)
        }
        await screen.settle()
    }

    /// The strip is the short sideways scroller under the pager.
    private func stripScrollView(in screen: HostedView) async -> UIScrollView? {
        await screen.waitUntil { screen.horizontalScrollViews.count == 2 }
        return screen.horizontalScrollViews.min { $0.bounds.height < $1.bounds.height }
    }

    /// The card sits in the middle of the strip, within a few points.
    private func isCardCentered(_ index: Int, in strip: UIScrollView, screen: HostedView) -> Bool {
        isCardCentered("Lift \(index + 1)", in: strip, screen: screen)
    }

    private func isCardCentered(_ name: String, in strip: UIScrollView, screen: HostedView) -> Bool {
        let stripFrame = strip.convert(strip.bounds, to: nil)
        // The page title shows the same name, so take the one inside the strip.
        guard let card = screen.frames(of: name).first(where: { stripFrame.contains(CGPoint(x: $0.midX, y: $0.midY)) }) else {
            return false
        }
        return abs(card.midX - stripFrame.midX) < 2
    }

    /// The strip's middle falls halfway between the two cards.
    private func isMidway(between first: String, and second: String, in strip: UIScrollView, screen: HostedView) -> Bool {
        guard let frames = try? cardFrames([first, second], in: strip, screen: screen) else { return false }
        let stripFrame = strip.convert(strip.bounds, to: nil)
        return abs((frames[0].midX + frames[1].midX) / 2 - stripFrame.midX) < 2
    }

    /// The cards with these names inside the strip, not the page titles with the same names.
    private func cardFrames(_ names: [String], in strip: UIScrollView, screen: HostedView) throws -> [CGRect] {
        let stripFrame = strip.convert(strip.bounds, to: nil)
        return try names.map { name in
            try #require(screen.frames(of: name).first { stripFrame.contains(CGPoint(x: $0.midX, y: $0.midY)) })
        }
    }

    private func pagerPage(_ pager: UIScrollView) -> Int {
        Int((pager.contentOffset.x / pager.bounds.width).rounded())
    }

    private func makeStartedWorkout() throws -> (Program, Workout) {
        let context = container.mainContext
        let template = TemplateProgram(templateName: "Test", workoutsPerWeek: 1, templateMuscleFocus: [.chest])
        let day = template.addTemplateWorkout()
        for number in 1...Self.exerciseCount {
            let exercise = Exercise(
                exerciseName: "Lift \(number)",
                exerciseEquipment: .barbell,
                primaryMuscleFocus: .chest,
                minReps: 6,
                maxReps: 12
            )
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
        return (program, workout)
    }
}

@Observable
private final class TestScenePhase {
    var value: ScenePhase = .active
}

private struct ProgramStack: View {

    @Bindable var router: ProgramsRouter
    var phase = TestScenePhase()

    var body: some View {
        NavigationStack(path: $router.path) {
            Color.clear
                .programRouteDestinations()
        }
        .environment(router)
        .environment(\.scenePhase, phase.value)
    }
}

private struct ScrubScreen: View {
    let workout: Workout
    let scroll: ExercisePageScroll
    @FocusState private var field: FocusedSetField?

    var body: some View {
        GeometryReader { geometry in
            WorkoutDetailContent(screenWidth: geometry.size.width, topInset: 0,
                                 workoutExercises: workout.workoutExercises, selectedExerciseIndex: .constant(0),
                                 focusedSetField: $field, onExerciseSetsDone: { _ in }, pageScroll: scroll)
        }
    }
}
