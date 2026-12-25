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
            guard isPizza(meal), now.timeIntervalSince(due) < lateWindow else { continue }

            // More pizza within minutes belongs to the same meal, whose reminder may be the parent's own, or switched off.
            let sameMeal = result.plans.filter { isNear($0.firstDate, date) }
            let isSettled = sameMeal.contains { !isUntouched($0) }
                || (sameMeal.isEmpty && result.handled.contains { $0.syncIdentifier != nil && isNear($0.date, date) })
            result.handled.append(Handled(syncIdentifier: meal.syncIdentifier, date: date))
            if isSettled { continue }

            // A few seconds ahead at least, so an alarm that clears pending notifications can still put this one back.
            var plan = SecondHalfPlan(
                firstCarbs: meal.carbs,
                firstDate: date,
                carbs: SecondHalfPlan.defaultCarbs,
                due: max(due, now.addingTimeInterval(10))
            )
            plan.syncIdentifier = meal.syncIdentifier
            plan.isFromLoop = true
            result.plans = SecondHalfPlan.adding(plan, to: result.plans, now: now)
            result.added.append(plan)
        }
        // A corrected pizza entered minutes after the first replaces its reminder, so only the last one is announced.
        let plans = result.plans
        result.added.removeAll { !plans.contains($0) }
        return result
    }

    /// Keeps a waiting reminder in step with an entry that was corrected in Loop.
    private static func follow(_ meal: LoopCarbTreatment, date: Date, now: Date, in result: inout Result) {
        guard let index = result.plans.firstIndex(where: { $0.syncIdentifier == meal.syncIdentifier }) else { return }
        var plan = result.plans[index]
        // Changed to another food in Loop. An entry without a food type says nothing, so it keeps the reminder.
        if meal.foodType != nil, !isPizza(meal), isUntouched(plan) {
            result.plans.remove(at: index)
            result.handled.removeAll { $0.syncIdentifier == meal.syncIdentifier }
            return
        }
        let shift = date.timeIntervalSince(plan.firstDate)
        let moved = abs(shift) >= sameEntryWindow
        guard moved || plan.firstCarbs.rounded() != meal.carbs.rounded() else { return }

        plan.firstCarbs = meal.carbs
        if moved {
            plan.firstDate = date
            let due = plan.due.addingTimeInterval(shift)
            if plan.sentAt == nil, plan.due > now || due > now {
                plan.due = max(due, now.addingTimeInterval(10))
            }
        }
        result.plans[index] = plan
        result.changed.append(plan)
    }

    private static func isPizza(_ meal: LoopCarbTreatment) -> Bool {
        meal.foodType?.contains(SecondHalfPlan.pizza) == true
    }

    /// Set here and not tried yet, so it can be replaced or dropped without losing anything the parent did.
    private static func isUntouched(_ plan: SecondHalfPlan) -> Bool {
        plan.isFromLoop == true && plan.sentAt == nil && plan.failedAt == nil
    }

    private static func isNear(_ first: Date, _ second: Date) -> Bool {
        abs(first.timeIntervalSince(second)) < SecondHalfPlan.resendWindow
    }

    private static func isSame(_ first: Date, _ second: Date) -> Bool {
        abs(first.timeIntervalSince(second)) < sameEntryWindow
    }
}
