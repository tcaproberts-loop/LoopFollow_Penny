// LoopFollow
// SecondHalfMeals.swift

import Foundation

/// Finds the pizzas entered in Loop itself, in the treatments Nightscout sends, and sets their second-half reminders.
/// It only reads: nothing here sends anything to Loop.
enum SecondHalfMeals {
    /// A pizza that was already dealt with, so a skipped or switched-off reminder does not come back with the next download.
    struct Handled: Codable, Equatable {
        /// Loop's identifier, which survives edits; nil for a pizza sent from this phone until it shows up in Nightscout.
        var syncIdentifier: String?
        let date: Date
    }

    struct Result: Equatable {
        var plans: [SecondHalfPlan]
        var handled: [Handled]
        /// The reminders that are new, for the "Reminder set" notice.
        var added: [SecondHalfPlan] = []
        /// The reminders whose time or first amount followed an edit in Loop.
        var changed: [SecondHalfPlan] = []
    }

    /// A pizza first seen this long after its reminder was due still gets one, as when the app was asleep.
    static let lateWindow: TimeInterval = 30 * 60
    /// Loop's entry can differ a little from the time that was sent.
    static let sameEntryWindow: TimeInterval = 2
    static let keepHandled: TimeInterval = 2 * 24 * 3600

    static func update(meals: [LoopCarbTreatment], plans: [SecondHalfPlan], handled: [Handled], now: Date) -> Result {
        var result = Result(plans: plans, handled: handled.filter { now.timeIntervalSince($0.date) < keepHandled })

        for meal in meals.sorted(by: { $0.date < $1.date }) {
            let date = Date(timeIntervalSince1970: meal.date)

            if result.handled.contains(where: { $0.syncIdentifier == meal.syncIdentifier }) {
                follow(meal, date: date, now: now, in: &result)
                continue
            }

            // Sent from this phone: it has its reminder already, or was sent with the reminder off.
            if let index = result.handled.firstIndex(where: { $0.syncIdentifier == nil && isSame($0.date, date) }) {
                result.handled[index].syncIdentifier = meal.syncIdentifier
                if let plan = result.plans.firstIndex(where: { $0.syncIdentifier == nil && isSame($0.firstDate, date) }) {
                    result.plans[plan].syncIdentifier = meal.syncIdentifier
                }
                continue
            }

            let due = date.addingTimeInterval(TimeInterval(SecondHalfPlan.defaultMinutes) * 60)
            guard meal.foodType?.contains(SecondHalfPlan.pizza) == true, now.timeIntervalSince(due) < lateWindow else { continue }

            var plan = SecondHalfPlan(firstCarbs: meal.carbs, firstDate: date, carbs: SecondHalfPlan.defaultCarbs, due: due)
            plan.syncIdentifier = meal.syncIdentifier
            result.plans = SecondHalfPlan.adding(plan, to: result.plans, now: now)
            result.handled.append(Handled(syncIdentifier: meal.syncIdentifier, date: date))
            result.added.append(plan)
        }
        // A second pizza within minutes of the first replaces its reminder, so only the last one is announced.
        result.added.removeAll { !result.plans.contains($0) }
        return result
    }

    /// Keeps a waiting reminder in step with an entry that was corrected in Loop.
    private static func follow(_ meal: LoopCarbTreatment, date: Date, now: Date, in result: inout Result) {
        guard let index = result.plans.firstIndex(where: { $0.syncIdentifier == meal.syncIdentifier }) else { return }
        var plan = result.plans[index]
        let shift = date.timeIntervalSince(plan.firstDate)
        let moved = abs(shift) >= sameEntryWindow
        guard moved || plan.firstCarbs.rounded() != meal.carbs.rounded() else { return }

        plan.firstCarbs = meal.carbs
        if moved {
            plan.firstDate = date
            if plan.due > now {
                plan.due = max(plan.due.addingTimeInterval(shift), now.addingTimeInterval(1))
            }
        }
        result.plans[index] = plan
        result.changed.append(plan)
    }

    private static func isSame(_ first: Date, _ second: Date) -> Bool {
        abs(first.timeIntervalSince(second)) < sameEntryWindow
    }
}
