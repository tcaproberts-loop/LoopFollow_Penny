// LoopFollow
// SecondHalfSection.swift

import HealthKit
import SwiftUI
import UserNotifications

/// The rows under the carb entry: the second-half switch for a pizza, and the reminders already waiting.
struct SecondHalfSection: View {
    let isPizza: Bool
    let firstDate: Date
    @Binding var isOn: Bool
    @Binding var carbs: Double
    @Binding var minutes: Int

    @ObservedObject private var plans = Storage.shared.secondHalfPlans
    @State private var isEditing = false
    @State private var notificationsOff = false

    private var due: Date? {
        SecondHalfPlan.due(firstDate: firstDate, minutes: minutes, now: Date())
    }

    private var maxCarbs: Double {
        max(5, Storage.shared.maxCarbs.value.doubleValue(for: .gram()))
    }

    private var delayText: String {
        let hours = minutes / 60
        let rest = minutes % 60
        let hourText = hours == 1 ? "1 hour" : "\(hours) hours"
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? hourText : "\(hourText) \(rest) min"
    }

    private var footer: String {
        guard isOn else { return "No reminder for this meal." }
        guard let due else { return "That time has already passed, so there will be no reminder." }
        if notificationsOff { return "Notifications are off for this app, so the reminder can not show. Turn them on in iPhone Settings." }
        return "Reminder at \(Self.time(due)). The second half is not sent until you tap Send."
    }

    var body: some View {
        if isPizza {
            Section {
                Toggle("Remind me: second half", isOn: $isOn)
                if isOn {
                    Button {
                        isEditing.toggle()
                    } label: {
                        HStack {
                            Text("\(Int(carbs)) g 🌮 in \(delayText)")
                                .foregroundColor(.primary)
                            Spacer()
                            Text(isEditing ? "Done" : "Change")
                                .foregroundColor(.secondary)
                        }
                    }
                    if isEditing {
                        Stepper("Carbs: \(Int(carbs)) g", value: $carbs, in: 5 ... maxCarbs, step: 5)
                        Stepper("Remind in \(delayText)", value: $minutes, in: 30 ... 240, step: 15)
                    }
                }
            } footer: {
                Text(footer)
            }
            .task {
                let settings = await UNUserNotificationCenter.current().notificationSettings()
                notificationsOff = settings.authorizationStatus == .denied
            }
        }

        let waiting = plans.value.filter { !$0.isExpired(now: Date()) }
        if !waiting.isEmpty {
            Section(header: Text("Second Half Reminders")) {
                ForEach(waiting) { plan in
                    HStack {
                        if let sentAt = plan.sentAt {
                            Text("\(Int(plan.carbs)) g 🌮 sent \(Self.time(sentAt)), not in Nightscout yet")
                        } else {
                            Text("\(Int(plan.carbs)) g 🌮 at \(Self.time(plan.due))")
                        }
                        Spacer()
                        if plan.due <= Date() {
                            Button("Open") {
                                Observable.shared.secondHalfReview.set(plan)
                            }
                            .buttonStyle(.borderless)
                        }
                        Button(plan.sentAt == nil ? "Cancel" : "Remove", role: .destructive) {
                            SecondHalfReminder.shared.remove(plan)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
