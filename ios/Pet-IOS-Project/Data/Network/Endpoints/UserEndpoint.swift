//
//  UserEndpoint.swift
//  Pet-IOS-Project
//
//  User profile and settings API calls (maps to /api/v1/users/*)
//

import Foundation

// Minimal response shape returned by PUT /users/me/settings (backend UserResponse)
struct UserSettingsResponse: Decodable {
    let id: Int
    let email: String
    let trackingMode: String
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case email
        case trackingMode = "tracking_mode"
        case createdAt = "created_at"
    }
}

class UserEndpoint {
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
