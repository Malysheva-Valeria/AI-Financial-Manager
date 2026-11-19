import Foundation

struct SafeToSpendDetails {
    let dailyAmount: Money
    let daysLeft: Int
    let remainingBudget: Money
}

protocol BudgetRepositoryProtocol {
    func getCurrentBudget() async throws -> Budget
    func createBudget(monthlyIncome: Money, periodStartDate: Date, periodEndDate: Date) async throws -> Budget
    func getSafeToSpend() async throws -> SafeToSpendDetails
    /// PATCH /budgets/{id}: new monthly income; the API recalculates the 50/30/20 split.
    func updateIncome(budgetId: String, monthlyIncome: Money) async throws -> Budget
    /// PATCH /budgets/{id}: the user's own limits for the three groups (sum = income).
    func updateAllocations(budgetId: String, needs: Decimal, wants: Decimal, savings: Decimal) async throws -> Budget
}
