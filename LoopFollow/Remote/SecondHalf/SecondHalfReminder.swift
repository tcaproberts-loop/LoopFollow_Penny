// LoopFollow
// SecondHalfReminder.swift

import UIKit
import UserNotifications

/// Keeps the pending second-half reminders and their local notifications.
/// Call it on the main thread.
final class SecondHalfReminder {
    static let shared = SecondHalfReminder()
    static let category = "second-half"

    private enum Action {
        static let review = "second-half-review"
        static let wait = "second-half-wait"
        static let skip = "second-half-skip"
    }

    private let storage = Storage.shared.secondHalfPlans
    private var center: UNUserNotificationCenter { .current() }

    private init() {}

    static var notificationCategory: UNNotificationCategory {
        UNNotificationCategory(
            identifier: category,
            actions: [
                UNNotificationAction(identifier: Action.review, title: "Review and send", options: .foreground),
                UNNotificationAction(identifier: Action.wait, title: "Wait 15 min", options: []),
                UNNotificationAction(identifier: Action.skip, title: "Skip", options: []),
            ],
            intentIdentifiers: [],
            options: []
        )
    }

    /// Saves the reminder and schedules its notification.
    func schedule(_ plan: SecondHalfPlan) {
        let kept = SecondHalfPlan.adding(plan, to: storage.value, now: Date())
        for old in storage.value where !kept.contains(where: { $0.id == old.id }) {
            clearNotification(old)
        }
        storage.value = kept
        LogManager.shared.log(category: .general, message: "Second half reminder set for \(plan.due)")

        NotificationAuthorization.requestIfNeeded { [weak self] in
            self?.addNotification(plan)
        }
    }

    func wait(_ plan: SecondHalfPlan) {
        clearNotification(plan)
        let later = plan.waiting(from: Date())
        storage.value = SecondHalfPlan.adding(later, to: storage.value, now: Date())
        addNotification(later)
    }

    /// Sent, but Loop can still refuse it: kept until the carbs show up in Nightscout.
    func markSent(_ plan: SecondHalfPlan, carbs: Double) {
        clearNotification(plan)
        guard let index = storage.value.firstIndex(where: { $0.id == plan.id }) else { return }
        storage.value[index].carbs = carbs
        storage.value[index].sentAt = Date()
        storage.value[index].due = min(plan.due, Date())
    }

    /// The send failed on the way out, but may have reached Loop: remembered for the next time the review opens.
    func markFailed(_ plan: SecondHalfPlan, carbs: Double) {
        guard let index = storage.value.firstIndex(where: { $0.id == plan.id }),
              storage.value[index].sentAt == nil
        else { return }
        storage.value[index].carbs = carbs
        storage.value[index].failedAt = Date()
    }

    /// Drops the plans whose second half is in the treatments that just loaded.
    func treatmentsLoaded(_ entries: [(date: TimeInterval, value: Double)]) {
        for plan in storage.value where plan.isConfirmed(in: entries) {
            remove(plan)
        }
    }

    /// Skipped or cancelled.
    func remove(_ plan: SecondHalfPlan) {
        clearNotification(plan)
        storage.value.removeAll { $0.id == plan.id }
    }

    /// Puts the pending notifications back after the alarms cleared every pending one.
    /// Adding a request with the same identifier replaces it, so this never doubles a reminder.
    func restoreNotifications() {
        for plan in storage.value where plan.due > Date() {
            addNotification(plan)
        }
    }

    /// True when `response` belongs to a second-half reminder and was handled here.
    func handle(_ response: UNNotificationResponse) -> Bool {
        let content = response.notification.request.content
        guard content.categoryIdentifier == Self.category else { return false }
        guard let plan = storage.value.first(where: { $0.notificationID == response.notification.request.identifier }),
              !plan.isExpired(now: Date())
        else { return true }

        switch response.actionIdentifier {
        case Action.wait:
            wait(plan)
        case Action.skip:
            remove(plan)
        case Action.review, UNNotificationDefaultActionIdentifier:
            openReview(plan)
        default:
            break
        }
        return true
    }

    /// Shows the review screen over whatever is on screen.
    private func openReview(_ plan: SecondHalfPlan) {
        guard let top = UIApplication.shared.topMost, top.presentingViewController != nil else {
            Observable.shared.secondHalfReview.set(plan)
            return
        }
        // Dismissing from the bottom of the stack closes every sheet above it.
        var base = top
        while let presenter = base.presentingViewController {
            base = presenter
        }
        Observable.shared.secondHalfReview.value = nil
        base.dismiss(animated: false) {
            Observable.shared.secondHalfReview.set(plan)
        }
    }

    private func addNotification(_ plan: SecondHalfPlan) {
        let content = UNMutableNotificationContent()
        content.title = "Pizza: second half?"
        content.body = "\(Int(plan.carbs)) g 🌮 is ready. First \(Int(plan.firstCarbs)) g was at \(plan.firstDate.formatted(date: .omitted, time: .shortened)). Tap to check glucose first."
        content.categoryIdentifier = Self.category
        content.sound = .default
        content.interruptionLevel = .timeSensitive

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, plan.due.timeIntervalSinceNow), repeats: false)
        center.add(UNNotificationRequest(identifier: plan.notificationID, content: content, trigger: trigger)) { error in
            if let error {
                LogManager.shared.log(category: .general, message: "Second half reminder failed: \(error.localizedDescription)")
            }
        }
    }

    private func clearNotification(_ plan: SecondHalfPlan) {
        center.removePendingNotificationRequests(withIdentifiers: [plan.notificationID])
        center.removeDeliveredNotifications(withIdentifiers: [plan.notificationID])
    }
}
