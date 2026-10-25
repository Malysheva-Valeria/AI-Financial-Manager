//
//  APIClient.swift
//  Pet-IOS-Project
//
//  Generic API Client for FastAPI backend
//

import Foundation

class APIClient {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    static let shared = APIClient()

    private let baseURL: String
    private let session: URLSession
    private var accessToken: String?

    /// Coalesces concurrent 401s into a single refresh call instead of
    /// firing one refresh request per failed request.
    private var refreshTask: Task<Bool, Never>?

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = APIConfig.timeout
        self.session = URLSession(configuration: config)
        self.baseURL = APIConfig.baseURL
        self.accessToken = KeychainManager.shared.loadToken()
    }

    /// For tests: a stubbed session (URLProtocol) and a fixed token, no Keychain.
    init(session: URLSession, baseURL: String = "https://api.test/api/v1", accessToken: String? = nil) {
        self.session = session
        self.baseURL = baseURL
        self.accessToken = accessToken
    }

    /// Header that makes a POST safe to repeat: the API returns the first result for a key it saw.
    static let idempotencyHeader = "Idempotency-Key"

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
        requiresAuth: Bool = true,
        headers: [String: String] = [:]
    ) async throws -> T {
        // Reads are safe to repeat; so is a write carrying an Idempotency-Key (the server
        // answers a repeat with the first result). Other writes could create a duplicate.
        let repeatable = method == .get || headers[Self.idempotencyHeader] != nil
        guard repeatable else {
            return try await request(endpoint, method: method, body: body, requiresAuth: requiresAuth,
                                     headers: headers, allowRefresh: true)
        }
        return try await Self.withRetry {
            try await self.request(endpoint, method: method, body: body, requiresAuth: requiresAuth,
                                   headers: headers, allowRefresh: true)
        }
    }

    /// Retries an operation after transient failures (offline, timeout, 5xx) with growing pauses.
    /// Anything else (4xx, 401, decoding, cancellation) is thrown immediately.
    static func withRetry<T>(
        delays: [UInt64] = [500_000_000, 1_500_000_000],
        _ operation: () async throws -> T
    ) async throws -> T {
        var attempt = 0
        while true {
            do {
                return try await operation()
            } catch let error as NetworkError where error.isTransient && attempt < delays.count {
                try await Task.sleep(nanoseconds: delays[attempt])   // throws if the screen went away
                attempt += 1
            }
        }
    }

    private func request<T: Decodable>(
        _ endpoint: String,
        method: HTTPMethod,
        body: Encodable?,
        requiresAuth: Bool,
        headers: [String: String],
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
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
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
            throw NetworkError.from(transportError: error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.unknown
        }

        do {
            return try ResponseHandler.handle(data: data, response: httpResponse)
        } catch NetworkError.unauthorized where requiresAuth && allowRefresh {
            guard await refreshAccessToken() else {
                signalSessionExpired()
                throw NetworkError.unauthorized
            }
            // Retry once with the freshly-refreshed token; never refresh twice for one request.
            return try await self.request(endpoint, method: method, body: body, requiresAuth: requiresAuth,
                                          headers: headers, allowRefresh: false)
        }
    }

    /// The refresh token is gone or rejected: tell the app once, so it can sign the user out
    /// instead of leaving every screen failing with "Unauthorized".
    private func signalSessionExpired() {
        guard accessToken != nil else { return }   // already signed out / signalled
        accessToken = nil
        NotificationCenter.default.post(name: .sessionExpired, object: nil)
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
                    headers: [:],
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

extension Notification.Name {
    /// Posted by APIClient when a 401 could not be fixed by refreshing the token.
    static let sessionExpired = Notification.Name("sessionExpired")
}
