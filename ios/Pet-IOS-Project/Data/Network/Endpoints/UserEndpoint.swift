// User profile and settings API (/api/v1/users).

import Foundation

// Minimal response shape returned by PUT /users/me/settings (backend UserResponse)
struct UserSettingsResponse: Decodable {
    let id: Int
    let email: String
    let trackingMode: String
    let createdAt: String
    /// Optional so an older API without the field still decodes (treated as off).
    let cashReminderEnabled: Bool?
    /// "ACCOUNTANT" or "BUDDY"; optional for an older API.
    let advisorTone: String?
    /// "MONTHLY" or "IRREGULAR"; optional for an older API.
    let incomeMode: String?

    enum CodingKeys: String, CodingKey {
        case id
        case email
        case trackingMode = "tracking_mode"
        case createdAt = "created_at"
        case cashReminderEnabled = "cash_reminder_enabled"
        case advisorTone = "advisor_tone"
        case incomeMode = "income_mode"
    }
}

class UserEndpoint {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    private let client = APIClient.shared

    /// PUT /api/v1/users/me/settings — update tracking mode (and optional Monobank token)
    func updateSettings(trackingMode: TrackingMode, monobankToken: String? = nil) async throws {
        struct UpdateSettingsRequest: Encodable {
            let trackingMode: String
            let monoToken: String?

            enum CodingKeys: String, CodingKey {
                case trackingMode = "tracking_mode"
                case monoToken = "mono_token"
            }
        }

        let body = UpdateSettingsRequest(
            trackingMode: trackingMode.rawValue,
            monoToken: monobankToken
        )

        let _: UserSettingsResponse = try await client.request(
            "/users/me/settings",
            method: .put,
            body: body
        )
    }

    /// PUT /api/v1/users/me/settings with only `cash_reminder_enabled` (other fields untouched).
    func updateCashReminder(enabled: Bool) async throws -> UserSettingsResponse {
        struct Body: Encodable {
            let cashReminderEnabled: Bool
            enum CodingKeys: String, CodingKey { case cashReminderEnabled = "cash_reminder_enabled" }
        }
        return try await client.request("/users/me/settings", method: .put, body: Body(cashReminderEnabled: enabled))
    }

    /// PUT /api/v1/users/me/settings with only `advisor_tone`.
    func updateAdvisorTone(_ tone: AdvisorTone) async throws -> UserSettingsResponse {
        struct Body: Encodable {
            let advisorTone: String
            enum CodingKeys: String, CodingKey { case advisorTone = "advisor_tone" }
        }
        return try await client.request("/users/me/settings", method: .put, body: Body(advisorTone: tone.rawValue))
    }

    /// PUT /api/v1/users/me/settings with only `income_mode`.
    func updateIncomeMode(_ mode: IncomeMode) async throws -> UserSettingsResponse {
        struct Body: Encodable {
            let incomeMode: String
            enum CodingKeys: String, CodingKey { case incomeMode = "income_mode" }
        }
        return try await client.request("/users/me/settings", method: .put, body: Body(incomeMode: mode.rawValue))
    }

    /// GET /api/v1/users/me — fetch current user profile
    func getCurrentUser() async throws -> UserSettingsResponse {
        return try await client.request("/users/me")
    }

    /// DELETE /api/v1/users/me — permanently delete the account and all its data
    func deleteAccount() async throws {
        struct EmptyResponse: Codable {}
        let _: EmptyResponse = try await client.request(
            "/users/me",
            method: .delete
        )
    }
}

extension Error {
    /// Monobank-related API errors in the user's language (the API answers 400 with English text).
    var monobankUserMessage: String {
        if case .httpError(400, let detail?)? = self as? NetworkError {
            if detail.localizedCaseInsensitiveContains("Invalid Monobank token") {
                return "monobank_invalid_token".localized
            }
            if detail.localizedCaseInsensitiveContains("token is required") {
                return "Please enter your Monobank token".localized
            }
        }
        return userMessage(fallback: "Failed to save settings. Please try again.".localized)
    }
}
