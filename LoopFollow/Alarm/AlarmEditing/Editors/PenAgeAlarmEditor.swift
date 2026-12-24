// LoopFollow
// PenAgeAlarmEditor.swift

import SwiftUI

struct PenAgeAlarmEditor: View {
    @Binding var alarm: Alarm

    var body: some View {
        Group {
            InfoBanner(
                text: "Alerts when the backup insulin pen (PAGE) reaches the day you choose. The day it leaves the refrigerator is day 1.",
                alarmType: alarm.type
            )

            AlarmGeneralSection(alarm: $alarm)

            AlarmStepperSection(
                header: "Pen Age",
                footer: "This alerts you when the pen reaches this day, until a new pen is logged in Nightscout.",
                title: "At Day",
                range: 1 ... 35,
                step: 1,
                value: $alarm.threshold
            )

            AlarmActiveSection(alarm: $alarm)
            AlarmAudioSection(alarm: $alarm)
            AlarmSnoozeSection(alarm: $alarm)
        }
    }
}
