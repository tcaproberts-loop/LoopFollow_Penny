// LoopFollow
// PenAgeConditionTests.swift

import Foundation
@testable import LoopFollow
import Testing

struct PenAgeConditionTests {
    private func fires(daysAgo: Int?, threshold: Double? = 28) throws -> Bool {
        let now = Date()
        var data = AlarmData.withBattery(nil)
        if let daysAgo {
            let start = try #require(Calendar.current.date(byAdding: .day, value: -daysAgo, to: now))
            data.penInsertTime = start.timeIntervalSince1970
        }
        var alarm = Alarm(type: .penAge)
        alarm.threshold = threshold
        return PenAgeCondition().evaluate(alarm: alarm, data: data, now: now)
    }

    @Test("silent on day 27, fires from day 28")
    func limit() throws {
        #expect(try fires(daysAgo: 26) == false)
        #expect(try fires(daysAgo: 27))
        #expect(try fires(daysAgo: 30))
    }

    @Test("silent with no pen logged or no threshold")
    func missing() throws {
        #expect(try fires(daysAgo: nil) == false)
        #expect(try fires(daysAgo: 40, threshold: nil) == false)
    }

    @Test("defaults to day 28 with the pump change sound")
    func defaults() {
        let alarm = Alarm(type: .penAge)
        #expect(alarm.threshold == 28)
        #expect(alarm.soundFile == Alarm(type: .pumpChange).soundFile)
    }
}
