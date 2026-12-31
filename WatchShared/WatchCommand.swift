// LoopFollow
// WatchCommand.swift

import Foundation

/// A request from the watch. The phone validates it against its own settings and
/// guardrails and sends it with the same code path as its Remote screens.
struct WatchCommand: Codable, Equatable {
    static let messageKey = "watchCommand"
    /// The phone ignores commands older than this, so a delayed delivery is never acted on.
    static let maxAge: TimeInterval = 60

    enum Action: Codable, Hashable {
        case bolus(units: Double)
        /// Loop sends carbs only; Trio may add fat, protein and a bolus in the same command.
        /// `absorptionHours` is for Loop; nil means Loop's default.
        case meal(carbs: Double, fat: Double, protein: Double, bolus: Double, consumedAt: Date, absorptionHours: Double? = nil)
        case startOverride(presetID: String)
        case cancelOverride
        case startTempTarget(presetID: String)
        case cancelTempTarget
        case snoozeAlarm
        /// Snoozes all alarms until the date, as the phone's "Snooze all" does; nil ends the snooze.
        case snoozeAll(until: Date?)
    }

    let id: UUID
    let createdAt: Date
    let action: Action

    init(action: Action) {
        id = UUID()
        createdAt = Date()
        self.action = action
    }
}

extension WatchCommand.Action {
    /// Short name for logs.
    var name: String {
        switch self {
        case .bolus: "bolus"
        case .meal: "meal"
        case .startOverride: "startOverride"
        case .cancelOverride: "cancelOverride"
        case .startTempTarget: "startTempTarget"
        case .cancelTempTarget: "cancelTempTarget"
        case .snoozeAlarm: "snoozeAlarm"
        case .snoozeAll: "snoozeAll"
        }
    }

    /// Whether the command can deliver insulin.
    var deliversInsulin: Bool {
        switch self {
        case .bolus: true
        case let .meal(_, _, _, bolus, _, _): bolus > 0
        default: false
        }
    }

    /// A meal with this absorption time; any other action unchanged.
    func withAbsorption(hours: Double) -> Self {
        guard case let .meal(carbs, fat, protein, bolus, consumedAt, _) = self else { return self }
        return .meal(carbs: carbs, fat: fat, protein: protein, bolus: bolus, consumedAt: consumedAt, absorptionHours: hours)
    }
}

/// The food buttons of the phone's Loop carbs screen, with the same absorption times.
enum WatchFoodType: String, CaseIterable {
    case lollipop = "🍭"
    case taco = "🌮"
    case pizza = "🍕"

    /// `lollipopMinutes` is the phone's 🍭 Absorption Time setting.
    func absorptionHours(lollipopMinutes: Int) -> Double {
        switch self {
        case .lollipop: Double(lollipopMinutes) / 60
        case .taco: 3
        case .pizza: 5
        }
    }

    /// "30 min", "3 h", "1.5 h"
    static func text(hours: Double) -> String {
        if hours < 1 { return "\(Int((hours * 60).rounded())) min" }
        return hours == hours.rounded() ? "\(Int(hours)) h" : String(format: "%.1f h", hours)
    }
}

struct WatchCommandReply: Codable, Equatable {
    static let messageKey = "watchCommandReply"

    let success: Bool
    let message: String
}

enum WatchMessageKey {
    /// Watch → phone: asks for the current state; the reply carries `WatchState.contextKey`.
    static let requestState = "requestState"
}
