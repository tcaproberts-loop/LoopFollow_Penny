// LoopFollow
// SecondHalfPlan.swift

import Foundation

/// The second part of a slow meal such as pizza: carbs to look at again some time after the first entry was sent.
/// It is only a reminder. Nothing is sent until someone taps Send on the review screen.
struct SecondHalfPlan: Codable, Equatable, Identifiable {
    static let pizza = "🍕"
    static let defaultCarbs = 30.0
    static let defaultMinutes = 120
    static let waitInterval: TimeInterval = 15 * 60
    /// An unanswered reminder is dropped this long after it was due.
    static let expiry: TimeInterval = 3 * 3600
    /// The same first entry sent again within this time, as after a rejected command, replaces its reminder.
    static let resendWindow: TimeInterval = 15 * 60

    let id: UUID
    let firstCarbs: Double
    let firstDate: Date
    var carbs: Double
    var due: Date

    init(id: UUID = UUID(), firstCarbs: Double, firstDate: Date, carbs: Double, due: Date) {
        self.id = id
        self.firstCarbs = firstCarbs
        self.firstDate = firstDate
        self.carbs = carbs
        self.due = due
    }

    var notificationID: String { "second-half-\(id.uuidString)" }

    func isExpired(now: Date) -> Bool {
        now.timeIntervalSince(due) > Self.expiry
    }

    func waiting(from now: Date) -> SecondHalfPlan {
        var plan = self
        plan.due = now.addingTimeInterval(Self.waitInterval)
        return plan
    }

    /// When to remind for a first entry eaten at `firstDate`, or nil when that time is already past.
    static func due(firstDate: Date, minutes: Int, now: Date) -> Date? {
        let due = firstDate.addingTimeInterval(TimeInterval(minutes) * 60)
        return due.timeIntervalSince(now) >= 60 ? due : nil
    }

    /// `plans` with `plan` added, without expired reminders and without the one `plan` replaces.
    static func adding(_ plan: SecondHalfPlan, to plans: [SecondHalfPlan], now: Date) -> [SecondHalfPlan] {
        plans.filter { old in
            let resent = old.firstCarbs == plan.firstCarbs && abs(old.firstDate.timeIntervalSince(plan.firstDate)) < resendWindow
            return old.id != plan.id && !resent && !old.isExpired(now: now)
        } + [plan]
    }

    /// What the treatments list says about this meal: whether the first entry is there, and the carbs logged after it.
    func logged(in entries: [(date: TimeInterval, value: Double)]) -> (firstFound: Bool, later: [(date: Date, value: Double)]) {
        let first = firstDate.timeIntervalSince1970
        let isFirst = { (entry: (date: TimeInterval, value: Double)) in abs(entry.date - first) < 2 && entry.value == firstCarbs.rounded() }
        let later = entries
            .filter { !isFirst($0) && $0.date > first }
            .sorted { $0.date < $1.date }
            .map { (date: Date(timeIntervalSince1970: $0.date), value: $0.value) }
        return (entries.contains(where: isFirst), later)
    }
}
