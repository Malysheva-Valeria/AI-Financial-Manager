//
//  UserRepositoryProtocol.swift
//  Pet-IOS-Project
//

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
}

protocol UserRepositoryProtocol {
    func getCurrentUser() async throws -> UserProfile
    func updateSettings(trackingMode: TrackingMode, monobankToken: String?) async throws
    /// Saves only the reminder flag; returns the value the server stored.
    func updateCashReminder(enabled: Bool) async throws -> Bool
    func deleteAccount() async throws
}
