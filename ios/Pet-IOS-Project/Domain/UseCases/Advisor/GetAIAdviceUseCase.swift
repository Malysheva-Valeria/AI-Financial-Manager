//
//  GetAIAdviceUseCase.swift
//  Pet-IOS-Project
//
//  Use Case for getting general AI advice
//

import Foundation

protocol GetAIAdviceUseCaseProtocol {
    func execute(query: String) async throws -> AIAdviceResponse
}

class GetAIAdviceUseCase: GetAIAdviceUseCaseProtocol {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    private let advisorService: AIAdvisorProtocol

    init() {
        self.advisorService = AIAdvisorService()
    }

    init(advisorService: AIAdvisorProtocol) {
        self.advisorService = advisorService
    }

    func execute(query: String) async throws -> AIAdviceResponse {
        try await advisorService.getAdvice(question: query)
    }
}

protocol ValidatePurchaseUseCaseProtocol {
    func execute(amount: Decimal) async throws -> PurchaseCheck
}

class ValidatePurchaseUseCase: ValidatePurchaseUseCaseProtocol {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    private let advisorService: AIAdvisorProtocol

    init() {
        self.advisorService = AIAdvisorService()
    }

    init(advisorService: AIAdvisorProtocol) {
        self.advisorService = advisorService
    }

    func execute(amount: Decimal) async throws -> PurchaseCheck {
        try await advisorService.validatePurchase(amount: amount)
    }
}
