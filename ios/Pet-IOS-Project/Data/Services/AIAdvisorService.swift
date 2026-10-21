//
//  AIAdvisorService.swift
//  Pet-IOS-Project
//
//  Concrete AIAdvisorProtocol backed by AdvisorEndpoint — converts DTOs to
//  Domain-level types so UseCases never see network shapes.
//

import Foundation

class AIAdvisorService: AIAdvisorProtocol {
    private let endpoint: AdvisorEndpointProtocol

    init() {
        self.endpoint = AdvisorEndpoint()
    }

    init(endpoint: AdvisorEndpointProtocol) {
        self.endpoint = endpoint
    }

    func getAdvice(question: String) async throws -> AIAdviceResponse {
        let response = try await endpoint.getAdvice(question: question)
        return AIAdviceResponse(advice: response.advice)
    }

    func validatePurchase(amount: Decimal) async throws -> PurchaseCheck {
        let r = try await endpoint.validatePurchase(amount: amount)
        return PurchaseCheck(
            verdict: PurchaseVerdict(rawValue: r.verdict) ?? .caution,
            amount: Money(amount: r.amount, currency: r.currency),
            remainingWantsAfter: Money(amount: r.remainingWantsAfter, currency: r.currency),
            dailyBefore: Money(amount: r.safeToSpendDailyBefore, currency: r.currency),
            dailyAfter: Money(amount: r.safeToSpendDailyAfter, currency: r.currency),
            daysLeft: r.daysLeft
        )
    }
}
