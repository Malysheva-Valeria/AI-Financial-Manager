//
//  AuthDTO.swift
//  Pet-IOS-Project
//
//  Auth Data Transfer Objects (matches backend Pydantic schemas)
//

import Foundation

// MARK: - Login Request

struct LoginRequest: Codable {
    let email: String
    let password: String
}

// MARK: - Login Response

struct LoginResponse: Codable {
    let accessToken: String
    let tokenType: String
    let user: UserDTO
    
    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case user
    }
}

// MARK: - Register Request

struct RegisterRequest: Codable {
    let email: String
    let password: String
    let trackingMode: String  // "AUTO_MONO" or "MANUAL"
    let monobankToken: String?
    
    enum CodingKeys: String, CodingKey {
        case email
        case password
        case trackingMode = "tracking_mode"
        case monobankToken = "monobank_token"
    }
}

// MARK: - Register Response

struct RegisterResponse: Codable {
    let user: UserDTO
    let message: String
}

// MARK: - User DTO

struct UserDTO: Codable {
    let id: String  // UUID as string
    let email: String
    let trackingMode: String
    let monobankToken: String?
    let monobankAccountId: String?
    let cashReminderEnabled: Bool
    let isPremium: Bool
    let createdAt: String  // ISO date string
    
    enum CodingKeys: String, CodingKey {
        case id
        case email
        case trackingMode = "tracking_mode"
        case monobankToken = "monobank_token"
        case monobankAccountId = "monobank_account_id"
        case cashReminderEnabled = "cash_reminder_enabled"
        case isPremium = "is_premium"
        case createdAt = "created_at"
    }
    
    // Convert to Domain Entity
    func toDomain() -> User? {
        guard let mode = TrackingMode(rawValue: trackingMode) else { return nil }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = iso.date(from: createdAt)
            ?? ISO8601DateFormatter().date(from: createdAt)
            ?? Date()

        return User(
            id: id,
            email: email,
            trackingMode: mode,
            monobankToken: monobankToken,
            monobankAccountId: monobankAccountId,
            cashReminderEnabled: cashReminderEnabled,
            isPremium: isPremium,
            createdAt: date
        )
    }
}
