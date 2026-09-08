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
}

protocol UserRepositoryProtocol {
    func getCurrentUser() async throws -> UserProfile
    func updateSettings(trackingMode: TrackingMode, monobankToken: String?) async throws
    func deleteAccount() async throws
}
