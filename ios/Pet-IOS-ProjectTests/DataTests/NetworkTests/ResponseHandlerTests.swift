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
            XCTAssertEqual(message, "Server error. Please try again later")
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
}
