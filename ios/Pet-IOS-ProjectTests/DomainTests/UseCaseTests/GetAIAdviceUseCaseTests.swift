//
//  GetAIAdviceUseCaseTests.swift
//  Pet-IOS-ProjectTests
//

import XCTest
@testable import Pet_IOS_Project

// MARK: - Mock AIAdvisorService

final class MockAIAdvisorService: AIAdvisorProtocol {
    var adviceToReturn = AIAdviceResponse(advice: "Default advice")
    var errorToThrow: Error?
    var capturedQuestion: String?

    func getAdvice(question: String) async throws -> AIAdviceResponse {
        capturedQuestion = question
        if let error = errorToThrow { throw error }
        return adviceToReturn
    }
}

// MARK: - Tests

final class GetAIAdviceUseCaseTests: XCTestCase {

    func test_execute_returnsAdviceFromService() async throws {
        let mock = MockAIAdvisorService()
        mock.adviceToReturn = AIAdviceResponse(advice: "Save more!")
        let useCase = GetAIAdviceUseCase(advisorService: mock)

        let result = try await useCase.execute(query: "How should I budget?")

        XCTAssertEqual(result.advice, "Save more!")
    }

    func test_execute_forwardsQueryToService() async throws {
        let mock = MockAIAdvisorService()
        let useCase = GetAIAdviceUseCase(advisorService: mock)

        _ = try await useCase.execute(query: "Can I buy shoes?")

        XCTAssertEqual(mock.capturedQuestion, "Can I buy shoes?")
    }

    func test_execute_propagatesNetworkError() async {
        let mock = MockAIAdvisorService()
        mock.errorToThrow = NetworkError.serverError
        let useCase = GetAIAdviceUseCase(advisorService: mock)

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
        let mock = MockAIAdvisorService()
        mock.adviceToReturn = AIAdviceResponse(advice: "Добре питання!")
        let useCase = GetAIAdviceUseCase(advisorService: mock)

        let result = try await useCase.execute(query: "Чи можу я купити ноутбук?")

        XCTAssertEqual(mock.capturedQuestion, "Чи можу я купити ноутбук?")
        XCTAssertEqual(result.advice, "Добре питання!")
    }
}
