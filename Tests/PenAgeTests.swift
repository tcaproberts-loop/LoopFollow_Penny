// LoopFollow
// PenAgeTests.swift

import Foundation
@testable import LoopFollow
import SwiftUI
import Testing

struct PenAgeTests {
    private func day(from start: String, to end: String) throws -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let formatter = ISO8601DateFormatter()
        let first = try #require(formatter.date(from: start))
        let last = try #require(formatter.date(from: end))
        return PenAge.day(insertTime: first.timeIntervalSince1970, at: last.timeIntervalSince1970, calendar: calendar)
    }

    @Test("the day the pen comes out is day 1, and the count turns at midnight")
    func dayCount() throws {
        #expect(try day(from: "2026-12-22T19:00:00-05:00", to: "2026-12-22T23:59:00-05:00") == 1)
        #expect(try day(from: "2026-12-22T19:00:00-05:00", to: "2026-12-23T00:01:00-05:00") == 2)
        #expect(try day(from: "2026-12-22T19:00:00-05:00", to: "2027-01-16T08:00:00-05:00") == 26)
        #expect(try day(from: "2026-12-22T19:00:00-05:00", to: "2027-01-18T08:00:00-05:00") == 28)
    }

    @Test("a clock change does not shift the count")
    func daylightSaving() throws {
        #expect(try day(from: "2027-03-13T23:00:00-05:00", to: "2027-03-15T00:30:00-04:00") == 3)
    }

    @Test("green through day 25, yellow from 26, red from 28")
    func colors() throws {
        let config = try #require(InfoType.iage.colorConfig)
        let coloring = InfoColoring(enabled: true, warning: config.defaultWarning, urgent: config.defaultUrgent)
        #expect(coloring.color(for: 25, direction: config.direction) == .green)
        #expect(coloring.color(for: 26, direction: config.direction) == .yellow)
        #expect(coloring.color(for: 28, direction: config.direction) == .red)
    }
}
