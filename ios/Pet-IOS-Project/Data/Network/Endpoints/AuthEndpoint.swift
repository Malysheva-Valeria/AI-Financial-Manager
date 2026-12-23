// Auth API (/api/v1/auth).

import Foundation

class AuthEndpoint {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    private let client = APIClient.shared

    /// POST /api/v1/auth/login
    func login(email: String, password: String) async throws -> TokenResponse {
        let request = LoginRequest(email: email, password: password)
        return try await client.request(
            "/auth/login",
            method: .post,
            body: request,
            requiresAuth: false
        )
    }

    /// POST /api/v1/auth/register
    func register(email: String, password: String) async throws -> TokenResponse {
        let request = RegisterRequest(email: email, password: password)
        return try await client.request(
            "/auth/register",
            method: .post,
            body: request,
            requiresAuth: false
        )
    }

    /// POST /api/v1/auth/refresh
    func refresh(refreshToken: String) async throws -> TokenResponse {
        let request = RefreshTokenRequest(refreshToken: refreshToken)
        return try await client.request(
            "/auth/refresh",
            method: .post,
            body: request,
            requiresAuth: false
        )
    }

    /// POST /api/v1/auth/password/forgot — emails a 6-digit code (same answer for unknown emails).
    func requestPasswordReset(email: String) async throws {
        let _: DetailResponse = try await client.request(
            "/auth/password/forgot",
            method: .post,
            body: ForgotPasswordRequest(email: email),
            requiresAuth: false
        )
    }

    /// POST /api/v1/auth/password/reset — sets the new password and signs in.
    func resetPassword(email: String, code: String, newPassword: String) async throws -> TokenResponse {
        try await client.request(
            "/auth/password/reset",
            method: .post,
            body: ResetPasswordRequest(email: email, code: code, newPassword: newPassword),
            requiresAuth: false
        )
    }

    /// POST /api/v1/auth/logout — revokes this device's refresh token on the server (204, safe to
    /// repeat). Not authenticated: it only needs the refresh token itself.
    func logout(refreshToken: String) async throws {
        struct Empty: Codable {}
        let _: Empty = try await client.request(
            "/auth/logout",
            method: .post,
            body: RefreshTokenRequest(refreshToken: refreshToken),
            requiresAuth: false
        )
    }
}
