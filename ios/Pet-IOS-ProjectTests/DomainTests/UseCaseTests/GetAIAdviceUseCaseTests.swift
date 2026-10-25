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

    var purchaseToReturn = PurchaseCheck(
        verdict: .ok,
        amount: Money(amount: 100),
        remainingWantsAfter: Money(amount: 900),
        dailyBefore: Money(amount: 100),
        dailyAfter: Money(amount: 90),
        daysLeft: 10
    )
    var capturedAmount: Decimal?

    var planToReturn = PersonalPlan(
        currency: "UAH", income: 30000, obligations: [], obligationsTotal: 0, goals: [],
        goalsMonthlyTotal: 0, dailyAllowance: 1000, remainingPool: 20000, daysLeft: 20, status: .onTrack
    )
    var planError: Error?
    func getPlan() async throws -> PersonalPlan {
        if let planError { throw planError }
        return planToReturn
    }
    func addObligation(name: String, amount: Decimal) async throws -> PersonalPlan { planToReturn }
    func deleteObligation(id: Int) async throws {}
    func addGoal(name: String, targetAmount: Decimal, deadline: Date?) async throws -> PersonalPlan { planToReturn }
    func contributeToGoal(id: Int, amount: Decimal) async throws -> PersonalPlan { planToReturn }
    func deleteGoal(id: Int) async throws {}

    func validatePurchase(amount: Decimal) async throws -> PurchaseCheck {
        capturedAmount = amount
        if let error = errorToThrow { throw error }
        return purchaseToReturn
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

    // MARK: - ValidatePurchaseUseCase

    func test_validatePurchase_forwardsAmountAndReturnsVerdict() async throws {
        let mock = MockAIAdvisorService()
        let useCase = ValidatePurchaseUseCase(advisorService: mock)

        let result = try await useCase.execute(amount: 250)

        XCTAssertEqual(mock.capturedAmount, 250)
        XCTAssertEqual(result.verdict, .ok)
    }

    func test_validatePurchase_propagatesError() async {
        let mock = MockAIAdvisorService()
        mock.errorToThrow = NetworkError.serverError
        let useCase = ValidatePurchaseUseCase(advisorService: mock)

        do {
            _ = try await useCase.execute(amount: 10)
            XCTFail("Expected error")
        } catch let error as NetworkError {
            guard case .serverError = error else { return XCTFail("Wrong error: \(error)") }
        } catch {
            XCTFail("Wrong error type: \(error)")
        }
    }
}
