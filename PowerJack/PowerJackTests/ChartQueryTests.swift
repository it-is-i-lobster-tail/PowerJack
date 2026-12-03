import Foundation
import Testing

@testable import PowerJack

/// The parser reads scope from the user's words. Each case is a phrase a lifter types and what it must mean.
@MainActor
struct ChartQueryTests {
    let history = ChartSearchFixture.history()
    typealias F = ChartSearchFixture

    private func query(_ text: String) -> ChartQuery { ChartQuery(text, history: history) }

    @Test("Lift names match logged exercises, preferring the closest name")
    func lifts() {
        #expect(query("bench progress").exerciseKeys == [F.bench.key], "bench means flat bench, not incline")
        #expect(query("incline bench").exerciseKeys == [F.incline.key])
        #expect(query("Bench presses this year").exerciseKeys == [F.bench.key])
        #expect(query("squats").exerciseKeys == [F.squat.key])
        #expect(query("cable curls").exerciseKeys == [F.curl.key])
        #expect(query("push-ups").exerciseKeys == [F.pushUp.key])
        #expect(query("push ups").exerciseKeys == [F.pushUp.key])
        let pair = query("compare squat and deadlift")
        #expect(pair.lifts.map(\.exerciseKeys) == [[F.squat.key], [F.deadlift.key]])
    }

    @Test("A half-typed last word completes to the logged lift it starts")
    func typingCompletesLifts() {
        #expect(query("ben").exerciseKeys == [F.bench.key])
        #expect(query("squ").exerciseKeys == [F.squat.key])
        #expect(query("How is my dead").exerciseKeys == [F.deadlift.key])
        #expect(query("bench prog").exerciseKeys == [F.bench.key], "only lift words complete")
        #expect(query("squat pr").intent == "pr", "two letters are too few to guess")
        #expect(query("b").isEmpty, "a lone letter isn't a search yet")
    }

    @Test("A muscle word inside a lift name stays part of the lift")
    func anatomyInsideNames() {
        let backSquat = query("back squat volume")
        #expect(backSquat.exerciseKeys == [F.squat.key])
        #expect(backSquat.muscles.isEmpty)
        let back = query("back volume")
        #expect(back.lifts.isEmpty)
        #expect(back.muscles == [.back])
    }

    @Test("Muscle groups and their everyday names")
    func muscles() {
        #expect(query("arms").muscles == [.biceps, .triceps])
        #expect(Set(query("legs strength").muscles) == Set(StudyHistory.legs))
        #expect(query("pecs").muscles == [.chest])
        #expect(query("upper body volume").muscleGroups.map(\.name) == ["upper body"])
        #expect(query("Which muscles have I neglected?").muscles == Muscle.allCases)
    }

    @Test("Dates read anywhere in the text, relative to today")
    func dates() {
        func asked(_ text: String) -> [String] { query(text).periods.map(\.label) }
        #expect(asked("upper body volume Oct") == ["October 2026"])
        #expect(asked("How many October sessions did I finish?") == ["October 2026"])
        #expect(asked("bench on Oct 12") == ["October 12, 2026"])
        #expect(asked("squat March 2025") == ["March 2025"])
        #expect(asked("records in 2025") == ["2025"])
        #expect(asked("this month") == ["November 2026"])
        #expect(asked("last year") == ["2025"])
        #expect(asked("yesterday") == ["November 24, 2026"])
        #expect(asked("volume in December") == ["December 2025"], "the most recent December")
        #expect(asked("may I see my squats").isEmpty, "may as a verb is not a month")
        #expect(asked("squats in May") == ["May 2026"])
        #expect(asked("sets in October versus November") == ["October 2026", "November 2026"])
        #expect(query("records in 2025").periods.first?.interval?.start == F.calendar.date(from: DateComponents(year: 2025)))
    }

    @Test("Charts get one of the five ranges: one named outright, else the smallest that reaches back to the dates")
    func ranges() {
        let cases: [(String, ChartRange?)] = [
            ("squat last week", .week), ("past week", .week), ("last 7 days", .week), ("yesterday", .week),
            ("bench past month", .month), ("last month", .month), ("this month", .month), ("last 2 weeks", .month),
            ("last 3 months", .threeMonths), ("past 3 months", .threeMonths), ("since September", .threeMonths),
            ("sets in October versus November", .threeMonths),
            ("this year", .yearToDate), ("ytd", .yearToDate), ("year to date", .yearToDate), ("in March", .yearToDate),
            ("all time", .all), ("squat all history", .all), ("2024", .all), ("last year", .all),
            ("squat", nil),
        ]
        for (text, range) in cases {
            #expect(query(text).range == range, "\(text)")
        }
        #expect(query("past month").periods.first?.label == "Last month", "a named range keeps its name")
    }

    @Test("Numbers with units become chart controls")
    func parameters() {
        #expect(query("Did I hit 3x5 at 185 lb?").parameters == [.sets: 3, .reps: 5, .load: 1850])
        #expect(query("squat 100 kg").parameters[.load] == WeightUnit.kilograms.tenthsPounds(from: 100))
        #expect(query("heaviest bench for 5 reps").parameters == [.reps: 5])
        #expect(query("workouts under 50 minutes").parameters == [.minutes: 50])
    }

    @Test("Scope words leave the intent, which is what ranks the charts")
    func intent() {
        #expect(query("Is my bench press getting stronger in October?").intent == "is my getting stronger in")
        #expect(query("arms October").intent.isEmpty)
    }

    @Test("A catalog lift with no logged sets is named, and stays in scope with nothing logged")
    func unloggedLift() {
        let front = query("front squat progress")
        #expect(front.unloggedLifts == ["Barbell Front Squat"])
        #expect(front.exerciseKeys.isEmpty)
        #expect(front.hasScope)
    }

    @Test("Lift words read as the exercise picker reads them: shorthand, typos and joined words")
    func pickerWords() {
        #expect(query("squatt").exerciseKeys == [F.squat.key], "one typo")
        #expect(query("pushups").exerciseKeys == [F.pushUp.key])
        #expect(query("military press").unloggedLifts == ["Barbell Overhead Press"])
        #expect(query("barbell bench press").exerciseKeys == [F.bench.key], "a full name is that lift")
    }

    @Test("Imported lifts are found by their shorthand, their FitNotes name and their PowerJack name")
    func importedLifts() {
        let imported = ChartSearchFixture.history(imported: ChartSearchFixture.imported())
        func query(_ text: String) -> ChartQuery { ChartQuery(text, history: imported) }
        let rdl = query("rdl e1rm")
        #expect(rdl.exerciseKeys == ["catalog:barbell-romanian-deadlift"])
        #expect(rdl.unloggedLifts.isEmpty)
        #expect(rdl.intent == "e1rm")
        #expect(query("hex bar volume").exerciseKeys == ["catalog:trap-bar-deadlift"])
        #expect(query("trap bar deadlift").exerciseKeys == ["catalog:trap-bar-deadlift"], "the PowerJack name")
        #expect(query("barbell romanian deadlift").exerciseKeys == ["catalog:barbell-romanian-deadlift"])
        #expect(query("deadlift").exerciseKeys == [F.deadlift.key], "the closest name in the family")
        #expect(query("bench").exerciseKeys == [F.bench.key], "imported lifts leave the rest alone")
    }

    /// Three imported sets of one lift, under its PowerJack key.
    private func importedSets(_ name: String, key: String) -> [ImportedSet] {
        (0..<3).map { order in
            let row = ImportedSet()
            row.sourceExercise = name
            row.exerciseName = name
            row.exerciseKey = key
            row.trainingDay = "2026-11-10"
            row.reps = 5
            row.weightTenthsPounds = 1850
            row.sourceOrder = order
            return row
        }
    }

    @Test("Front squat is the logged one when only the barbell front squat has sets")
    func frontSquatLoggedOnBarbell() {
        let history = ChartSearchFixture.history(imported: importedSets("Front Squat", key: "catalog:barbell-front-squat"))
        let front = ChartQuery("front squat progress", history: history)
        #expect(front.exerciseKeys == ["catalog:barbell-front-squat"])
        #expect(front.unloggedLifts.isEmpty)
    }

    @Test("Front squat is the logged one when only the Smith front squat has sets")
    func frontSquatLoggedOnSmith() {
        let history = ChartSearchFixture.history(imported: importedSets("Smith Front Squat", key: "catalog:smith-machine-front-squat"))
        let front = ChartQuery("front squat progress", history: history)
        #expect(front.exerciseKeys == ["catalog:smith-machine-front-squat"])
        #expect(front.unloggedLifts.isEmpty)
    }

    @Test("Joint words scope the logged lifts that do the movement, or else its muscles")
    func jointWords() {
        let imported = ChartSearchFixture.history(imported: ChartSearchFixture.imported())
        let rearDelts = ChartQuery("rear delt sets", history: imported)
        #expect(rearDelts.exerciseKeys == ["catalog:dumbbell-reverse-fly"])
        #expect(rearDelts.muscles.isEmpty)
        let unlogged = query("rear delts")
        #expect(unlogged.lifts.isEmpty)
        #expect(unlogged.muscles == [.shoulders])
        #expect(query("lat volume").muscles == [.back], "a lone muscle word stays a muscle group")
    }

    @Test("A query read from typed words knows which words each lift word came from")
    func querySources() {
        let query = ExerciseQuery(tokens: ["hex", "bar", "volume", "rdl"])
        #expect(query.words == ["trap", "bar", "volume", "rdl"])
        #expect(query.source(of: 0..<2) == 0..<2)
        #expect(query.source(of: 3..<4) == 3..<4)
        #expect(ExerciseQuery.words("Hex-Bar RDLs") == ["trap", "bar", "rdl"])
    }

    @Test("Questions ask the model. Short filters don't.")
    func questions() {
        for filter in ["", "arms", "legs strength", "upper body volume Oct", "press"] {
            #expect(!query(filter).isQuestion, "\(filter)")
        }
        for question in ["How often do I bench?", "Compare squat and deadlift", "did my squat go up", "bench?"] {
            #expect(query(question).isQuestion, "\(question)")
        }
    }
}
