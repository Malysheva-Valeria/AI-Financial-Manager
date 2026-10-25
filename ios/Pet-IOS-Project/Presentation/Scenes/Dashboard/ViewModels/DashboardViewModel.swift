//
//  DashboardViewModel.swift
//  Pet-IOS-Project
//

import Foundation
import Combine

@MainActor
class DashboardViewModel: ObservableObject {
    // Not hopped to the main actor: with default MainActor isolation, nested isolated
    // deinits aborted at teardown outside a task (see TeardownOutsideTaskTests).
    nonisolated deinit {}
    @Published var safeToSpend: Money = Money.zero()
    @Published var daysLeft: Int = 0
    /// Left for the rest of the month after bills and goals (API: remaining_pool / remaining_wants).
    @Published private(set) var remainingThisMonth: Money?
    @Published var transactions: [Transaction] = []
    @Published var currentBudget: Budget?
    @Published var isLoading = false
    @Published var isSyncing = false
    @Published var syncMessage: String?
    @Published var errorMessage: String?
    @Published var hasBudget: Bool = true
    /// The last load of that part failed: show the error banner, not "no budget" / "no
    /// transactions" (a 429 right after creating a budget used to say there was none).
    @Published private(set) var budgetLoadFailed = false
    @Published private(set) var transactionsLoadFailed = false
    /// False until the first load finishes: the screen shows placeholders instead of
    /// "0,00 ₴ · 0 days left" while /plan (slow) is still answering.
    @Published private(set) var hasLoaded = false
    /// True when the daily figure comes from the user's personal plan (obligations/goals),
    /// false when it is the classic 50/30/20 safe-to-spend.
    @Published var usesPlan = false
    /// Bank sync only exists in Monobank mode; in manual mode the API answers 400,
    /// so the sync button is hidden until we know the user is on AUTO_MONO.
    @Published var canSync = false

    /// Personal-plan source; nil in unit tests that only exercise the classic path.
    var planProvider: AIAdvisorProtocol?
    /// Source of the tracking mode; nil in unit tests (sync stays hidden).
    var userProvider: UserRepositoryProtocol?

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
        self.userProvider = UserRepository()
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
        hasLoaded = true
    }

    /// One "per day" figure for the whole app: `/plan/` daily_allowance — what the Plan screen,
    /// the Advisor header and the widget show (money left after bills and goal contributions,
    /// divided by the days left). `/budgets/safe-to-spend` returns the same number and is only
    /// the fallback if the plan call fails. It used to be used whenever no bill or goal existed,
    /// and then showed a different (wants-only) figure than the Plan screen.
    private func loadSafeToSpend() async {
        if let planProvider {
            do {
                let plan = try await planProvider.getPlan()
                usesPlan = true
                let goal = plan.goals.first { $0.progress < 1 }
                show(daily: Money(amount: plan.dailyAllowance, currency: plan.currency),
                     daysLeft: plan.daysLeft, remaining: plan.remainingPool,
                     goalName: goal?.name, goalProgress: goal?.progress)
                return
            } catch NetworkError.httpError(404, _) {
                // No budget covering today: decided by loadCurrentBudget.
                usesPlan = false
                safeToSpend = Money.zero()
                daysLeft = 0
                return
            } catch {
                // Try the same figure from the budget endpoint below.
            }
        }
        usesPlan = false
        do {
            let details = try await getSafeToSpendUseCase.executeDetailed()
            show(daily: details.dailyAmount, daysLeft: details.daysLeft,
                 remaining: details.remainingBudget.amount, goalName: nil, goalProgress: nil)
        } catch NetworkError.httpError(404, _) {
            // No budget: decided by loadCurrentBudget only (both used to race on hasBudget).
            safeToSpend = Money.zero()
            daysLeft = 0
        } catch {
            errorMessage = error.userMessage(fallback: "Couldn't load safe-to-spend. Please try again.".localized)
        }
    }

    private func show(daily: Money, daysLeft: Int, remaining: Decimal, goalName: String?, goalProgress: Double?) {
        safeToSpend = daily
        self.daysLeft = daysLeft
        remainingThisMonth = Money(amount: remaining, currency: daily.currency)
        WidgetSnapshotStore.publish(WidgetSnapshot(
            dailyAllowance: NSDecimalNumber(decimal: daily.amount).doubleValue,
            currency: daily.currency,
            daysLeft: daysLeft,
            remainingPool: NSDecimalNumber(decimal: remaining).doubleValue,
            goalName: goalName,
            goalProgress: goalProgress,
            updatedAt: Date()
        ))
    }

    private func loadCurrentBudget() async {
        do {
            currentBudget = try await budgetRepository.getCurrentBudget()
            hasBudget = true
            budgetLoadFailed = false
        } catch NetworkError.httpError(404, _) {
            currentBudget = nil
            hasBudget = false
            budgetLoadFailed = false
        } catch {
            budgetLoadFailed = true
            errorMessage = error.userMessage(fallback: "Couldn't load your budget. Please try again.".localized)
        }
    }

    private func loadTransactions() async {
        do {
            transactions = try await fetchTransactionsUseCase.executeForCurrentMonth()
            transactionsLoadFailed = false
        } catch {
            transactionsLoadFailed = true
            errorMessage = error.userMessage(fallback: "Couldn't load transactions. Please try again.".localized)
        }
    }

    /// Re-read on every appearance: the mode can be switched in Settings meanwhile.
    func refreshSyncAvailability() async {
        guard let userProvider, let user = try? await userProvider.getCurrentUser() else { return }
        canSync = user.trackingMode == .autoMono
    }

    func sync() async {
        guard canSync else { return }
        isSyncing = true
        syncMessage = nil
        do {
            let newCount = try await syncUseCase.execute()
            switch newCount {
            case 0: syncMessage = "Already up to date".localized
            case 1: syncMessage = "Imported 1 new transaction".localized
            default: syncMessage = String(format: "Imported %d new transactions".localized, newCount)
            }
            if newCount > 0 {
                await loadDashboard()
            }
        } catch {
            syncMessage = "Sync failed".localized
        }
        isSyncing = false
    }
}
