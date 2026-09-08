//
//  UserRepository.swift
//  Pet-IOS-Project
//
//  Concrete UserRepositoryProtocol backed by UserEndpoint — converts the
//  wire-format UserSettingsResponse into the Domain-level UserProfile.
//

import Foundation

class UserRepository: UserRepositoryProtocol {
    private let endpoint: UserEndpoint

    init() {
        self.endpoint = UserEndpoint()
    }

    init(endpoint: UserEndpoint) {
        self.endpoint = endpoint
    }

    func getCurrentUser() async throws -> UserProfile {
        let dto = try await endpoint.getCurrentUser()
        guard let mode = TrackingMode(rawValue: dto.trackingMode) else {
            throw NetworkError.decodingError(NSError(domain: "UserRepository", code: 0))
        }
        return UserProfile(
            id: dto.id,
            email: dto.email,
            trackingMode: mode,
            createdAt: parseDate(dto.createdAt)
        )
    }

    func updateSettings(trackingMode: TrackingMode, monobankToken: String?) async throws {
        try await endpoint.updateSettings(trackingMode: trackingMode, monobankToken: monobankToken)
    }

    func deleteAccount() async throws {
        try await endpoint.deleteAccount()
    }

    private func parseDate(_ string: String) -> Date {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: string) { return date }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: string) ?? Date()
    }
}
