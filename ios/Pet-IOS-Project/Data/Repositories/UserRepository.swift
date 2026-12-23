// UserRepositoryProtocol backed by UserEndpoint.

import Foundation

class UserRepository: UserRepositoryProtocol {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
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
            createdAt: parseDate(dto.createdAt),
            cashReminderEnabled: dto.cashReminderEnabled ?? false,
            advisorTone: dto.advisorTone.flatMap(AdvisorTone.init(rawValue:)) ?? .accountant,
            incomeMode: dto.incomeMode.flatMap(IncomeMode.init(rawValue:)) ?? .monthly
        )
    }

    func updateCashReminder(enabled: Bool) async throws -> Bool {
        let dto = try await endpoint.updateCashReminder(enabled: enabled)
        return dto.cashReminderEnabled ?? enabled
    }

    func updateAdvisorTone(_ tone: AdvisorTone) async throws -> AdvisorTone {
        let dto = try await endpoint.updateAdvisorTone(tone)
        return dto.advisorTone.flatMap(AdvisorTone.init(rawValue:)) ?? tone
    }

    func updateIncomeMode(_ mode: IncomeMode) async throws -> IncomeMode {
        let dto = try await endpoint.updateIncomeMode(mode)
        return dto.incomeMode.flatMap(IncomeMode.init(rawValue:)) ?? mode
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
