//
//  BudgetEndpoint.swift
//  Pet-IOS-Project
//
//  Budget API Endpoints (maps to /api/v1/budgets/*)
//

import Foundation

class BudgetEndpoint {
    private let client = APIClient.shared
    
    /// GET /api/v1/budgets/current
    /// Get current month's budget
    func getCurrentBudget() async throws -> BudgetDTO {
        return try await client.request("/budgets/current")
    }
    
    /// POST /api/v1/budgets/
    /// Create new budget with 50/30/20 rule
    func createBudget(
        monthlyIncome: Money,
        periodStartDate: Date,
        periodEndDate: Date
    ) async throws -> BudgetDTO {
        let request = CreateBudgetRequest(
            monthlyIncome: monthlyIncome.amount,
            currency: monthlyIncome.currency,
            periodStartDate: ISO8601DateFormatter().string(from: periodStartDate),
            periodEndDate: ISO8601DateFormatter().string(from: periodEndDate)
        )
        
        return try await client.request(
            "/budgets/",
            method: .post,
            body: request
        )
    }
    
    /// PATCH /api/v1/budgets/{id}
    /// Update budget income (recalculates 50/30/20)
    func updateBudget(id: String, newIncome: Money) async throws -> BudgetDTO {
        let request = UpdateBudgetRequest(monthlyIncome: newIncome.amount)
        return try await client.request(
            "/budgets/\(id)",
            method: .patch,
            body: request
        )
    }
    
    /// GET /api/v1/budgets/safe-to-spend
    /// Get Safe-to-Spend calculation for today
    func getSafeToSpend() async throws -> SafeToSpendResponse {
        return try await client.request("/budgets/safe-to-spend")
    }
    
    /// GET /api/v1/budgets/{id}
    func getBudget(id: String) async throws -> BudgetDTO {
        return try await client.request("/budgets/\(id)")
    }
}
