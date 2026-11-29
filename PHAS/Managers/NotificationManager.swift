import UserNotifications
import CoreData
import SwiftUI

/// Local notifications only (no network). SR-04: gait alerts always advise a professional.
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()
    private let center = UNUserNotificationCenter.current()
    private let sleepReminderID = "phas.sleep.reminder"
    private let lastGaitAlertKey = "lastGaitAlertDate"

    func configure() { center.delegate = self }

    // Show banners even while the app is open
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification,
                                withCompletionHandler h: @escaping (UNNotificationPresentationOptions) -> Void) {
        h([.banner, .sound, .list])
    }

    func sendGaitAnomaly(title: String, detail: String) {
        // throttle: one gait alert per 30 minutes
        if let last = UserDefaults.standard.object(forKey: lastGaitAlertKey) as? Date,
           Date().timeIntervalSince(last) < 1800 { return }
        UserDefaults.standard.set(Date(), forKey: lastGaitAlertKey)

        let body = detail + " If this keeps happening, please consult a healthcare professional."
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body; content.sound = .default
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))

        DispatchQueue.main.async {
            HealthRepository(context: PersistenceController.shared.container.viewContext)
                .logAlert(title: title, message: body, type: "gait")
        }
    }

    /// "All normal" good-news notification, at most once per day.
    func sendGaitNormal(score: Double, walks: Int) {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let day = f.string(from: Date())
        if UserDefaults.standard.string(forKey: "lastGaitNormalDay") == day { return }
        UserDefaults.standard.set(day, forKey: "lastGaitNormalDay")
        let content = UNMutableNotificationContent()
        content.title = "Gait check: all normal ✓"
        content.body = "Your walking looks healthy today — gait score \(Int(score))/100 from \(walks) walk(s)."
        content.sound = .default
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// Daily step goal reached (once a day).
    func sendGoalReached(steps: Int, goal: Int) {
        guard once(key: "lastGoalReachedDay") else { return }
        push(title: "Daily step goal reached 🎉", body: "You have walked \(steps) steps today — goal \(goal). Great job!")
    }

    /// 60 minutes without moving (at most every 2 hours, 3 times a day).
    func sendInactivity() {
        let d = UserDefaults.standard
        if let last = d.object(forKey: "lastInactivityAlert") as? Date, Date().timeIntervalSince(last) < 2 * 3600 { return }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let day = f.string(from: Date())
        let count = d.string(forKey: "inactivityDay") == day ? d.integer(forKey: "inactivityCount") : 0
        guard count < 3 else { return }
        d.set(day, forKey: "inactivityDay"); d.set(count + 1, forKey: "inactivityCount"); d.set(Date(), forKey: "lastInactivityAlert")
        push(title: "Time to move", body: "No movement for over an hour. Stand up and walk for a few minutes.")
    }

    func sendPattern(_ label: String) {
        push(title: "New health pattern", body: label)
    }

    func sendSleepEstimate(hours: Double) {
        push(title: "Last night's sleep (estimated)", body: String(format: "PHAS was not running, so about %.1f h of sleep was estimated from your iPhone's motion.", hours))
    }

    private func once(key: String) -> Bool {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let day = f.string(from: Date())
        if UserDefaults.standard.string(forKey: key) == day { return false }
        UserDefaults.standard.set(day, forKey: key)
        return true
    }

    private func push(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body; content.sound = .default
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    func scheduleSleepReminder(startMinutes: Int) {
        cancelSleepReminder()
        let content = UNMutableNotificationContent()
        content.title = "Time to wind down 🌙"
        content.body = "Open PHAS and leave it running (phone on charge, on the bed or nightstand) so sleep monitoring can start."
        content.sound = .default
        var comps = DateComponents(); comps.hour = startMinutes / 60; comps.minute = startMinutes % 60
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        center.add(UNNotificationRequest(identifier: sleepReminderID, content: content, trigger: trigger))
    }

    func cancelSleepReminder() { center.removePendingNotificationRequests(withIdentifiers: [sleepReminderID]) }

    func sendSleepSummary(score: Double, category: String) {
        let content = UNMutableNotificationContent()
        content.title = "Good morning — sleep report ready"
        content.body = "Sleep environment: \(category) · score \(Int(score))/100."
        content.sound = .default
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}
