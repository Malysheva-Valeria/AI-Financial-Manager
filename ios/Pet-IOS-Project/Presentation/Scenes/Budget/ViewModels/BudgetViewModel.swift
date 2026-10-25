//
//  BudgetViewModel.swift
//  Pet-IOS-Project
//

import Foundation
import Combine

@MainActor
class BudgetViewModel: ObservableObject {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    @Published var budget: Budget?
    @Published var transactions: [Transaction] = []
    @Published var hasBudget = false
    @Published var isLoading = false
    /// Non-blocking problem shown as a banner above the overview (e.g. spending failed to load).
    @Published var errorMessage: String?
    /// The budget itself could not be loaded (not a 404): full-screen error + Retry instead of
    /// the "create budget" form, which used to appear and invite a duplicate budget.
    @Published var loadError: String?

    // Setup form
    @Published var incomeText = ""
    @Published var isCreating = false
    @Published var createError: String?

    private let budgetRepository: BudgetRepositoryProtocol
    private let fetchTransactionsUseCase: FetchTransactionsUseCase

    init() {
        self.budgetRepository = BudgetRepository()
        self.fetchTransactionsUseCase = FetchTransactionsUseCase()
    }

    init(
        budgetRepository: BudgetRepositoryProtocol,
        fetchTransactionsUseCase: FetchTransactionsUseCase
    ) {
        self.budgetRepository = budgetRepository
        self.fetchTransactionsUseCase = fetchTransactionsUseCase
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.loadBudget() }
            group.addTask { await self.loadTransactions() }
        }
        isLoading = false
    }

    private func loadBudget() async {
        do {
            budget = try await budgetRepository.getCurrentBudget()
            hasBudget = true
            loadError = nil
        } catch NetworkError.httpError(404, _) {
            budget = nil
            hasBudget = false
            loadError = nil
        } catch {
            // Keep whatever we had; only block the screen when there is nothing to show.
            loadError = error.userMessage(fallback: "Could not load budget".localized)
        }
    }

    private func loadTransactions() async {
        do {
            transactions = try await fetchTransactionsUseCase.executeForCurrentMonth()
        } catch {
            // Was `catch {}`: the bars then claimed 0 spent. Say so instead.
            errorMessage = error.userMessage(fallback: "Couldn't load transactions. Please try again.".localized)
        }
    }

    func createBudget() async {
        guard let income = Money.parseUserAmount(incomeText) else {
            createError = "Enter a valid income amount".localized
            return
        }
        // budgets.monthly_income is NUMERIC(10, 2) too; the API has no upper bound and overflows (500).
        guard income <= Money.maxTransactionAmount else {
            createError = "Amount is too large".localized
            return
        }
        isCreating = true
        createError = nil

        let calendar = Calendar.current
        let now = Date()
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!
        let end = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: start)!

        do {
            budget = try await budgetRepository.createBudget(
                monthlyIncome: Money(amount: income, currency: "UAH"),
                periodStartDate: start,
                periodEndDate: end
            )
            hasBudget = true
            incomeText = ""
        } catch {
            createError = error.localizedDescription
        }
        isCreating = false
    }

    // Real spending per category from loaded transactions
    var needsSpent: Money { spentFor(.needs) }
    var wantsSpent: Money { spentFor(.wants) }
    var savingsSpent: Money { spentFor(.savings) }

    private func spentFor(_ category: BudgetCategory) -> Money {
        let total = transactions
            .filter { $0.type == .expense && $0.category == category }
            .reduce(Decimal.zero) { $0 + $1.amount.amount }
        return Money(amount: total, currency: "UAH")
    }
}
