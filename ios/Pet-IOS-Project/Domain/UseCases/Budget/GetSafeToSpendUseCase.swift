//
//  GetSafeToSpendUseCase.swift
//  Pet-IOS-Project
//
//  Use Case: Calculate Safe-to-Spend Amount
//

import Foundation

class GetSafeToSpendUseCase {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    private let budgetRepository: BudgetRepositoryProtocol

    init() {
        self.budgetRepository = BudgetRepository()
    }

    init(budgetRepository: BudgetRepositoryProtocol) {
        self.budgetRepository = budgetRepository
    }

    /// Get today's safe-to-spend amount from backend
    func execute() async throws -> Money {
        try await budgetRepository.getSafeToSpend().dailyAmount
    }

    /// Get full Safe-to-Spend details
    func executeDetailed() async throws -> SafeToSpendDetails {
        try await budgetRepository.getSafeToSpend()
    }
}
