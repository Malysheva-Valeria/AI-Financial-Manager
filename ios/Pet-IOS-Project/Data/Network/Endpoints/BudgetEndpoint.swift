// Budgets API (/api/v1/budgets).

import Foundation

class BudgetEndpoint {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    private let client = APIClient.shared
    
    /// Calendar date in the user's calendar, e.g. "2026-10-01".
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
    
    /// PATCH /api/v1/budgets/{id} with the three category limits (they must add up to the income).
    func updateAllocations(id: String, needs: Decimal, wants: Decimal, savings: Decimal) async throws -> BudgetDTO {
        try await client.request(
            "/budgets/\(id)",
            method: .patch,
            body: UpdateAllocationsRequest(allocatedNeeds: needs, allocatedWants: wants, allocatedSavings: savings)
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
