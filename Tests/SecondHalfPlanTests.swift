// LoopFollow
// SecondHalfPlanTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct SecondHalfPlanTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func plan(first: Double = 60, minutesAgo: Double = 0, dueIn: Double = 120) -> SecondHalfPlan {
        SecondHalfPlan(firstCarbs: first, firstDate: now.addingTimeInterval(-minutesAgo * 60), carbs: 30, due: now.addingTimeInterval(dueIn * 60))
    }

    @Test("due counts from when the first half was eaten, and is nil once past")
    func due() {
        #expect(SecondHalfPlan.due(firstDate: now, minutes: 120, now: now) == now.addingTimeInterval(7200))
        #expect(SecondHalfPlan.due(firstDate: now.addingTimeInterval(-3600), minutes: 120, now: now) == now.addingTimeInterval(3600))
        #expect(SecondHalfPlan.due(firstDate: now.addingTimeInterval(-7200), minutes: 120, now: now) == nil)
    }

    @Test("sending the same first half again replaces its reminder")
    func resend() {
        let old = plan(minutesAgo: 3)
        let new = plan()
        #expect(SecondHalfPlan.adding(new, to: [old], now: now) == [new])
    }

    @Test("a different meal keeps both reminders")
    func twoMeals() {
        let earlier = plan(minutesAgo: 60, dueIn: 60)
        let other = plan(first: 45, minutesAgo: 2)
        let new = plan()
        #expect(SecondHalfPlan.adding(new, to: [earlier, other], now: now) == [earlier, other, new])
    }

    @Test("an unanswered reminder is dropped 3 hours after it was due")
    func expiry() {
        let old = plan(first: 45, dueIn: -181)
        let recent = plan(first: 45, dueIn: -179)
        #expect(old.isExpired(now: now))
        #expect(!recent.isExpired(now: now))
        let new = plan(minutesAgo: 20)
        #expect(SecondHalfPlan.adding(new, to: [old], now: now) == [new])
    }

    @Test("Wait moves the time 15 minutes on and keeps one reminder")
    func wait() {
        let first = plan(minutesAgo: 120, dueIn: 0)
        let later = first.waiting(from: now)
        #expect(later.due == now.addingTimeInterval(900))
        #expect(SecondHalfPlan.adding(later, to: [first], now: now) == [later])
    }

    @Test("finds the first half and the carbs logged after it")
    func logged() {
        let meal = plan(minutesAgo: 120)
        let start = meal.firstDate.timeIntervalSince1970
        let result = meal.logged(in: [(date: start + 5400, value: 30), (date: start + 0.4, value: 60), (date: start - 600, value: 15)])
        #expect(result.firstFound)
        #expect(result.later.map(\.value) == [30])
        #expect(!meal.logged(in: [(date: start + 5400, value: 30)]).firstFound)
    }

    @Test("survives being saved")
    func saved() throws {
        let data = try JSONEncoder().encode([plan()])
        #expect(try JSONDecoder().decode([SecondHalfPlan].self, from: data).first?.carbs == 30)
    }
}
