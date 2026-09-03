//
//  GetSafeToSpendUseCase.swift
//  Pet-IOS-Project
//
//  Use Case: Calculate Safe-to-Spend Amount
//

import Foundation

class GetSafeToSpendUseCase {
    private let budgetEndpoint = BudgetEndpoint()
    
    /// Get today's safe-to-spend amount from backend
    func execute() async throws -> Money {
        let response = try await budgetEndpoint.getSafeToSpend()
        
        return Money(
            amount: response.safeToSpendDaily,
            currency: response.currency
        )
    }
    
    /// Get full Safe-to-Spend details
    func executeDetailed() async throws -> SafeToSpendDetails {
        let response = try await budgetEndpoint.getSafeToSpend()
        
        return SafeToSpendDetails(
            dailyAmount: Money(amount: response.safeToSpendDaily, currency: response.currency),
            daysLeft: response.daysLeft,
            remainingBudget: Money(amount: response.remainingWants, currency: response.currency)
        )
    }
}

struct SafeToSpendDetails {
    let dailyAmount: Money
    let daysLeft: Int
    let remainingBudget: Money
}
