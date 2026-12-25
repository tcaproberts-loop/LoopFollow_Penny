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
    /// A first half sent again within this time, as after a rejected command or with a corrected amount, replaces its reminder.
    static let resendWindow: TimeInterval = 15 * 60
    /// Carbs logged this recently ask for a second look before sending more.
    static let recentWindow: TimeInterval = 30 * 60
    /// Loop's insulin and carbs on board count as old after this.
    static let loopStaleAfter: TimeInterval = 15 * 60

    let id: UUID
    var firstCarbs: Double
    var firstDate: Date
    var carbs: Double
    var due: Date
    /// When the second half went out. The plan stays until the carbs show up in Nightscout, because Loop can still refuse them.
    var sentAt: Date?
    /// When a send failed on the way out. It can still have reached Loop.
    var failedAt: Date?
    /// Loop's identifier of the first entry, once it was seen in Nightscout.
    var syncIdentifier: String?
    /// Set for a pizza entered in Loop, rather than by sending it from this phone.
    var isFromLoop: Bool?

    init(id: UUID = UUID(), firstCarbs: Double, firstDate: Date, carbs: Double, due: Date) {
        self.id = id
        self.firstCarbs = firstCarbs
        self.firstDate = firstDate
        self.carbs = carbs
        self.due = due
    }

    var notificationID: String { "second-half-\(id.uuidString)" }
    /// The notice that a reminder was set for a pizza entered in Loop.
    var noticeID: String { "second-half-set-\(id.uuidString)" }

    func isExpired(now: Date) -> Bool {
        now.timeIntervalSince(due) > Self.expiry
    }

    func waiting(from now: Date) -> SecondHalfPlan {
        var plan = self
        plan.due = now.addingTimeInterval(Self.waitInterval)
        return plan
    }

    /// With the amount from the review screen, except after a try: that amount is what shows up in Nightscout.
    func changingCarbs(to carbs: Double) -> SecondHalfPlan {
        guard sentAt == nil, failedAt == nil else { return self }
        var plan = self
        plan.carbs = carbs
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
            let resent = abs(old.firstDate.timeIntervalSince(plan.firstDate)) < resendWindow
            return old.id != plan.id && !resent && !old.isExpired(now: now)
        } + [plan]
    }

    /// What the treatments list says about this meal: whether the first entry is there, and the carbs logged after it.
    func logged(in entries: [(date: TimeInterval, value: Double)]) -> (firstFound: Bool, later: [(date: Date, value: Double)]) {
        let first = firstDate.timeIntervalSince1970
        let isFirst = { (entry: (date: TimeInterval, value: Double)) in abs(entry.date - first) < 2 && entry.value.rounded() == firstCarbs.rounded() }
        let later = entries
            .filter { !isFirst($0) && $0.date > first }
            .sorted { $0.date < $1.date }
            .map { (date: Date(timeIntervalSince1970: $0.date), value: $0.value) }
        return (entries.contains(where: isFirst), later)
    }

    /// True once the second half that was sent is in the treatments list.
    func isConfirmed(in entries: [(date: TimeInterval, value: Double)]) -> Bool {
        guard let triedAt = sentAt ?? failedAt else { return false }
        return entries.contains { $0.date >= triedAt.timeIntervalSince1970 - 60 && $0.value.rounded() == carbs.rounded() }
    }

    /// What someone should know before sending, as sentences; empty when everything is current.
    /// `entries` is nil until the treatments were loaded after the review screen opened.
    func concerns(
        glucoseIsStale: Bool,
        lastLoop: Date?,
        entries: [(date: TimeInterval, value: Double)]?,
        now: Date,
        time: (Date) -> String
    ) -> [String] {
        var concerns: [String] = []
        if let sentAt {
            concerns.append("\(Int(carbs)) g was already sent at \(time(sentAt)).")
        } else if let failedAt {
            concerns.append("The \(Int(carbs)) g tried at \(time(failedAt)) may still have gone out.")
        }
        if glucoseIsStale {
            concerns.append("The glucose reading is old.")
        }
        if lastLoop.map({ now.timeIntervalSince($0) > Self.loopStaleAfter }) ?? true {
            concerns.append("Insulin and carbs on board are old.")
        }
        guard let entries else {
            return concerns + ["The latest carbs have not loaded yet."]
        }
        let logged = logged(in: entries)
        if !logged.firstFound {
            concerns.append("The first \(Int(firstCarbs)) g is not showing in Nightscout.")
        }
        for entry in logged.later where abs(now.timeIntervalSince(entry.date)) < Self.recentWindow {
            concerns.append("\(Int(entry.value)) g was logged at \(time(entry.date)).")
        }
        return concerns
    }
}
