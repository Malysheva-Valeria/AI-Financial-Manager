// Generic API client for the FastAPI backend.

import Foundation

class APIClient {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    static let shared = APIClient()

    private let baseURL: String
    private let session: URLSession
    private var accessToken: String?
    /// Where the refresh token lives and where a refreshed pair is saved (the Keychain in the app).
    private let tokenStore: StorageServiceProtocol?
    private let notificationCenter: NotificationCenter

    /// Result of exchanging the refresh token.
    enum RefreshOutcome {
        case refreshed
        /// The server said the refresh token is no good (401/403), or there is none: sign out.
        case rejected
        /// Offline, timeout, 5xx, 429…: the refresh token may still be valid, so keep the session.
        case failed(NetworkError)
    }

    /// Coalesces concurrent 401s into a single refresh call instead of
    /// firing one refresh request per failed request.
    private var refreshTask: Task<RefreshOutcome, Never>?
    /// Bumped on sign-out so a late refresh cannot restore cleared tokens.
    private var sessionGeneration = 0

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = APIConfig.timeout
        // No on-disk HTTP cache: GET answers are transactions/budgets and would stay in
        // Library/Caches after logout. The app never relies on HTTP caching.
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config)
        self.baseURL = APIConfig.baseURL
        self.tokenStore = KeychainManager.shared
        self.notificationCenter = .default
        self.accessToken = KeychainManager.shared.loadToken()
    }

    /// For tests: a stubbed session (URLProtocol), a fixed token and, optionally, an in-memory
    /// token store (no store = no refresh token, so a 401 signs out).
    init(session: URLSession, baseURL: String = "https://api.test/api/v1", accessToken: String? = nil,
         tokenStore: StorageServiceProtocol? = nil, notificationCenter: NotificationCenter = NotificationCenter()) {
        self.session = session
        self.baseURL = baseURL
        self.accessToken = accessToken
        self.tokenStore = tokenStore
        self.notificationCenter = notificationCenter
    }

    /// Header that makes a POST safe to repeat: the API returns the first result for a key it saw.
    static let idempotencyHeader = "Idempotency-Key"

    // MARK: - Token Management

    func setAccessToken(_ token: String) {
        self.accessToken = token
    }

    func clearAccessToken() {
        self.accessToken = nil
        sessionGeneration += 1
    }

    /// Wait for an in-flight refresh before logout revokes the token.
    func awaitPendingRefresh() async {
        _ = await refreshTask?.value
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

        // The token this request goes out with; compared on a 401 (see below).
        let sentToken = requiresAuth ? accessToken : nil
        if let token = sentToken {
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
            // Another request already refreshed: retry instead of reusing a rotated token.
            if accessToken != sentToken {
                guard accessToken != nil else { throw NetworkError.unauthorized }
                return try await self.request(endpoint, method: method, body: body, requiresAuth: requiresAuth,
                                              headers: headers, allowRefresh: false)
            }
            switch await refreshAccessToken() {
            case .refreshed:
                // Retry once with the freshly-refreshed token; never refresh twice for one request.
                return try await self.request(endpoint, method: method, body: body, requiresAuth: requiresAuth,
                                              headers: headers, allowRefresh: false)
            case .rejected:
                signalSessionExpired()
                throw NetworkError.unauthorized
            case .failed(let error):
                // A refresh that merely didn't get through (metro, 5xx, rate limit) must not sign the
                // user out: show the network error; the next request refreshes again.
                throw error
            }
        }
    }

    /// The refresh token is gone or rejected: tell the app once, so it can sign the user out
    /// instead of leaving every screen failing with "Unauthorized".
    private func signalSessionExpired() {
        guard accessToken != nil else { return }   // already signed out / signalled
        accessToken = nil
        notificationCenter.post(name: .sessionExpired, object: nil)
    }

    /// Exchanges the stored refresh token for a new access/refresh pair.
    /// Concurrent callers share a single in-flight refresh.
    private func refreshAccessToken() async -> RefreshOutcome {
        if let existing = refreshTask {
            return await existing.value
        }

        let generation = sessionGeneration
        let task = Task<RefreshOutcome, Never> { [weak self] in
            guard let self, let store = self.tokenStore, let refreshToken = store.loadRefreshToken() else {
                return .rejected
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
                // Signed out during the refresh: drop the new pair.
                guard self.sessionGeneration == generation else { return .failed(.unauthorized) }
                self.setAccessToken(pair.accessToken)
                store.saveToken(pair.accessToken)
                if let newRefreshToken = pair.refreshToken {
                    store.saveRefreshToken(newRefreshToken)
                }
                return .refreshed
            } catch let error as NetworkError {
                // After a sign-out a refused refresh says nothing about the session that follows.
                guard self.sessionGeneration == generation else { return .failed(error) }
                return Self.refreshOutcome(for: error)
            } catch {
                return .failed(.networkFailure(error))
            }
        }
        refreshTask = task

        let result = await task.value
        refreshTask = nil
        return result
    }

    /// Only an explicit "no" from /auth/refresh ends the session; everything else is retryable.
    static func refreshOutcome(for error: NetworkError) -> RefreshOutcome {
        switch error {
        case .unauthorized, .httpError(403, _):
            return .rejected
        default:
            return .failed(error)
        }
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
