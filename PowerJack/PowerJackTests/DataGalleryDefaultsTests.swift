import Foundation
import Testing

@testable import PowerJack

/// The gallery names each chart the same way every time, hides charts with no data, and fills
/// charts the lifter never set up with a lift or muscle they train.
@MainActor
struct DataGalleryDefaultsTests {
    private static let calendar = ChartSearchFixture.calendar
    private static let today = ChartSearchFixture.today
    private static let squat = "imported:barbell-squat"
    private static let curl = "imported:dumbbell-curl"
    private static let row = "imported:dumbbell-row"

    /// Imported sets only: no back squat, bench press or cable curl, and nothing PowerJack alone logs.
    private func importedHistory(squatLoads: [Int] = [2250, 2250, 2250, 2350], rows: Int = 0) -> StudyHistory {
        var sessions: [StudySession] = []
        func add(_ key: String, _ name: String, _ muscle: Muscle, load: Int, daysAgo: Int) {
            let date = Self.calendar.date(byAdding: .day, value: -daysAgo, to: Self.today)!
            let sets = Array(repeating: StudySet(reps: 5, load: load, status: .complete), count: 3)
            sessions.append(StudySession(date: date, workout: "w\(daysAgo)", routine: "Imported", finished: true,
                                         slot: sessions.count, superset: false, key: key, name: name,
                                         primary: muscle, loaded: true, sets: sets))
        }
        for (index, load) in squatLoads.enumerated() {
            add(Self.squat, "Barbell Squat", .quads, load: load, daysAgo: 10 + index * 7)
            add(Self.curl, "Dumbbell Curl", .biceps, load: 300, daysAgo: 11 + index * 7)
        }
        for index in 0..<rows { add(Self.row, "Dumbbell Row", .back, load: 700, daysAgo: 12 + index * 7) }
        var parts = HistoryParts()
        parts.imported = sessions
        return StudyHistory(parts: parts, unit: .pounds, today: Self.today, calendar: Self.calendar)
    }

    @Test("Gallery tiles keep a chart's fixed name whatever it shows. Searches name what they show")
    func fixedNames() {
        let history = importedHistory()
        let custom = history.result(for: .records, options: StudyOptions(range: .yearToDate, exerciseKeys: [Self.squat]))
        #expect(custom.galleryName(fixed: true) == TrainingStudy.records.genericName)
        #expect(custom.galleryAccessibilityName(fixed: true) == TrainingStudy.records.genericName)
        #expect(custom.galleryName(fixed: false) == custom.galleryCaption)
        #expect(custom.galleryName(fixed: false) != TrainingStudy.records.genericName)
    }

    @Test("The gallery hides empty charts. A search lists them apart, each with its reason")
    func emptyCharts() {
        let history = importedHistory()
        let gallery = ChartSearch.gallery(history: history, saved: SavedStudyViews(data: Data()),
                                          interest: ChartInterest())
        let plain = GalleryLayout(results: gallery, searching: false, showsAll: false, limit: 6)
        #expect(!plain.shown.isEmpty && plain.empty.isEmpty)
        #expect(plain.shown.allSatisfy { $0.result.figure != nil })

        let searched = GalleryLayout(results: gallery, searching: true, showsAll: false, limit: 6)
        #expect(searched.shown.count <= 6)

        let none = StudyHistory(parts: HistoryParts(), unit: .pounds, today: Self.today, calendar: Self.calendar)
        let blank = ChartSearch.gallery(history: none, saved: SavedStudyViews(data: Data()), interest: ChartInterest())
        #expect(GalleryLayout(results: blank, searching: false, showsAll: false, limit: 6).shown.isEmpty)
        let listed = GalleryLayout(results: blank, searching: true, showsAll: true, limit: 6).empty
        #expect(!listed.isEmpty)
        #expect(listed.allSatisfy { $0.result.figure == nil && !$0.result.emptyReason.isEmpty })
    }

    @Test("All charts leaves out Records. A search can still show it")
    func recordsLeftOutOfAllCharts() {
        let history = importedHistory()
        let gallery = ChartSearch.gallery(history: history, saved: SavedStudyViews(data: Data()), interest: ChartInterest())
        #expect(!gallery.cards.contains { $0.id.study == .records })
        let searched = ChartSearch.results(for: ChartQuery("heaviest squat for 5 reps", history: history), history: history,
                                           saved: SavedStudyViews(data: Data()))
        #expect(searched.cards.contains { $0.id.study == .records })
    }

    @Test("A starred chart shows only in Favorites. Unstarring puts it back. A search still lists it")
    func favoritesNotRepeated() throws {
        let history = importedHistory()
        let gallery = ChartSearch.gallery(history: history, saved: SavedStudyViews(data: Data()),
                                          interest: ChartInterest())
        let all = GalleryLayout(results: gallery, searching: false, showsAll: false, limit: 6)
        let starred = try #require(all.shown.first).id.study

        // A favorite with other choices than the gallery tile, such as one lift or another range, still counts.
        let favorites = try FavoriteCharts(data: Data())
            .toggling(starred, options: StudyOptions(range: .yearToDate, exerciseKeys: [Self.squat]), name: "Starred")
        let studies = Set(FavoriteCharts(data: favorites).charts.map(\.study))
        let moved = GalleryLayout(results: gallery, searching: false, showsAll: false, limit: 6, favorites: studies)
        #expect(!moved.shown.contains { $0.id.study == starred })
        #expect(moved.shown.count == all.shown.count - 1)

        let unstarred = GalleryLayout(results: gallery, searching: false, showsAll: false, limit: 6, favorites: [])
        #expect(unstarred.shown.map(\.id) == all.shown.map(\.id))

        let searched = GalleryLayout(results: gallery, searching: true, showsAll: true, limit: 6, favorites: studies)
        #expect(searched.shown.contains { $0.id.study == starred })
    }

    @Test("Records open on a lift the lifter trains, with no back squat logged")
    func picksLoggedLift() {
        let history = importedHistory()
        let options = ChartDefaults(history: history, interest: ChartInterest()).options(for: .records)
        #expect(options.exerciseKeys.first.map { [Self.squat, Self.curl].contains($0) } == true)
        #expect(history.result(for: .records, options: options).figure != nil)
        #expect(history.result(for: .records).figure != nil, "the plain chart uses the most-trained lift")
    }

    @Test("A chart that already shows data keeps its plain options")
    func keepsPlainDefault() {
        let history = importedHistory()
        #expect(history.result(for: .weeklySets).figure != nil)
        #expect(ChartDefaults(history: history, interest: ChartInterest()).options(for: .weeklySets) == StudyOptions())
    }

    @Test("A saved view always wins over the automatic pick")
    func savedViewWins() throws {
        let history = importedHistory()
        let saved = StudyOptions(range: .week)
        let data = try SavedStudyViews(data: Data()).saving(saved, for: .weeklySets)
        let gallery = ChartSearch.gallery(history: history, saved: SavedStudyViews(data: data), interest: ChartInterest())
        #expect(gallery.cards.first { $0.id.study == .weeklySets }?.options == saved)
        #expect(gallery.cards.first { $0.id.study == .repRanges }?.options == StudyOptions())
    }

    @Test("Lifts the lifter looks at come first, ahead of lifts trained more often")
    func prefersInterest() {
        let history = importedHistory(rows: 2)
        let plain = ChartDefaults(history: history, interest: ChartInterest()).options(for: .records)
        #expect(plain.exerciseKeys.first != Self.row)
        let interest = ChartInterest().noting(lifts: [Self.row], muscles: [], now: Self.today)
        let picked = ChartDefaults(history: history, interest: interest).options(for: .records)
        #expect(picked.exerciseKeys == [Self.row])
    }

    @Test("The gallery's pick follows new interest without waiting for new sets")
    func pickFollowsInterest() {
        let history = importedHistory(rows: 2)
        let cache = ChartResultCache()
        #expect(cache.defaultOptions(for: .records, in: history, interest: ChartInterest()).exerciseKeys != [Self.row])
        let interest = ChartInterest().noting(lifts: [Self.row], muscles: [], now: Self.today)
        #expect(cache.defaultOptions(for: .records, in: history, interest: interest).exerciseKeys == [Self.row])
    }

    @Test("Interest halves every 30 days and adds up")
    func interestDecay() {
        let start = Self.today
        let later = start.addingTimeInterval(30 * 86_400)
        var interest = ChartInterest().noting(lifts: ["a"], muscles: [.quads], now: start)
        #expect(abs(interest.score(lift: "a", now: later) - 0.5) < 0.001)
        #expect(abs(interest.score(muscle: .quads, now: later) - 0.5) < 0.001)
        interest = interest.noting(lifts: ["a"], muscles: [], now: later)
        #expect(abs(interest.score(lift: "a", now: later) - 1.5) < 0.001)
        #expect(ChartInterest(data: interest.encoded) == interest)
    }

    @Test("Missing, garbage or other-version interest reads as empty", arguments: [
        Data(), Data("not json".utf8), Data("[1]".utf8), Data(#"{"version": 2, "lifts": {}, "muscles": {}}"#.utf8),
        Data(#"{"lifts": {}, "muscles": {}}"#.utf8),
    ])
    func unreadableInterest(data: Data) {
        #expect(ChartInterest(data: data) == ChartInterest())
    }

    @Test("Chart names use title case and keep small words, numbers and units as written")
    func titleCase() {
        #expect("weekly set credits for legs".chartTitleCased == "Weekly Set Credits for Legs")
        #expect("the change in reps across two lifts".chartTitleCased == "The Change in Reps across Two Lifts")
        #expect("opening-set reps at a fixed load · 185 lb".chartTitleCased == "Opening-Set Reps at a Fixed Load · 185 lb")
        #expect("estimated 1RM for quads/hamstrings, 2026".chartTitleCased == "Estimated 1RM for Quads/Hamstrings, 2026")
        #expect("5-rep records vs RIR".chartTitleCased == "5-Rep Records vs RIR")
        for study in TrainingStudy.allCases {
            #expect(study.genericName == study.genericName.chartTitleCased)
        }
    }
}
