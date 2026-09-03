//
//  GetAIAdviceUseCaseTests.swift
//  FinanceAppTests
//

import XCTest
@testable import Pet_IOS_Project

// MARK: - Mock AdvisorEndpoint

final class MockAdvisorEndpoint: AdvisorEndpointProtocol {
    var adviceToReturn: GeneralAdviceResponse?
    var errorToThrow: Error?
    var capturedQuestion: String?

    func getAdvice(question: String) async throws -> GeneralAdviceResponse {
        capturedQuestion = question
        if let error = errorToThrow { throw error }
        return adviceToReturn ?? GeneralAdviceResponse(advice: "Default advice", safeToSpendDaily: nil, currency: "UAH")
    }
}

// MARK: - Tests

@MainActor
final class GetAIAdviceUseCaseTests: XCTestCase {

    func test_execute_returnsAdviceFromEndpoint() async throws {
        let mock = MockAdvisorEndpoint()
        mock.adviceToReturn = GeneralAdviceResponse(advice: "Save more!", safeToSpendDaily: 150, currency: "UAH")
        let useCase = GetAIAdviceUseCase(endpoint: mock)

        let result = try await useCase.execute(query: "How should I budget?")

        XCTAssertEqual(result.advice, "Save more!")
    }

    func test_execute_forwardsQueryToEndpoint() async throws {
        let mock = MockAdvisorEndpoint()
        let useCase = GetAIAdviceUseCase(endpoint: mock)

        _ = try await useCase.execute(query: "Can I buy shoes?")

        XCTAssertEqual(mock.capturedQuestion, "Can I buy shoes?")
    }

    func test_execute_propagatesNetworkError() async {
        let mock = MockAdvisorEndpoint()
        mock.errorToThrow = NetworkError.serverError
        let useCase = GetAIAdviceUseCase(endpoint: mock)

        do {
            _ = try await useCase.execute(query: "test")
            XCTFail("Expected error to be thrown")
        } catch let error as NetworkError {
            if case .serverError = error { return }
            XCTFail("Unexpected error: \(error)")
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func test_execute_withUkrainianQuestion() async throws {
        let mock = MockAdvisorEndpoint()
        mock.adviceToReturn = GeneralAdviceResponse(advice: "Добре питання!", safeToSpendDaily: nil, currency: "UAH")
        let useCase = GetAIAdviceUseCase(endpoint: mock)

        let result = try await useCase.execute(query: "Чи можу я купити ноутбук?")

        XCTAssertEqual(mock.capturedQuestion, "Чи можу я купити ноутбук?")
        XCTAssertEqual(result.advice, "Добре питання!")
    }
}
