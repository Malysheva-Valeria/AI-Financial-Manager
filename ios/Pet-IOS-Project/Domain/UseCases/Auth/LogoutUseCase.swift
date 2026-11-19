import Foundation

class LogoutUseCase {
    nonisolated deinit {}

    private let storage: StorageServiceProtocol
    /// Best-effort POST /auth/logout; errors are ignored.
    /// `@concurrent` avoids a crash with closures from the test target.
    private let revokeRefreshToken: @concurrent (String) async -> Void

    /// Waits for an in-flight token refresh.
    private let waitForRefresh: @concurrent () async -> Void

    static let revokeOnServer: @concurrent (String) async -> Void = { @MainActor refreshToken in
        try? await AuthEndpoint().logout(refreshToken: refreshToken)
    }

    static let waitForRefreshInFlight: @concurrent () async -> Void = { @MainActor in
        await APIClient.shared.awaitPendingRefresh()
    }

    init() {
        self.storage = KeychainManager.shared
        self.revokeRefreshToken = LogoutUseCase.revokeOnServer
        self.waitForRefresh = LogoutUseCase.waitForRefreshInFlight
    }

    init(storage: StorageServiceProtocol,
         revokeRefreshToken: @escaping @concurrent (String) async -> Void = LogoutUseCase.revokeOnServer,
         waitForRefresh: @escaping @concurrent () async -> Void = LogoutUseCase.waitForRefreshInFlight) {
        self.storage = storage
        self.revokeRefreshToken = revokeRefreshToken
        self.waitForRefresh = waitForRefresh
    }

    /// Revoke this device's refresh token on the server.
    func revokeSessionOnServer() async {
        // Wait for an in-flight refresh so the current refresh token is revoked.
        await waitForRefresh()
        guard let refreshToken = storage.loadRefreshToken() else { return }
        await revokeRefreshToken(refreshToken)
    }

    func execute() async throws {
        // Stop pushes to this device while we still hold a valid access token.
        await PushRegistrationService.shared.unregister()
        // The reminder belongs to this account; the next one restores it from the server on login.
        CashReminderService.shared.cancel()
        // Revoke the refresh token on the server (best effort), then clear local state.
        await revokeSessionOnServer()
        storage.deleteToken()
        storage.deleteRefreshToken()
        APIClient.shared.clearAccessToken()
        WidgetSnapshotStore.clear()
    }
}
