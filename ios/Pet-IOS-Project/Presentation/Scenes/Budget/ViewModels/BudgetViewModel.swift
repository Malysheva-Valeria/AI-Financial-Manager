//
//  BudgetViewModel.swift
//  Pet-IOS-Project
//

import Foundation
import Combine

@MainActor
class BudgetViewModel: ObservableObject {
    @Published var budget: Budget?
    @Published var transactions: [Transaction] = []
    @Published var hasBudget = false
    @Published var isLoading = false
    @Published var errorMessage: String?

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
        } catch let e as NetworkError {
            if case .httpError(404, _) = e { hasBudget = false }
            else { errorMessage = "Could not load budget" }
        } catch {
            errorMessage = "Could not load budget"
        }
    }

    private func loadTransactions() async {
        do {
            transactions = try await fetchTransactionsUseCase.executeForCurrentMonth()
        } catch {}
    }

    func createBudget() async {
        let normalized = incomeText.replacingOccurrences(of: ",", with: ".")
        guard let income = Decimal(string: normalized), income > 0 else {
            createError = "Enter a valid income amount"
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
