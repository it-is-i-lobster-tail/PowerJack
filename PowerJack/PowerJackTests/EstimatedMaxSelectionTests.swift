import Foundation
import Testing
@testable import PowerJack

@MainActor
struct EstimatedMaxSelectionTests {
    @Test func selectingAWeekPlaysFeedback() {
        let week = Date(timeIntervalSince1970: 0)
        #expect(EstimatedMaxSelection.playsFeedback(from: nil, to: week))
    }

    @Test func movingToAnotherWeekPlaysFeedback() {
        let week = Date(timeIntervalSince1970: 0)
        let nextWeek = week.addingTimeInterval(7 * 24 * 60 * 60)
        #expect(EstimatedMaxSelection.playsFeedback(from: week, to: nextWeek))
    }

    @Test func stayingOnTheSameWeekDoesNotRepeatFeedback() {
        let week = Date(timeIntervalSince1970: 0)
        #expect(!EstimatedMaxSelection.playsFeedback(from: week, to: week))
    }

    @Test func clearingSelectionDoesNotPlayFeedback() {
        let week = Date(timeIntervalSince1970: 0)
        #expect(!EstimatedMaxSelection.playsFeedback(from: week, to: nil))
        #expect(!EstimatedMaxSelection.playsFeedback(from: nil, to: nil))
    }
}
