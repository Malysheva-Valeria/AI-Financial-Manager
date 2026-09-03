//
//  ValidatePurchaseUseCase.swift
//  Pet-IOS-Project
//
//  Use Case: Validate Purchase with AI
//

import Foundation

class ValidatePurchaseUseCase {
    private let advisorEndpoint = AdvisorEndpoint()
    
    /// Ask AI if user can afford a purchase
    func execute(
        amount: Money,
        category: BudgetCategory,
        description: String
    ) async throws -> PurchaseValidation {
        let response = try await advisorEndpoint.validatePurchase(
            amount: amount,
            category: category,
            description: description
        )
        
        return PurchaseValidation(
            canAfford: response.canAfford,
            aiRecommendation: response.recommendation,
            remainingBudget: response.remainingBudget.map { Money(amount: $0, currency: amount.currency) },
            safeToSpend: response.safeToSpendDaily.map { Money(amount: $0, currency: amount.currency) }
        )
    }
}

struct PurchaseValidation {
    let canAfford: Bool
    let aiRecommendation: String
    let remainingBudget: Money?
    let safeToSpend: Money?
}
