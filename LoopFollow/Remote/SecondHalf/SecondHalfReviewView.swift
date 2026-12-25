// LoopFollow
// SecondHalfReviewView.swift

import HealthKit
import SwiftUI

/// Opened from the second-half reminder: the current glucose first, then Send, Wait, or Skip.
struct SecondHalfReviewView: View {
    let plan: SecondHalfPlan

    private struct Food: Hashable {
        let icon: String
        let hours: Double

        static let taco = Food(icon: "🌮", hours: 3)
        static let all = [taco, Food(icon: "🍕", hours: 5)]
    }

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var bgText = Observable.shared.bgText
    @ObservedObject private var directionText = Observable.shared.directionText
    @ObservedObject private var minAgoText = Observable.shared.minAgoText
    @ObservedObject private var bgStale = Observable.shared.bgStale
    @ObservedObject private var bg = Observable.shared.bg
    @ObservedObject private var lastLoopTime = Observable.shared.alertLastLoopTime
    @ObservedObject private var plans = Storage.shared.secondHalfPlans
    @ObservedObject private var treatmentsLoadedAt = Observable.shared.treatmentsLoadedAt
    @State private var carbs: Double
    @State private var food = Food.taco
    @State private var origin = RemoteCommandOrigin.phoneScreenAppeared()
    @State private var isSending = false
    @State private var isSent = false
    @State private var showAlert = false
    @State private var alertMessage = ""
    @State private var showConfirm = false
    @State private var hasLoaded = false
    @State private var now = Date()
    @State private var openedAt = Date()

    private let clock = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    init(plan: SecondHalfPlan) {
        self.plan = plan
        _carbs = State(initialValue: plan.carbs)
    }

    /// The saved reminder, which knows about earlier tries.
    private var saved: SecondHalfPlan {
        plans.value.first { $0.id == plan.id } ?? plan
    }

    private var maxCarbs: Double {
        Storage.shared.maxCarbs.value.doubleValue(for: .gram())
    }

    private var lastLoop: Date? {
        lastLoopTime.value.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
    }

    private var loopIsStale: Bool {
        lastLoop.map { now.timeIntervalSince($0) > SecondHalfPlan.loopStaleAfter } ?? true
    }

    /// The carb entries, once they were downloaded after this screen opened.
    private var entries: [(date: TimeInterval, value: Double)]? {
        guard let loadedAt = treatmentsLoadedAt.value, loadedAt >= openedAt else { return nil }
        return (MainViewController.shared?.carbData ?? []).map { (date: $0.date, value: $0.value) }
    }

    private var hasData: Bool {
        bg.value != nil && MainViewController.shared?.latestIOB != nil
            && MainViewController.shared?.latestCOB != nil && lastLoop != nil
    }

    private var concerns: [String] {
        saved.concerns(
            glucoseIsStale: bgStale.value,
            lastLoop: lastLoop,
            entries: entries,
            now: now,
            time: SecondHalfSection.time
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                glucoseSection
                onBoardSection
                loggedSection
                entrySection
            }
            .safeAreaInset(edge: .bottom) { buttons }
            .alert("Check First", isPresented: $showConfirm) {
                Button("Send Anyway", role: .destructive, action: send)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(concerns.joined(separator: "\n"))
            }
            .navigationTitle("Second Half")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .disabled(isSending)
                }
            }
        }
        .interactiveDismissDisabled(isSending)
        .remoteCommandOrigin($origin)
        .onReceive(clock) { now = $0 }
        .onReceive(Observable.shared.treatmentsLoadedAt.$value.dropFirst()) { _ in
            // The first download after opening is what this screen shows, so the command carries its marker.
            // Later ones do not move it: Loop then refuses if something was added while the screen sat open.
            guard !hasLoaded else { return }
            hasLoaded = true
            origin = .phoneScreenAppeared()
        }
        .onAppear {
            openedAt = Date()
            for task in [TaskID.fetchBG, .deviceStatus, .treatments] {
                TaskScheduler.shared.rescheduleTask(id: task, to: Date())
            }
        }
        .alert(isSent ? "Command Sent" : "Not Sent", isPresented: $showAlert) {
            Button("OK") {
                if isSent { dismiss() }
            }
        } message: {
            Text(alertMessage)
        }
    }

    private var glucoseSection: some View {
        Section {
            VStack(spacing: 4) {
                Text("\(bgText.value) \(directionText.value)")
                    .font(.system(size: 60, weight: .bold))
                    .foregroundColor(bgStale.value ? .secondary : .primary)
                    .strikethrough(bgStale.value)
                Text(minAgoText.value)
                    .foregroundColor(.secondary)
                if bgStale.value {
                    Text("This reading is old.")
                        .foregroundColor(.orange)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var onBoardSection: some View {
        Section {
            row("Insulin on Board", MainViewController.shared?.latestIOB.map { "\($0.formattedValue()) U" } ?? "--")
            row("Carbs on Board", MainViewController.shared?.latestCOB.map { "\($0.formattedValue()) g" } ?? "--")
            HStack {
                Text("Loop Updated")
                Spacer()
                Text(lastLoop.map { "\(max(0, Int(now.timeIntervalSince($0) / 60))) min ago" } ?? "--")
                    .foregroundColor(loopIsStale ? .orange : .secondary)
            }
        }
    }

    @ViewBuilder
    private var loggedSection: some View {
        let logged = plan.logged(in: entries ?? [])
        Section {
            row("First Half", "\(Int(plan.firstCarbs)) g at \(SecondHalfSection.time(plan.firstDate))")
            if entries == nil {
                Text("Loading the latest carbs...")
                    .foregroundColor(.secondary)
            } else if !logged.firstFound {
                Text("The first half is not showing in Nightscout. Check that Loop accepted it.")
                    .foregroundColor(.orange)
            }
            ForEach(Array(logged.later.enumerated()), id: \.offset) { _, entry in
                row("Logged Since", "\(Int(entry.value)) g at \(SecondHalfSection.time(entry.date))")
            }
        }
    }

    private var entrySection: some View {
        Section {
            Stepper("Carbs Amount: \(Int(carbs)) g", value: $carbs, in: 5 ... max(5, maxCarbs), step: 5)
            Picker("Food Type", selection: $food) {
                ForEach(Food.all, id: \.self) { food in
                    Text("\(food.icon) \(Int(food.hours)) hr").tag(food)
                }
            }
        } footer: {
            Text("Loop may give insulin for these carbs.")
        }
    }

    private var buttons: some View {
        VStack(spacing: 8) {
            Button {
                if concerns.isEmpty {
                    send()
                } else {
                    showConfirm = true
                }
            } label: {
                Text(isSending ? "Sending..." : hasData ? "Send \(Int(carbs)) g" : "Waiting for Loop's Numbers")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!hasData)

            Button {
                SecondHalfReminder.shared.wait(saved.changingCarbs(to: carbs))
                dismiss()
            } label: {
                Text("Wait 15 min").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button {
                SecondHalfReminder.shared.remove(plan)
                dismiss()
            } label: {
                Text("Skip").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .disabled(isSending || isSent)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundColor(.secondary)
        }
    }

    private func send() {
        guard !isSending, !isSent, hasData else { return }
        let qrCodeURL = Storage.shared.loopAPNSQrCodeURL.value
        let service = LoopAPNSService()
        guard Storage.shared.remoteType.value == .loopAPNS, service.validateSetup() else {
            return fail("Loop APNS setup is incomplete. Please configure all required fields in settings.")
        }
        guard carbs > 0, carbs <= maxCarbs else {
            return fail("Carbs amount (\(Int(carbs)) g) exceeds the maximum allowed (\(Int(maxCarbs)) g).")
        }
        guard !TOTPService.shared.isTOTPBlocked(qrCodeURL: qrCodeURL) else {
            return fail("This one-time code was just used. Try again in 30 seconds.")
        }
        guard let otp = TOTPGenerator.extractOTPFromURL(qrCodeURL) else {
            return fail("Invalid QR code URL. Please re-scan the QR code in settings.")
        }

        isSending = true
        let grams = carbs
        let consumedDate = Date()
        let isPizza = food.icon == SecondHalfPlan.pizza
        let payload = LoopAPNSPayload(
            type: .carbs,
            carbsAmount: grams,
            absorptionTime: food.hours,
            foodType: food.icon,
            consumedDate: consumedDate,
            otp: otp
        )
        service.sendCarbsViaAPNS(payload: payload, origin: origin) { success, errorMessage in
            DispatchQueue.main.async {
                isSending = false
                // A second half never gets a reminder of its own, even when a failed try went out after all.
                if isPizza { SecondHalfReminder.shared.sentHere(at: consumedDate) }
                guard success else {
                    SecondHalfReminder.shared.markFailed(plan, carbs: grams)
                    let reason = errorMessage ?? "Failed to send carbs. Check your Loop APNS configuration."
                    return fail(reason + "\n\nIf the connection dropped, the carbs may still have gone out. Check Treatments before trying again.")
                }
                isSent = true
                TOTPService.shared.markTOTPAsUsed(qrCodeURL: qrCodeURL)
                QuickPickMealsManager.shared.recordMeal(carbs: grams)
                SecondHalfReminder.shared.markSent(plan, carbs: grams)
                alertMessage = RemoteCommandMessage.sent
                showAlert = true
            }
        }
    }

    private func fail(_ message: String) {
        alertMessage = message
        // After "Send Anyway", the first alert has to be gone before this one can show.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { showAlert = true }
    }
}
