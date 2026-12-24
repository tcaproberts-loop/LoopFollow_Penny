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

    @Test("sending the first half again, even corrected, replaces its reminder")
    func resend() {
        let old = plan(first: 45, minutesAgo: 3)
        let new = plan()
        #expect(SecondHalfPlan.adding(new, to: [old], now: now) == [new])
    }

    @Test("a different meal keeps both reminders")
    func twoMeals() {
        let earlier = plan(minutesAgo: 60, dueIn: 60)
        let other = plan(first: 45, minutesAgo: 20)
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

    private func concerns(_ meal: SecondHalfPlan, stale: Bool = false, loopMinutesAgo: Double? = 2, entries: [(date: TimeInterval, value: Double)]?) -> [String] {
        meal.concerns(
            glucoseIsStale: stale,
            lastLoop: loopMinutesAgo.map { now.addingTimeInterval(-$0 * 60) },
            entries: entries,
            now: now,
            time: { _ in "T" }
        )
    }

    @Test("asks for a second look only when something is old, missing, or just logged")
    func concernList() {
        let meal = plan(minutesAgo: 120, dueIn: 0)
        let first = (date: meal.firstDate.timeIntervalSince1970, value: 60.0)
        let nowSeconds = now.timeIntervalSince1970
        #expect(concerns(meal, entries: [first]).isEmpty)
        #expect(concerns(meal, entries: [first, (date: nowSeconds - 45 * 60, value: 15)]).isEmpty)
        #expect(concerns(meal, entries: [first, (date: nowSeconds - 120, value: 30)]) == ["30 g was logged at T."])
        #expect(concerns(meal, entries: []) == ["The first 60 g is not showing in Nightscout."])
        #expect(concerns(meal, entries: nil) == ["The latest carbs have not loaded yet."])
        #expect(concerns(meal, stale: true, loopMinutesAgo: 90, entries: [first]).count == 2)
        #expect(concerns(meal, loopMinutesAgo: nil, entries: [first]).count == 1)
    }

    @Test("a sent second half is confirmed only by its own carbs")
    func confirmed() {
        var meal = plan(minutesAgo: 120, dueIn: 0)
        let entry = (date: now.timeIntervalSince1970 + 1, value: 30.0)
        #expect(!meal.isConfirmed(in: [entry]))
        meal.sentAt = now
        #expect(meal.isConfirmed(in: [entry]))
        #expect(!meal.isConfirmed(in: [(date: entry.date - 1800, value: 30)]))
        #expect(!meal.isConfirmed(in: [(date: entry.date, value: 60)]))
        #expect(concerns(meal, entries: [(date: meal.firstDate.timeIntervalSince1970, value: 60)]) == ["30 g was already sent at T."])
    }

    @Test("a failed try is remembered, and cleared if its carbs show up after all")
    func failedTry() {
        var meal = plan(minutesAgo: 120, dueIn: 0)
        meal.failedAt = now
        let first = (date: meal.firstDate.timeIntervalSince1970, value: 60.0)
        #expect(concerns(meal, entries: [first]) == ["The 30 g tried at T may still have gone out."])
        #expect(meal.isConfirmed(in: [first, (date: now.timeIntervalSince1970, value: 30)]))
        #expect(meal.changingCarbs(to: 15).carbs == 30)
        #expect(plan().changingCarbs(to: 15).carbs == 15)
    }

    @Test("survives being saved")
    func saved() throws {
        let data = try JSONEncoder().encode([plan()])
        #expect(try JSONDecoder().decode([SecondHalfPlan].self, from: data).first?.carbs == 30)
    }
}
