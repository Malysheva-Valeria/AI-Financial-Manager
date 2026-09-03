//
//  APIClient.swift
//  Pet-IOS-Project
//
//  Generic API Client for FastAPI backend
//

import Foundation

class APIClient {
    static let shared = APIClient()

    private let baseURL = APIConfig.baseURL
    private let session: URLSession
    private var accessToken: String?

    /// Coalesces concurrent 401s into a single refresh call instead of
    /// firing one refresh request per failed request.
    private var refreshTask: Task<Bool, Never>?

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = APIConfig.timeout
        self.session = URLSession(configuration: config)
        self.accessToken = KeychainManager.shared.loadToken()
    }

    // MARK: - Token Management

    func setAccessToken(_ token: String) {
        self.accessToken = token
    }

    func clearAccessToken() {
        self.accessToken = nil
    }

    // MARK: - Generic Request

    func request<T: Decodable>(
        _ endpoint: String,
        method: HTTPMethod = .get,
        body: Encodable? = nil,
        requiresAuth: Bool = true
    ) async throws -> T {
        try await request(endpoint, method: method, body: body, requiresAuth: requiresAuth, allowRefresh: true)
    }

    private func request<T: Decodable>(
        _ endpoint: String,
        method: HTTPMethod,
        body: Encodable?,
        requiresAuth: Bool,
        allowRefresh: Bool
    ) async throws -> T {
        guard let url = URL(string: baseURL + endpoint) else {
            throw NetworkError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        if requiresAuth, let token = accessToken {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        if let body = body {
            do {
                request.httpBody = try JSONEncoder().encode(body)
            } catch {
                throw NetworkError.encodingError(error)
            }
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw NetworkError.networkFailure(error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.unknown
        }

        do {
            return try ResponseHandler.handle(data: data, response: httpResponse)
        } catch NetworkError.unauthorized where requiresAuth && allowRefresh {
            guard await refreshAccessToken() else {
                throw NetworkError.unauthorized
            }
            // Retry once with the freshly-refreshed token; never refresh twice for one request.
            return try await self.request(endpoint, method: method, body: body, requiresAuth: requiresAuth, allowRefresh: false)
        }
    }

    /// Exchanges the stored refresh token for a new access/refresh pair.
    /// Concurrent callers share a single in-flight refresh.
    private func refreshAccessToken() async -> Bool {
        if let existing = refreshTask {
            return await existing.value
        }

        let task = Task<Bool, Never> { [weak self] in
            guard let self, let refreshToken = KeychainManager.shared.loadRefreshToken() else {
                return false
            }
            do {
                let pair: TokenResponse = try await self.request(
                    "/auth/refresh",
                    method: .post,
                    body: RefreshTokenRequest(refreshToken: refreshToken),
                    requiresAuth: false,
                    allowRefresh: false
                )
                self.setAccessToken(pair.accessToken)
                KeychainManager.shared.saveToken(pair.accessToken)
                if let newRefreshToken = pair.refreshToken {
                    KeychainManager.shared.saveRefreshToken(newRefreshToken)
                }
                return true
            } catch {
                return false
            }
        }
        refreshTask = task

        let result = await task.value
        refreshTask = nil
        return result
    }
}

// MARK: - HTTP Methods

enum HTTPMethod: String {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}
