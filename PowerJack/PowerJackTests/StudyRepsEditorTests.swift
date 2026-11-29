import Testing

@testable import PowerJack

@MainActor
struct StudyRepsEditorTests {
    @Test("Chart rep targets stop at the app's rep limit")
    func repsRangeMatchesSetLimit() {
        #expect(StudyParameter.reps.range == 1...WorkoutSet.maxReps)
    }

    @Test("The wheel opens on the chosen reps, else the chart default, inside the rep limit")
    func wheelStart() {
        #expect(StudyRepsEditor.wheelStart(value: 8, defaultValue: 5) == 8)
        #expect(StudyRepsEditor.wheelStart(value: nil, defaultValue: 3) == 3)
        #expect(StudyRepsEditor.wheelStart(value: nil, defaultValue: nil) == 5)
        #expect(StudyRepsEditor.wheelStart(value: 80, defaultValue: 5) == WorkoutSet.maxReps)
        #expect(StudyRepsEditor.wheelStart(value: 0, defaultValue: 5) == 1)
    }
}
