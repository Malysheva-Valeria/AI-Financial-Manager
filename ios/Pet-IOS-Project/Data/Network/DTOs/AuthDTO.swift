//
//  AuthDTO.swift
//  Pet-IOS-Project
//
//  Auth Data Transfer Objects (matches backend Pydantic schemas exactly —
//  /auth/register, /auth/login, and /auth/refresh all return TokenResponse)
//

import Foundation

// MARK: - Login / Register Requests

struct LoginRequest: Encodable {
    let email: String
    let password: String
}

struct RegisterRequest: Encodable {
    let email: String
    let password: String
}

struct RefreshTokenRequest: Encodable {
    let refreshToken: String

    enum CodingKeys: String, CodingKey {
        case refreshToken = "refresh_token"
    }
}

// MARK: - Token Response

/// Shared response shape for /auth/register, /auth/login, and /auth/refresh.
struct TokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String?
    let tokenType: String

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case tokenType = "token_type"
    }
}
