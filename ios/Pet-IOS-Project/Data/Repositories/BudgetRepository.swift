// BudgetRepositoryProtocol backed by BudgetEndpoint.

import Foundation

class BudgetRepository: BudgetRepositoryProtocol {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    private let endpoint: BudgetEndpoint

    init() {
        self.endpoint = BudgetEndpoint()
    }

    init(endpoint: BudgetEndpoint) {
        self.endpoint = endpoint
    }

    func getCurrentBudget() async throws -> Budget {
        let dto = try await endpoint.getCurrentBudget()
        guard let budget = dto.toDomain() else {
            throw NetworkError.decodingError(NSError(domain: "BudgetRepository", code: 0))
        }
        return budget
    }

    func createBudget(monthlyIncome: Money, periodStartDate: Date, periodEndDate: Date) async throws -> Budget {
        let dto = try await endpoint.createBudget(
            monthlyIncome: monthlyIncome,
            periodStartDate: periodStartDate,
            periodEndDate: periodEndDate
        )
        guard let budget = dto.toDomain() else {
            throw NetworkError.decodingError(NSError(domain: "BudgetRepository", code: 0))
        }
        return budget
    }

    func updateIncome(budgetId: String, monthlyIncome: Money) async throws -> Budget {
        let dto = try await endpoint.updateBudget(id: budgetId, newIncome: monthlyIncome)
        guard let budget = dto.toDomain() else {
            throw NetworkError.decodingError(NSError(domain: "BudgetRepository", code: 0))
        }
        return budget
    }

    func updateAllocations(budgetId: String, needs: Decimal, wants: Decimal, savings: Decimal) async throws -> Budget {
        let dto = try await endpoint.updateAllocations(id: budgetId, needs: needs, wants: wants, savings: savings)
        guard let budget = dto.toDomain() else {
            throw NetworkError.decodingError(NSError(domain: "BudgetRepository", code: 0))
        }
        return budget
    }

    func getSafeToSpend() async throws -> SafeToSpendDetails {
        let response = try await endpoint.getSafeToSpend()
        return SafeToSpendDetails(
            dailyAmount: Money(amount: response.safeToSpendDaily, currency: response.currency),
            daysLeft: response.daysLeft,
            remainingBudget: Money(amount: response.remainingMonth, currency: response.currency)
        )
    }
}
