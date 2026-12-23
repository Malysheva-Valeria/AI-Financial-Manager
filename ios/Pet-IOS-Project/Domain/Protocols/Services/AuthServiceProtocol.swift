// Auth service abstraction.

import Foundation

protocol AuthServiceProtocol {
    func login(email: String, password: String) async throws -> TokenResponse
    func register(email: String, password: String) async throws -> TokenResponse
    func refresh(refreshToken: String) async throws -> TokenResponse
}

protocol PasswordResetServiceProtocol {
    func requestPasswordReset(email: String) async throws
    func resetPassword(email: String, code: String, newPassword: String) async throws -> TokenResponse
}

extension AuthEndpoint: AuthServiceProtocol {}
extension AuthEndpoint: PasswordResetServiceProtocol {}
