//
//  PowerJackAppDelegate.swift
//  PowerJack
//
//  Closing PowerJack, such as swiping it away in the app switcher, ends its Live Activity and the
//  watch's workout session, so nothing keeps showing a workout running. The workout itself stays in
//  progress, and both come back once PowerJack is opened and the workout carries on.
//
//  iOS only says it is closing an app that is still running. One it has already suspended in the
//  background is closed without a word; its Live Activity then stays until PowerJack next opens,
//  which brings it in line with the workout again.
//

import UIKit
import UserNotifications

final class PowerJackAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        WorkoutReminders.shared.registerCategory()
        return true
    }

    // iOS calls these on the main thread, and the completion handler must be called there too:
    // after a tap, iOS takes the app's snapshot inside it, which stops the app when done off the
    // main thread. So these stay on the main actor, without async versions, which call it from a
    // background thread.

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        defer { completionHandler() }
        let content = response.notification.request.content
        if content.categoryIdentifier == TravelNotices.category {
            WorkoutReminders.shared.opensProgramPage = true
            return
        }
        guard content.categoryIdentifier == WorkoutReminders.category,
              [UNNotificationDefaultActionIdentifier, WorkoutReminders.previewAction].contains(response.actionIdentifier),
              let id = content.userInfo[WorkoutReminders.workoutIDKey] as? String,
              let workoutID = UUID(uuidString: id) else { return }
        let highlight = content.userInfo[WorkoutReminders.highlightKey] as? Data
        WorkoutReminders.shared.open(workoutID: workoutID, highlightData: highlight)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let category = notification.request.content.categoryIdentifier
        completionHandler([WorkoutReminders.category, TravelNotices.category].contains(category) ? [.banner, .list, .sound] : [])
    }

    func applicationWillTerminate(_ application: UIApplication) {
        WorkoutMirroring.shared.endWatchWorkout()
        RestLiveActivityController.endBeforeClosing()
    }
}
