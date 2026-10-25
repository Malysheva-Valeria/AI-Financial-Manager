//
//  ResponseHandlerTests.swift
//  Pet-IOS-ProjectTests
//
//  Covers ResponseHandler.handle(), the single place every network response
//  passes through (APIClient's real request path).
//

import XCTest
@testable import Pet_IOS_Project

final class ResponseHandlerTests: XCTestCase {

    private struct EmptyResponse: Decodable {}
    private struct Item: Decodable, Equatable { let id: Int }

    private func response(_ status: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: status, httpVersion: nil, headerFields: nil)!
    }

    // MARK: - Regression: DELETE 204 No Content must not crash JSON decoding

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
            // The user-facing fallback now lives in errorDescription (localized), not in the payload.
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
        // Domain rule violations now come as {"error", "details", "path"} instead of {"detail"}.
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
