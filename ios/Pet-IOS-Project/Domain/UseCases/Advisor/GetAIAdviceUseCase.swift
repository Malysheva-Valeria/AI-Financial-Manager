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
