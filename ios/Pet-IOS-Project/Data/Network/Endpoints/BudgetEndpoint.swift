//
//  BudgetEndpoint.swift
//  Pet-IOS-Project
//
//  Budget API Endpoints (maps to /api/v1/budgets/*)
//

import Foundation

class BudgetEndpoint {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    private let client = APIClient.shared
    
    /// The API's budget period fields are calendar dates ("2026-10-01"), not instants.
    /// A UTC datetime for local midnight (e.g. 21:00Z in Kyiv) is rejected with 422,
    /// so the date is formatted in the user's own calendar.
    private static func calendarDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar.current
        formatter.timeZone = Calendar.current.timeZone
        return formatter.string(from: date)
    }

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
            periodStartDate: Self.calendarDate(periodStartDate),
            periodEndDate: Self.calendarDate(periodEndDate)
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
