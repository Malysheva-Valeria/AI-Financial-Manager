//
//  DashboardViewModel.swift
//  Pet-IOS-Project
//

import Foundation
import Combine

@MainActor
class DashboardViewModel: ObservableObject {
    @Published var safeToSpend: Money = Money.zero()
    @Published var daysLeft: Int = 0
    @Published var transactions: [Transaction] = []
    @Published var currentBudget: Budget?
    @Published var isLoading = false
    @Published var isSyncing = false
    @Published var syncMessage: String?
    @Published var errorMessage: String?
    @Published var hasBudget: Bool = true
    /// True when the daily figure comes from the user's personal plan (obligations/goals),
    /// false when it is the classic 50/30/20 safe-to-spend.
    @Published var usesPlan = false

    /// Personal-plan source; nil in unit tests that only exercise the classic path.
    var planProvider: AIAdvisorProtocol?

    private let getSafeToSpendUseCase: GetSafeToSpendUseCase
    private let fetchTransactionsUseCase: FetchTransactionsUseCase
    private let syncUseCase: SyncTransactionsUseCase
    private let budgetRepository: BudgetRepositoryProtocol

    convenience init() {
        self.init(
            getSafeToSpendUseCase: GetSafeToSpendUseCase(),
            fetchTransactionsUseCase: FetchTransactionsUseCase(),
            syncUseCase: SyncTransactionsUseCase(),
            budgetRepository: BudgetRepository()
        )
        self.planProvider = AIAdvisorService()
    }

    init(
        getSafeToSpendUseCase: GetSafeToSpendUseCase,
        fetchTransactionsUseCase: FetchTransactionsUseCase,
        syncUseCase: SyncTransactionsUseCase,
        budgetRepository: BudgetRepositoryProtocol
    ) {
        self.getSafeToSpendUseCase = getSafeToSpendUseCase
        self.fetchTransactionsUseCase = fetchTransactionsUseCase
        self.syncUseCase = syncUseCase
        self.budgetRepository = budgetRepository
    }

    func loadDashboard() async {
        isLoading = true
        errorMessage = nil

        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.loadSafeToSpend() }
            group.addTask { await self.loadCurrentBudget() }
            group.addTask { await self.loadTransactions() }
        }

        isLoading = false
    }

    private func loadSafeToSpend() async {
        // A plan only replaces the classic figure once the user has actually set one up.
        if let planProvider, let plan = try? await planProvider.getPlan(),
           !plan.obligations.isEmpty || !plan.goals.isEmpty {
            safeToSpend = Money(amount: plan.dailyAllowance, currency: plan.currency)
            daysLeft = plan.daysLeft
            usesPlan = true
            let goal = plan.goals.first { $0.progress < 1 }
            WidgetSnapshotStore.publish(WidgetSnapshot(
                dailyAllowance: NSDecimalNumber(decimal: plan.dailyAllowance).doubleValue,
                currency: plan.currency,
                daysLeft: plan.daysLeft,
                remainingPool: NSDecimalNumber(decimal: plan.remainingPool).doubleValue,
                goalName: goal?.name,
                goalProgress: goal?.progress,
                updatedAt: Date()
            ))
            return
        }
        usesPlan = false
        do {
            let details = try await getSafeToSpendUseCase.executeDetailed()
            safeToSpend = details.dailyAmount
            daysLeft = details.daysLeft
            WidgetSnapshotStore.publish(WidgetSnapshot(
                dailyAllowance: NSDecimalNumber(decimal: details.dailyAmount.amount).doubleValue,
                currency: details.dailyAmount.currency,
                daysLeft: details.daysLeft,
                remainingPool: NSDecimalNumber(decimal: details.remainingBudget.amount).doubleValue,
                goalName: nil, goalProgress: nil, updatedAt: Date()
            ))
        } catch let error as NetworkError {
            if case .httpError(404, _) = error {
                hasBudget = false
            } else {
                errorMessage = error.localizedDescription
            }
        } catch {
            errorMessage = "Couldn't load safe-to-spend. Please try again."
        }
    }

    private func loadCurrentBudget() async {
        do {
            currentBudget = try await budgetRepository.getCurrentBudget()
            hasBudget = true
        } catch let error as NetworkError {
            if case .httpError(404, _) = error {
                hasBudget = false
            } else {
                errorMessage = error.localizedDescription
            }
        } catch {
            errorMessage = "Couldn't load your budget. Please try again."
        }
    }

    private func loadTransactions() async {
        do {
            transactions = try await fetchTransactionsUseCase.executeForCurrentMonth()
        } catch let error as NetworkError {
            errorMessage = error.localizedDescription
        } catch {
            errorMessage = "Couldn't load transactions. Please try again."
        }
    }

    func sync() async {
        isSyncing = true
        syncMessage = nil
        do {
            let newCount = try await syncUseCase.execute()
            syncMessage = newCount > 0 ? "Imported \(newCount) new transaction\(newCount == 1 ? "" : "s")" : "Already up to date"
            if newCount > 0 {
                await loadDashboard()
            }
        } catch {
            syncMessage = "Sync failed"
        }
        isSyncing = false
    }
}
