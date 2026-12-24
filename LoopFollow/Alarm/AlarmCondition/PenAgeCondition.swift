// LoopFollow
// PenAgeCondition.swift

import Foundation

/// Fires once PAGE, the backup insulin pen's day count, reaches the chosen day.
struct PenAgeCondition: AlarmCondition {
    static let type: AlarmType = .penAge
    init() {}

    func evaluate(alarm: Alarm, data: AlarmData, now: Date) -> Bool {
        guard let limit = alarm.threshold, limit > 0 else { return false }
        guard let insertTime = data.penInsertTime, insertTime > 0 else { return false }

        return Double(PenAge.day(insertTime: insertTime, at: now.timeIntervalSince1970)) >= limit
    }
}
