// Auth service abstraction.

import Foundation

protocol AuthServiceProtocol {
    func login(email: String, password: String) async throws -> TokenResponse
    func register(email: String, password: String) async throws -> TokenResponse
    func refresh(refreshToken: String) async throws -> TokenResponse
}

extension AuthEndpoint: AuthServiceProtocol {}
