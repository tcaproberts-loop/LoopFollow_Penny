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
    @State private var carbs: Double
    @State private var food = Food.taco
    @State private var origin = RemoteCommandOrigin.phoneScreenAppeared()
    @State private var isSending = false
    @State private var isSent = false
    @State private var showAlert = false
    @State private var alertMessage = ""
    @State private var now = Date()

    private let clock = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    init(plan: SecondHalfPlan) {
        self.plan = plan
        _carbs = State(initialValue: plan.carbs)
    }

    private var maxCarbs: Double {
        Storage.shared.maxCarbs.value.doubleValue(for: .gram())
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
        }
    }

    @ViewBuilder
    private var loggedSection: some View {
        let entries = (MainViewController.shared?.carbData ?? []).map { (date: $0.date, value: $0.value) }
        let logged = plan.logged(in: entries)
        Section {
            row("First Half", "\(Int(plan.firstCarbs)) g at \(SecondHalfSection.time(plan.firstDate))")
            if !entries.isEmpty, !logged.firstFound {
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
            Button(action: send) {
                Text(isSending ? "Sending..." : "Send \(Int(carbs)) g")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button {
                var changed = plan
                changed.carbs = carbs
                SecondHalfReminder.shared.wait(changed)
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
        guard !isSending, !isSent else { return }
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
        let payload = LoopAPNSPayload(
            type: .carbs,
            carbsAmount: grams,
            absorptionTime: food.hours,
            foodType: food.icon,
            consumedDate: Date(),
            otp: otp
        )
        service.sendCarbsViaAPNS(payload: payload, origin: origin) { success, errorMessage in
            DispatchQueue.main.async {
                isSending = false
                guard success else {
                    return fail(errorMessage ?? "Failed to send carbs. Check your Loop APNS configuration.")
                }
                isSent = true
                TOTPService.shared.markTOTPAsUsed(qrCodeURL: qrCodeURL)
                QuickPickMealsManager.shared.recordMeal(carbs: grams)
                SecondHalfReminder.shared.remove(plan)
                alertMessage = RemoteCommandMessage.sent
                showAlert = true
            }
        }
    }

    private func fail(_ message: String) {
        alertMessage = message
        showAlert = true
    }
}
