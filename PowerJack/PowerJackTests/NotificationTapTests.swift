import Foundation
import Testing
import UserNotifications
@testable import PowerJack

/// Tapping a notification once stopped the app: the async delegate method called iOS's completion
/// handler from a background thread, and iOS takes the app's snapshot inside that handler.
@MainActor
struct NotificationTapTests {
    @Test func tapCallsTheCompletionHandlerOnTheMainThreadAndOpensThePreview() throws {
        let workoutID = UUID()
        let response = try #require(Self.response(
            category: WorkoutReminders.category, userInfo: [WorkoutReminders.workoutIDKey: workoutID.uuidString]
        ))
        _ = WorkoutReminders.shared.takePreviewRequest()

        var calledOnMain: Bool?
        PowerJackAppDelegate().userNotificationCenter(.current(), didReceive: response) {
            calledOnMain = Thread.isMainThread
        }

        #expect(calledOnMain == true)
        #expect(WorkoutReminders.shared.takePreviewRequest()?.workoutID == workoutID)
    }

    @Test func tapOnAnotherNotificationStillCallsTheCompletionHandler() throws {
        let response = try #require(Self.response(category: "something-else", userInfo: [:]))
        _ = WorkoutReminders.shared.takePreviewRequest()

        var calledOnMain: Bool?
        PowerJackAppDelegate().userNotificationCenter(.current(), didReceive: response) {
            calledOnMain = Thread.isMainThread
        }

        #expect(calledOnMain == true)
        #expect(WorkoutReminders.shared.takePreviewRequest() == nil)
    }

    /// UNNotificationResponse has no public initializer; tests build one from its archived form.
    private static func response(category: String, userInfo: [String: Any]) -> UNNotificationResponse? {
        let content = UNMutableNotificationContent()
        content.categoryIdentifier = category
        content.userInfo = userInfo
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        let coder = ResponseCoder(values: [
            "date": Date.now,
            "request": request,
            "actionIdentifier": UNNotificationDefaultActionIdentifier,
        ])
        guard let notification = UNNotification(coder: coder) else { return nil }
        coder.values["notification"] = notification
        return UNNotificationResponse(coder: coder)
    }
}

private final class ResponseCoder: NSCoder {
    var values: [String: Any]
    init(values: [String: Any]) { self.values = values }
    override var allowsKeyedCoding: Bool { true }
    override func containsValue(forKey key: String) -> Bool { values[key] != nil }
    override func decodeObject(forKey key: String) -> Any? { values[key] }
    override func decodeObject(of classes: [AnyClass]?, forKey key: String) -> Any? { values[key] }
    override func decodeBool(forKey key: String) -> Bool { false }
    override func decodeInteger(forKey key: String) -> Int { 0 }
    override func decodeInt64(forKey key: String) -> Int64 { 0 }
    override func decodeDouble(forKey key: String) -> Double { 0 }
}
