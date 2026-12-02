//
//  StuckSheetTests.swift
//  PowerJackTests
//
//  The watch's check for a workout sheet that watchOS dropped instead of showing.
//

import Testing
@testable import PowerJack

struct StuckSheetTests {
    @Test("A sheet that's on screen is left alone")
    func shownSheetIsFine() {
        #expect(StuckSheet.check(requested: "feedback", shown: "feedback", menuIsUp: false) == .none)
    }

    @Test("A sheet asked for but never shown is asked for again")
    func droppedSheetRecovers() {
        #expect(StuckSheet.check(requested: "feedback", shown: nil, menuIsUp: false) == .recover)
    }

    @Test("With no sheet asked for, waiting questions are shown")
    func noSheetPresentsIfNeeded() {
        #expect(StuckSheet.check(requested: String?.none, shown: nil, menuIsUp: false) == .presentIfNeeded)
    }

    @Test("Nothing is done while the exercise menu is up")
    func menuOwnsTheScreen() {
        #expect(StuckSheet.check(requested: "feedback", shown: nil, menuIsUp: true) == .none)
        #expect(StuckSheet.check(requested: String?.none, shown: nil, menuIsUp: true) == .none)
    }
}
