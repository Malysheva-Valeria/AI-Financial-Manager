//
//  AuthEndpoint.swift
//  Pet-IOS-Project
//
//  Auth API Endpoints (maps to /api/v1/auth/*)
//

import Foundation

class AuthEndpoint {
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
}
