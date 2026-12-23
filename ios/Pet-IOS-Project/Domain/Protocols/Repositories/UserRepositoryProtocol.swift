import Foundation

/// Domain-level view of the current user's profile — deliberately not the
/// wire-format UserSettingsResponse DTO, so Domain doesn't depend on Data.
struct UserProfile {
    let id: Int
    let email: String
    let trackingMode: TrackingMode
    let createdAt: Date
    /// Daily cash-logging reminder (a local notification at 21:00, manual mode only).
    var cashReminderEnabled: Bool = false
    /// How the AI advisor talks to the user (the numbers and verdicts do not change).
    var advisorTone: AdvisorTone = .accountant
    /// Monthly salary or irregular money (pocket money, gigs).
    var incomeMode: IncomeMode = .monthly
}

/// How money comes in, stored on the server (`income_mode`).
enum IncomeMode: String, CaseIterable, Identifiable {
    /// A salary once a month: the plan uses the budget's monthly income.
    case monthly = "MONTHLY"
    /// Pocket money, gigs: the plan uses the money actually received.
    case irregular = "IRREGULAR"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .monthly: return "Monthly".localized
        case .irregular: return "Irregular".localized
        }
    }
}

/// Advisor voice, stored on the server (`advisor_tone`).
enum AdvisorTone: String, CaseIterable, Identifiable {
    /// Formal, precise.
    case accountant = "ACCOUNTANT"
    /// Casual, teasing friend.
    case buddy = "BUDDY"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accountant: return "Accountant".localized
        case .buddy: return "Buddy".localized
        }
    }
}

protocol UserRepositoryProtocol {
    func getCurrentUser() async throws -> UserProfile
    func updateSettings(trackingMode: TrackingMode, monobankToken: String?) async throws
    /// Saves only the reminder flag; returns the value the server stored.
    func updateCashReminder(enabled: Bool) async throws -> Bool
    /// Saves only the advisor tone; returns the tone the server stored.
    func updateAdvisorTone(_ tone: AdvisorTone) async throws -> AdvisorTone
    /// Saves only the income mode; returns the mode the server stored.
    func updateIncomeMode(_ mode: IncomeMode) async throws -> IncomeMode
    func deleteAccount() async throws
}

extension UserRepositoryProtocol {
    func updateIncomeMode(_ mode: IncomeMode) async throws -> IncomeMode {
        throw NetworkError.unknown
    }
}
