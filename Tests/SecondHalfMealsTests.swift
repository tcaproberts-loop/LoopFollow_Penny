// LoopFollow
// SecondHalfMealsTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct SecondHalfMealsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func meal(_ id: String = "A", carbs: Double = 80, minutesAgo: Double = 5, food: String? = "🍕") -> LoopCarbTreatment {
        var entry: [String: AnyObject] = [
            "enteredBy": "loop://phone" as AnyObject,
            "eventType": "Carb Correction" as AnyObject,
            "syncIdentifier": id as AnyObject,
            "carbs": NSNumber(value: carbs),
        ]
        if let food { entry["foodType"] = food as AnyObject }
        return LoopCarbTreatment(nightscoutEntry: entry, date: now.timeIntervalSince1970 - minutesAgo * 60)!
    }

    private func update(_ meals: [LoopCarbTreatment], after last: SecondHalfMeals.Result? = nil, minutesLater: Double = 0) -> SecondHalfMeals.Result {
        SecondHalfMeals.update(meals: meals, plans: last?.plans ?? [], handled: last?.handled ?? [], now: now.addingTimeInterval(minutesLater * 60))
    }

    @Test("a pizza entered in Loop gets one reminder, 2 hours after it was eaten")
    func pizza() {
        let first = update([meal()])
        #expect(first.added.count == 1)
        #expect(first.plans.first?.due == now.addingTimeInterval(115 * 60))
        #expect(first.plans.first?.firstCarbs == 80)
        #expect(first.plans.first?.carbs == 30)

        let again = update([meal()], after: first, minutesLater: 5)
        #expect(again.added.isEmpty)
        #expect(again.changed.isEmpty)
        #expect(again.plans == first.plans)
    }

    @Test("other foods, and slow entries without the pizza icon, get none")
    func otherFood() {
        #expect(update([meal(food: "🌮"), meal("B", food: nil)]) == update([]))
    }

    @Test("a reminder that was turned off stays off")
    func turnedOff() {
        var result = update([meal()])
        result.plans = []
        let again = update([meal(carbs: 60)], after: result, minutesLater: 5)
        #expect(again.plans.isEmpty)
        #expect(again.added.isEmpty)
    }

    @Test("a pizza seen late still gets its reminder, an old one does not")
    func late() {
        #expect(update([meal(minutesAgo: 140)]).added.count == 1)
        #expect(update([meal(minutesAgo: 151)]).added.isEmpty)
    }

    @Test("an edit in Loop moves the reminder")
    func edited() {
        let first = update([meal()])
        let result = update([meal(carbs: 60, minutesAgo: 20)], after: first)
        #expect(result.added.isEmpty)
        #expect(result.changed.count == 1)
        #expect(result.plans.first?.id == first.plans.first?.id)
        #expect(result.plans.first?.firstCarbs == 60)
        #expect(result.plans.first?.due == now.addingTimeInterval(100 * 60))
    }

    @Test("a pizza sent from this phone keeps its own reminder, or none if that was off")
    func sentHere() {
        let date = now.addingTimeInterval(-5 * 60 + 0.4)
        let handled = [SecondHalfMeals.Handled(syncIdentifier: nil, date: date)]
        #expect(SecondHalfMeals.update(meals: [meal()], plans: [], handled: handled, now: now).plans.isEmpty)

        let plan = SecondHalfPlan(firstCarbs: 80, firstDate: date, carbs: 45, due: now.addingTimeInterval(3600))
        let result = SecondHalfMeals.update(meals: [meal()], plans: [plan], handled: handled, now: now)
        #expect(result.added.isEmpty)
        #expect(result.plans.map(\.carbs) == [45])
        #expect(result.plans.first?.syncIdentifier == "A")
        #expect(result.handled == [SecondHalfMeals.Handled(syncIdentifier: "A", date: date)])
    }

    @Test("two pizzas: one reminder when minutes apart, two when they are separate meals")
    func twoPizzas() {
        let close = update([meal("B", minutesAgo: 1), meal("A", minutesAgo: 9)])
        #expect(close.plans.map(\.syncIdentifier) == ["B"])
        #expect(close.added.count == 1)
        #expect(update([meal("A", minutesAgo: 60), meal("B", minutesAgo: 1)]).added.count == 2)
    }

    @Test("more pizza within minutes leaves the parent's own reminder alone")
    func ownReminder() {
        let sent = now.addingTimeInterval(-10 * 60)
        let own = SecondHalfPlan(firstCarbs: 60, firstDate: sent, carbs: 45, due: now.addingTimeInterval(140 * 60))
        let handled = [SecondHalfMeals.Handled(syncIdentifier: nil, date: sent)]
        let result = SecondHalfMeals.update(meals: [meal("B", minutesAgo: 1)], plans: [own], handled: handled, now: now)
        #expect(result.plans == [own])
        #expect(result.added.isEmpty)
    }

    @Test("a reminder with a failed or sent try is not replaced")
    func triedReminder() {
        var first = update([meal(minutesAgo: 10)])
        first.plans[0].failedAt = now
        let result = update([meal(minutesAgo: 10), meal("B", minutesAgo: 1)], after: first)
        #expect(result.plans == first.plans)
    }

    @Test("turned off covers more of the same meal, not the next one")
    func turnedOffMeal() {
        var first = update([meal(minutesAgo: 10)])
        first.plans = []
        #expect(update([meal(minutesAgo: 10), meal("B", minutesAgo: 1)], after: first).plans.isEmpty)
        #expect(update([meal(minutesAgo: 10), meal("C", minutesAgo: -30)], after: first, minutesLater: 30).added.count == 1)
    }

    @Test("a send that never reached Loop does not block the entry made instead")
    func failedSend() {
        let handled = [SecondHalfMeals.Handled(syncIdentifier: nil, date: now.addingTimeInterval(-10 * 60))]
        #expect(SecondHalfMeals.update(meals: [meal(minutesAgo: 1)], plans: [], handled: handled, now: now).added.count == 1)
    }

    @Test("changing the food in Loop drops the reminder, and changing it back sets it again")
    func foodChanged() {
        let first = update([meal()])
        #expect(update([meal(food: nil)], after: first).plans == first.plans)
        let taco = update([meal(food: "🌮")], after: first)
        #expect(taco.plans.isEmpty)
        #expect(update([meal()], after: taco).added.count == 1)
    }

    @Test("an entry moved later after its reminder came moves the reminder too")
    func editedAfterDue() {
        let first = update([meal(minutesAgo: 119)])
        let result = update([meal(minutesAgo: 59)], after: first, minutesLater: 5)
        #expect(result.plans.first?.due == now.addingTimeInterval(61 * 60))
        let earlier = update([meal(minutesAgo: 125)], after: first, minutesLater: 5)
        #expect(earlier.plans.first?.due == first.plans.first?.due)
    }

    @Test("a part of a gram does not hide the first half")
    func fractions() {
        let first = now.timeIntervalSince1970
        let plan = SecondHalfPlan(firstCarbs: 45.5, firstDate: now, carbs: 30, due: now)
        #expect(plan.logged(in: [(date: first, value: 45.5)]).firstFound)
        #expect(plan.logged(in: [(date: first, value: 46)]).firstFound)
    }

    @Test("reminders saved before this version still load")
    func oldPlans() throws {
        let plan = SecondHalfPlan(firstCarbs: 60, firstDate: now, carbs: 30, due: now)
        let data = try JSONEncoder().encode([plan])
        #expect(!String(decoding: data, as: UTF8.self).contains("syncIdentifier"))
        #expect(try JSONDecoder().decode([SecondHalfPlan].self, from: data) == [plan])
    }
}
