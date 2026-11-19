// ResponseHandler, the single path for every network response.

import XCTest
@testable import Pet_IOS_Project

final class ResponseHandlerTests: XCTestCase {

    private struct EmptyResponse: Decodable {}
    private struct Item: Decodable, Equatable { let id: Int }

    private func response(_ status: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: status, httpVersion: nil, headerFields: nil)!
    }

    // MARK: - DELETE 204 No Content

    func test_204NoContent_emptyBody_decodesEmptyResponseWithoutThrowing() throws {
        let decoded: EmptyResponse = try ResponseHandler.handle(data: Data(), response: response(204))
        _ = decoded // just needs to not throw
    }

    func test_204NoContent_withBody_stillDecodesNormally() throws {
        let data = #"{"id": 5}"#.data(using: .utf8)!
        let decoded: Item = try ResponseHandler.handle(data: data, response: response(204))
        XCTAssertEqual(decoded, Item(id: 5))
    }

    // MARK: - Success paths

    func test_200_decodesBody() throws {
        let data = #"{"id": 1}"#.data(using: .utf8)!
        let decoded: Item = try ResponseHandler.handle(data: data, response: response(200))
        XCTAssertEqual(decoded, Item(id: 1))
    }

    func test_201_decodesBody() throws {
        let data = #"{"id": 2}"#.data(using: .utf8)!
        let decoded: Item = try ResponseHandler.handle(data: data, response: response(201))
        XCTAssertEqual(decoded, Item(id: 2))
    }

    func test_2xx_malformedBody_throwsDecodingError() {
        let data = #"{"not_id": 1}"#.data(using: .utf8)!
        do {
            let _: Item = try ResponseHandler.handle(data: data, response: response(200))
            XCTFail("Expected decodingError to be thrown")
        } catch let error as NetworkError {
            if case .decodingError = error { return }
            XCTFail("Unexpected error: \(error)")
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    // MARK: - Error paths

    func test_401_throwsUnauthorized() {
        do {
            let _: EmptyResponse = try ResponseHandler.handle(data: Data(), response: response(401))
            XCTFail("Expected unauthorized to be thrown")
        } catch let error as NetworkError {
            if case .unauthorized = error { return }
            XCTFail("Unexpected error: \(error)")
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func test_422_withStringDetail_extractsMessage() {
        let data = #"{"detail": "Email already registered"}"#.data(using: .utf8)!
        do {
            let _: EmptyResponse = try ResponseHandler.handle(data: data, response: response(422))
            XCTFail("Expected httpError to be thrown")
        } catch let error as NetworkError {
            guard case .httpError(422, let message) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(message, "Email already registered")
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func test_422_withValidationArrayDetail_joinsMessages() {
        // FastAPI's automatic request-validation shape: detail is an array of {loc, msg, type}.
        let data = """
        {"detail": [{"loc": ["body", "email"], "msg": "field required", "type": "missing"},
                     {"loc": ["body", "password"], "msg": "too short", "type": "value_error"}]}
        """.data(using: .utf8)!
        do {
            let _: EmptyResponse = try ResponseHandler.handle(data: data, response: response(422))
            XCTFail("Expected httpError to be thrown")
        } catch let error as NetworkError {
            guard case .httpError(422, let message) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(message, "field required; too short")
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func test_500_withDetail_usesDetailMessage() {
        let data = #"{"detail": "Database unavailable"}"#.data(using: .utf8)!
        do {
            let _: EmptyResponse = try ResponseHandler.handle(data: data, response: response(500))
            XCTFail("Expected httpError to be thrown")
        } catch let error as NetworkError {
            guard case .httpError(500, let message) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(message, "Database unavailable")
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func test_500_withoutDetail_usesFallbackMessage() {
        do {
            let _: EmptyResponse = try ResponseHandler.handle(data: Data(), response: response(500))
            XCTFail("Expected httpError to be thrown")
        } catch let error as NetworkError {
            guard case .httpError(500, let message) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertNil(message)
            // The user-facing fallback lives in errorDescription, not in the payload.
            XCTAssertEqual(error.errorDescription, "Server error. Please try again later".localized)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func test_404_withoutDetail_hasNilMessage() {
        do {
            let _: EmptyResponse = try ResponseHandler.handle(data: Data(), response: response(404))
            XCTFail("Expected httpError to be thrown")
        } catch let error as NetworkError {
            guard case .httpError(404, let message) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertNil(message)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    // MARK: - New backend error envelope / rate limiting

    func test_422_withAppErrorEnvelope_extractsMessage() {
        // Domain rule violations use the {"error", "details", "path"} envelope.
        let data = #"{"error": "Description cannot be empty", "details": {}, "path": "/api/v1/transactions/"}"#.data(using: .utf8)!
        XCTAssertEqual(ResponseHandler.errorDetail(from: data), "Description cannot be empty")
    }

    func test_429_throwsRateLimitedWithRetryAfter() {
        let headers = ["Retry-After": "42"]
        let resp = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 429, httpVersion: nil, headerFields: headers)!
        let body = #"{"error": "Too many requests", "details": {"retry_after_seconds": 42}}"#.data(using: .utf8)!
        do {
            let _: EmptyResponse = try ResponseHandler.handle(data: body, response: resp)
            XCTFail("Expected rateLimited")
        } catch NetworkError.rateLimited(let seconds) {
            XCTAssertEqual(seconds, 42)
            XCTAssertEqual(NetworkError.rateLimited(retryAfter: 42).errorDescription,
                           String(format: "Too many requests. Try again in %d s.".localized, 42))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func test_transportErrors_mapToOfflineAndTimeout() {
        if case .offline = NetworkError.from(transportError: URLError(.notConnectedToInternet)) {} else { XCTFail("offline") }
        if case .offline = NetworkError.from(transportError: URLError(.cannotConnectToHost)) {} else { XCTFail("host down") }
        if case .timeout = NetworkError.from(transportError: URLError(.timedOut)) {} else { XCTFail("timeout") }
        XCTAssertTrue(NetworkError.offline.isTransient)
        XCTAssertFalse(NetworkError.httpError(422, "x").isTransient)
    }

    // MARK: - Run 4

    func test_429_messageNamesTheWait_inUkrainian() throws {
        let path = try XCTUnwrap(Bundle.main.path(forResource: "uk", ofType: "lproj"))
        let uk = try XCTUnwrap(Bundle(path: path))
        let format = uk.localizedString(forKey: "Too many requests. Try again in %d s.", value: nil, table: nil)
        XCTAssertEqual(String(format: format, 30), "Забагато запитів. Спробуйте через 30 с.")
    }

    func test_429_withoutRetryAfter_stillExplains() {
        XCTAssertEqual(NetworkError.rateLimited(retryAfter: nil).errorDescription,
                       "Too many requests. Please wait a moment and try again.".localized)
    }

    func test_futureDateValidation_isTranslated_andValueErrorPrefixDropped() {
        let data = #"{"detail":[{"type":"value_error","loc":["body","transaction_date"],"msg":"Value error, transaction_date cannot be in the future"}]}"#.data(using: .utf8)!
        XCTAssertEqual(ResponseHandler.errorDetail(from: data), "The date cannot be in the future.".localized)
        let other = #"{"detail":[{"type":"value_error","loc":["body"],"msg":"Value error, Amount must be positive"}]}"#.data(using: .utf8)!
        XCTAssertEqual(ResponseHandler.errorDetail(from: other), "Amount must be positive")
    }
}

// MARK: - GET auto-retry

final class APIClientRetryTests: XCTestCase {

    func test_transientFailures_areRetried_thenSucceed() async throws {
        var calls = 0
        let value: Int = try await APIClient.withRetry(delays: [1, 1]) {
            calls += 1
            if calls < 3 { throw NetworkError.timeout }
            return 42
        }
        XCTAssertEqual(value, 42)
        XCTAssertEqual(calls, 3)
    }

    func test_givesUpAfterLastDelay() async {
        var calls = 0
        do {
            let _: Int = try await APIClient.withRetry(delays: [1, 1]) {
                calls += 1
                throw NetworkError.offline
            }
            XCTFail("expected offline")
        } catch NetworkError.offline {
            XCTAssertEqual(calls, 3)
        } catch { XCTFail("\(error)") }
    }

    func test_clientErrors_areNotRetried() async {
        var calls = 0
        do {
            let _: Int = try await APIClient.withRetry(delays: [1, 1]) {
                calls += 1
                throw NetworkError.httpError(422, "bad")
            }
            XCTFail("expected 422")
        } catch {
            XCTAssertEqual(calls, 1)
        }
    }
}

// MARK: - Idempotency-Key on the wire (run 5)

/// Records every request and answers from a queue (an Error = transport failure).
final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var requests: [URLRequest] = []
    nonisolated(unsafe) static var answers: [Result<(Int, Data), URLError>] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.append(request)
        let answer = Self.answers.isEmpty ? .success((200, Data("{}".utf8))) : Self.answers.removeFirst()
        switch answer {
        case .failure(let error):
            client?.urlProtocol(self, didFailWithError: error)
        case .success(let (status, body)):
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}

final class IdempotencyKeyTests: XCTestCase {
    private var endpoint: TransactionEndpoint!

    override func setUp() {
        super.setUp()
        StubURLProtocol.requests = []
        StubURLProtocol.answers = []
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        endpoint = TransactionEndpoint(client: APIClient(session: URLSession(configuration: config), accessToken: "t"))
    }

    private var created: Data {
        try! JSONEncoder().encode(MockData.transactionDTO(id: "9"))
    }

    private func key(_ r: URLRequest) -> String? { r.value(forHTTPHeaderField: "Idempotency-Key") }

    func test_create_sendsTheKey_otherRequestsDoNot() async throws {
        StubURLProtocol.answers = [.success((201, created)), .success((200, created)), .success((204, Data())),
                                   .success((200, try JSONEncoder().encode(TransactionListResponse(items: [], total: 0, page: 1, perPage: 50, totalPages: 0))))]
        _ = try await endpoint.createTransaction(MockData.transaction(), idempotencyKey: "abc-123-def")
        _ = try await endpoint.updateTransaction(MockData.transaction(id: "9"))
        try await endpoint.deleteTransaction(id: "9")
        _ = try await endpoint.getTransactions(page: 1, pageSize: 50, startDate: nil, endDate: nil)

        let r = StubURLProtocol.requests
        XCTAssertEqual(r.map(\.httpMethod), ["POST", "PUT", "DELETE", "GET"])
        XCTAssertEqual(key(r[0]), "abc-123-def")
        XCTAssertNil(key(r[1])); XCTAssertNil(key(r[2])); XCTAssertNil(key(r[3]))
    }

    func test_createWithKey_isRetriedAfterTimeout_withTheSameKey() async throws {
        StubURLProtocol.answers = [.failure(URLError(.timedOut)), .success((201, created))]
        _ = try await endpoint.createTransaction(MockData.transaction(), idempotencyKey: "same-key-1")
        XCTAssertEqual(StubURLProtocol.requests.map { key($0) }, ["same-key-1", "same-key-1"])
    }

    func test_createWithoutKey_isNotRetried() async {
        StubURLProtocol.answers = [.failure(URLError(.timedOut)), .success((201, created))]
        do {
            _ = try await endpoint.createTransaction(MockData.transaction(), idempotencyKey: nil)
            XCTFail("expected timeout")
        } catch {}
        XCTAssertEqual(StubURLProtocol.requests.count, 1, "a POST without a key could duplicate")
    }
}

// MARK: - 401 → refresh → retry / sign out

// @MainActor: APIClient is main-actor isolated (default isolation of the app target); same
// pattern as SettingsBiometricLockTests (override setUp in a @MainActor test class).
@MainActor
final class APIClientRefreshTests: XCTestCase {
    private struct Probe: Decodable { let ok: Bool? }

    private var store: MockStorageService!
    private var center: NotificationCenter!
    private var client: APIClient!

    override func setUp() {
        super.setUp()
        StubURLProtocol.requests = []
        StubURLProtocol.answers = []
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        store = MockStorageService()
        store.savedToken = "old"
        store.savedRefreshToken = "refresh-1"
        center = NotificationCenter()
        client = APIClient(session: URLSession(configuration: config), accessToken: "old",
                           tokenStore: store, notificationCenter: center)
    }

    private func bearer(_ r: URLRequest) -> String? { r.value(forHTTPHeaderField: "Authorization") }
    private var newPair: Data {
        Data(#"{"access_token":"new","refresh_token":"refresh-2","token_type":"bearer"}"#.utf8)
    }
    private var empty: Data { Data("{}".utf8) }

    func test_401_refreshes_andRetriesWithTheNewToken() async throws {
        StubURLProtocol.answers = [.success((401, empty)), .success((200, newPair)), .success((200, empty))]

        let _: Probe = try await client.request("/plan/", method: .post)

        let r = StubURLProtocol.requests
        guard r.count == 3 else { return XCTFail("expected request, refresh, retry; got \(r.count)") }
        XCTAssertEqual(r.map { $0.url?.absoluteString },
                       ["https://api.test/api/v1/plan/", "https://api.test/api/v1/auth/refresh", "https://api.test/api/v1/plan/"])
        XCTAssertEqual(bearer(r[0]), "Bearer old")
        XCTAssertNil(bearer(r[1]), "refresh is not an authenticated call")
        XCTAssertEqual(bearer(r[2]), "Bearer new")
        XCTAssertEqual(store.savedToken, "new")
        XCTAssertEqual(store.savedRefreshToken, "refresh-2")
    }

    func test_refreshRejected_signalsSessionExpiredOnce() async {
        let expired = expectation(forNotification: .sessionExpired, object: nil, notificationCenter: center)
        StubURLProtocol.answers = [.success((401, empty)), .success((401, Data(#"{"detail":"Invalid refresh token"}"#.utf8)))]

        do {
            let _: Probe = try await client.request("/plan/", method: .post)
            XCTFail("expected unauthorized")
        } catch NetworkError.unauthorized {
        } catch { XCTFail("\(error)") }

        await fulfillment(of: [expired], timeout: 1)
        XCTAssertEqual(StubURLProtocol.requests.count, 2, "the original request is not retried after a rejected refresh")
    }

    func test_refreshServerError_keepsTheSession_andReportsTheError() async {
        let expired = expectation(forNotification: .sessionExpired, object: nil, notificationCenter: center)
        expired.isInverted = true
        StubURLProtocol.answers = [.success((401, empty)), .success((503, empty))]

        do {
            let _: Probe = try await client.request("/plan/", method: .post)
            XCTFail("expected 503")
        } catch NetworkError.httpError(let code, _) {
            XCTAssertEqual(code, 503)
        } catch { XCTFail("\(error)") }

        await fulfillment(of: [expired], timeout: 0.2)
        XCTAssertEqual(store.savedToken, "old", "tokens survive a refresh that only failed to get through")
        XCTAssertEqual(store.savedRefreshToken, "refresh-1")
    }

    func test_refreshOffline_or429_doesNotSignOut() {
        XCTAssertTrue(isFailed(APIClient.refreshOutcome(for: .offline)))
        XCTAssertTrue(isFailed(APIClient.refreshOutcome(for: .timeout)))
        XCTAssertTrue(isFailed(APIClient.refreshOutcome(for: .rateLimited(retryAfter: 5))))
        XCTAssertTrue(isFailed(APIClient.refreshOutcome(for: .httpError(500, nil))))
        XCTAssertFalse(isFailed(APIClient.refreshOutcome(for: .unauthorized)))
        XCTAssertFalse(isFailed(APIClient.refreshOutcome(for: .httpError(403, "Forbidden"))))
    }

    private func isFailed(_ outcome: APIClient.RefreshOutcome) -> Bool {
        if case .failed = outcome { return true }
        return false
    }

    func test_retryAfterRefresh_isAlso401_doesNotRefreshAgain() async {
        // The retry goes out with allowRefresh: false.
        StubURLProtocol.answers = [.success((401, empty)), .success((200, newPair)), .success((401, empty))]

        do {
            let _: Probe = try await client.request("/plan/", method: .post)
            XCTFail("expected unauthorized")
        } catch NetworkError.unauthorized {
        } catch { XCTFail("\(error)") }

        XCTAssertEqual(StubURLProtocol.requests.map { $0.url?.absoluteString },
                       ["https://api.test/api/v1/plan/", "https://api.test/api/v1/auth/refresh", "https://api.test/api/v1/plan/"])
    }

    func test_secondExpiry_laterOn_refreshesAgain() async throws {
        // A finished refresh is not reused for the next expiry.
        let secondPair = Data(#"{"access_token":"newer","refresh_token":"refresh-3","token_type":"bearer"}"#.utf8)
        StubURLProtocol.answers = [.success((401, empty)), .success((200, newPair)), .success((200, empty)),
                                   .success((401, empty)), .success((200, secondPair)), .success((200, empty))]

        let _: Probe = try await client.request("/plan/", method: .post)
        let _: Probe = try await client.request("/plan/", method: .post)

        let r = StubURLProtocol.requests
        guard r.count == 6 else { return XCTFail("expected 2 × (request, refresh, retry); got \(r.count)") }
        XCTAssertEqual(bearer(r[3]), "Bearer new")
        XCTAssertEqual(bearer(r[5]), "Bearer newer")
        XCTAssertEqual(store.savedRefreshToken, "refresh-3")
    }

    private func routedClient(_ mode: TokenRoutingURLProtocol.Mode) -> APIClient {
        TokenRoutingURLProtocol.reset(mode: mode)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TokenRoutingURLProtocol.self]
        return APIClient(session: URLSession(configuration: config), accessToken: "old",
                         tokenStore: store, notificationCenter: center)
    }

    private func refreshCount() -> Int {
        TokenRoutingURLProtocol.recorded().filter { $0.url?.absoluteString.hasSuffix("/auth/refresh") == true }.count
    }

    private func retriedWithNewToken() -> Set<String> {
        Set(TokenRoutingURLProtocol.recorded().filter { bearer($0) == "Bearer new" }.compactMap { $0.url?.absoluteString })
    }

    /// Waits (on conditions, not on a fixed delay) until the stub holds the /auth/refresh request.
    private func waitForHeldRefresh() async throws {
        for _ in 0..<300 {
            if TokenRoutingURLProtocol.isRefreshHeld() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("POST /auth/refresh never reached the stub")
    }

    func test_parallel401s_shareOneRefresh() async throws {
        // A second 401 during a refresh joins the refresh in flight.
        let routed = routedClient(.refreshAfterTwo401s)

        async let first: Probe = routed.request("/plan/")
        async let second: Probe = routed.request("/budgets/current")
        _ = try await (first, second)

        XCTAssertEqual(refreshCount(), 1, "parallel 401s must share one refresh")
        XCTAssertEqual(store.savedRefreshToken, "refresh-2")
        XCTAssertEqual(retriedWithNewToken(), ["https://api.test/api/v1/plan/", "https://api.test/api/v1/budgets/current"])
    }

    func test_late401_afterTheRefreshFinished_retriesWithoutASecondRefresh() async throws {
        // A late 401 for the old token retries with the new one.
        let routed = routedClient(.late401)

        async let first: Probe = routed.request("/plan/")
        async let second: Probe = routed.request("/budgets/current")
        _ = try await (first, second)

        XCTAssertEqual(refreshCount(), 1, "a 401 for the old token after a finished refresh must not refresh again")
        XCTAssertEqual(store.savedRefreshToken, "refresh-2")
        XCTAssertEqual(retriedWithNewToken(), ["https://api.test/api/v1/plan/", "https://api.test/api/v1/budgets/current"])
    }

    func test_logoutWaitsForARefreshInFlight_andSeesTheRotatedToken() async throws {
        // Logout revokes the rotated refresh token.
        let routed = routedClient(.refreshOnRelease)
        let store = self.store!
        let pending = Task { () -> Probe in try await routed.request("/plan/") }
        try await waitForHeldRefresh()

        let waiter = Task { () -> String? in
            await routed.awaitPendingRefresh()
            return store.loadRefreshToken()
        }
        try await Task.sleep(nanoseconds: 50_000_000)   // a waiter that does not wait has returned by now
        TokenRoutingURLProtocol.releaseRefresh()

        let seen = await waiter.value
        XCTAssertEqual(seen, "refresh-2", "logout must wait for the refresh in flight")
        _ = try await pending.value
    }

    func test_signOutDuringRefresh_lateAnswerWritesNothingBack() async throws {
        // A late refresh response must not restore cleared tokens.
        let routed = routedClient(.refreshOnRelease)
        let pending = Task { () -> Probe in try await routed.request("/plan/") }
        try await waitForHeldRefresh()

        // What logout does locally.
        store.deleteToken()
        store.deleteRefreshToken()
        routed.clearAccessToken()
        TokenRoutingURLProtocol.releaseRefresh()

        do {
            _ = try await pending.value
            XCTFail("expected unauthorized")
        } catch NetworkError.unauthorized {
        } catch { XCTFail("\(error)") }

        XCTAssertNil(store.savedToken)
        XCTAssertNil(store.savedRefreshToken)
        XCTAssertEqual(refreshCount(), 1)
        XCTAssertTrue(retriedWithNewToken().isEmpty, "the dropped token must not be used either")
    }

    func test_noRefreshToken_signsOut() async {
        store.savedRefreshToken = nil
        let expired = expectation(forNotification: .sessionExpired, object: nil, notificationCenter: center)
        StubURLProtocol.answers = [.success((401, empty))]

        do {
            let _: Probe = try await client.request("/plan/", method: .post)
            XCTFail("expected unauthorized")
        } catch {}

        await fulfillment(of: [expired], timeout: 1)
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
    }
}

/// Routes responses by URL and bearer token; Mode controls timing.
final class TokenRoutingURLProtocol: URLProtocol {
    enum Mode {
        /// Refresh answered after two 401s.
        case refreshAfterTwo401s
        /// Refresh answered on releaseRefresh().
        case refreshOnRelease
        /// Refresh answered at once; the second 401 waits for the new token.
        case late401
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var mode: Mode = .refreshAfterTwo401s
    nonisolated(unsafe) private static var requests: [URLRequest] = []
    nonisolated(unsafe) private static var rejected = 0
    nonisolated(unsafe) private static var oldTokenRequests = 0
    nonisolated(unsafe) private static var newTokenSeen = false
    nonisolated(unsafe) private static var refreshReleased = false
    nonisolated(unsafe) private static var heldRefresh: TokenRoutingURLProtocol?
    nonisolated(unsafe) private static var held401: TokenRoutingURLProtocol?
    private static let pair = Data(#"{"access_token":"new","refresh_token":"refresh-2","token_type":"bearer"}"#.utf8)
    private static let empty = Data("{}".utf8)

    private var loadingThread: Thread?

    static func reset(mode: Mode = .refreshAfterTwo401s) {
        lock.lock(); defer { lock.unlock() }
        self.mode = mode
        requests = []
        rejected = 0
        oldTokenRequests = 0
        newTokenSeen = false
        refreshReleased = false
        heldRefresh = nil
        held401 = nil
    }

    static func recorded() -> [URLRequest] {
        lock.lock(); defer { lock.unlock() }
        return requests
    }

    static func isRefreshHeld() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return heldRefresh != nil
    }

    /// .refreshOnRelease: answer the held /auth/refresh now, or at once if not yet received.
    static func releaseRefresh() {
        lock.lock()
        let held = heldRefresh
        heldRefresh = nil
        refreshReleased = true
        lock.unlock()
        held?.deliverLater(#selector(deliverRefresh))
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        loadingThread = Thread.current
        var answer: (Int, Data)?
        var release401: TokenRoutingURLProtocol?
        var answer401Now = false

        Self.lock.lock()
        Self.requests.append(request)
        if request.url?.absoluteString.hasSuffix("/auth/refresh") == true {
            switch Self.mode {
            case .refreshAfterTwo401s:
                if Self.rejected >= 2 { answer = (200, Self.pair) } else { Self.heldRefresh = self }
            case .refreshOnRelease:
                if Self.refreshReleased { answer = (200, Self.pair) } else { Self.heldRefresh = self }
            case .late401:
                answer = (200, Self.pair)
            }
        } else if request.value(forHTTPHeaderField: "Authorization") == "Bearer new" {
            answer = (200, Self.empty)
            Self.newTokenSeen = true
            release401 = Self.held401
            Self.held401 = nil
        } else {
            Self.oldTokenRequests += 1
            if Self.mode == .late401 && Self.oldTokenRequests >= 2 && !Self.newTokenSeen {
                Self.held401 = self                  // answered once the new token is in use
            } else {
                answer401Now = true
            }
        }
        Self.lock.unlock()

        if let answer { respond(status: answer.0, body: answer.1) }
        release401?.deliverLater(#selector(deliver401))
        if answer401Now {
            respond(status: 401, body: Self.empty)
            // counted after the 401 reaches the client
            var release: TokenRoutingURLProtocol?
            Self.lock.lock()
            Self.rejected += 1
            if Self.mode == .refreshAfterTwo401s && Self.rejected >= 2 {
                release = Self.heldRefresh
                Self.heldRefresh = nil
            }
            Self.lock.unlock()
            release?.deliverLater(#selector(deliverRefresh))
        }
    }

    private func deliverLater(_ selector: Selector) {
        guard let thread = loadingThread else { return }
        perform(selector, on: thread, with: nil, waitUntilDone: false)
    }

    @objc private func deliverRefresh() {
        respond(status: 200, body: Self.pair)
    }

    @objc private func deliver401() {
        respond(status: 401, body: Self.empty)
    }

    private func respond(status: Int, body: Data) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

// MARK: - remaining_month field names (run 6)

final class RemainingMonthDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    func test_safeToSpend_readsRemainingMonth_andPrefersItOverTheOldAlias() throws {
        let both: SafeToSpendResponse = try decode(
            #"{"safe_to_spend_daily":3500,"currency":"UAH","days_left":7,"remaining_month":24500,"remaining_wants":1}"#)
        XCTAssertEqual(both.remainingMonth, 24500)
        let oldOnly: SafeToSpendResponse = try decode(
            #"{"safe_to_spend_daily":3500,"currency":"UAH","days_left":7,"remaining_wants":24500}"#)
        XCTAssertEqual(oldOnly.remainingMonth, 24500, "older server: deprecated alias still works")
    }

    func test_validatePurchase_readsRemainingMonthBeforeAfter() throws {
        let r: ValidatePurchaseResponse = try decode("""
        {"verdict":"OK","amount":180,"currency":"UAH","remaining_month_before":24500,"remaining_month_after":24320,
         "remaining_wants_before":1,"remaining_wants_after":1,
         "safe_to_spend_daily_before":3500,"safe_to_spend_daily_after":3474.29,"days_left":7}
        """)
        XCTAssertEqual(r.remainingMonthBefore, 24500)
        XCTAssertEqual(r.remainingMonthAfter, 24320)
    }
}

// MARK: - Release base URL must be configured

final class APIConfigTests: XCTestCase {
    func test_releaseURL_missingOrNotHttps_isAConfigurationError() {
        XCTAssertNotNil(APIConfig.releaseConfigurationError(""))
        XCTAssertNotNil(APIConfig.releaseConfigurationError("$(API_BASE_URL)"))
        XCTAssertNotNil(APIConfig.releaseConfigurationError("http://api.example.com/api/v1"))
        XCTAssertNotNil(APIConfig.releaseConfigurationError("https://"))
        XCTAssertNil(APIConfig.releaseConfigurationError("https://api.example.com/api/v1"))
    }

    func test_debugBuild_hasNoPersonalHostInSource() {
        XCTAssertEqual(APIConfig.debugFallback, "http://localhost:8000/api/v1")
    }
}
