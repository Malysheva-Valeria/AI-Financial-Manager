//
//  DashboardViewModelTests.swift
//  Pet-IOS-ProjectTests
//

import XCTest
@testable import Pet_IOS_Project

// MARK: - Mock BudgetRepository

final class MockBudgetRepository: BudgetRepositoryProtocol {
    var budgetToReturn: Budget?
    var budgetError: Error?
    var safeToSpendToReturn = SafeToSpendDetails(
        dailyAmount: Money(amount: 50, currency: "UAH"),
        daysLeft: 10,
        remainingBudget: Money(amount: 500, currency: "UAH")
    )
    var safeToSpendError: Error?

    func getCurrentBudget() async throws -> Budget {
        if let budgetError { throw budgetError }
        guard let budgetToReturn else { throw NetworkError.httpError(404, "not found") }
        return budgetToReturn
    }

    func createBudget(monthlyIncome: Money, periodStartDate: Date, periodEndDate: Date) async throws -> Budget {
        guard let budgetToReturn else { throw NetworkError.httpError(404, "not found") }
        return budgetToReturn
    }

    func getSafeToSpend() async throws -> SafeToSpendDetails {
        if let safeToSpendError { throw safeToSpendError }
        return safeToSpendToReturn
    }
}

// MARK: - Tests

@MainActor
final class DashboardViewModelTests: XCTestCase {

    private func makeViewModel(
        budgetRepo: MockBudgetRepository = MockBudgetRepository(),
        transactionRepo: MockTransactionRepository = MockTransactionRepository()
    ) -> DashboardViewModel {
        DashboardViewModel(
            getSafeToSpendUseCase: GetSafeToSpendUseCase(budgetRepository: budgetRepo),
            fetchTransactionsUseCase: FetchTransactionsUseCase(transactionRepository: transactionRepo),
            syncUseCase: SyncTransactionsUseCase(transactionRepository: transactionRepo),
            budgetRepository: budgetRepo
        )
    }

    func test_loadDashboard_populatesSafeToSpendAndBudgetAndTransactions() async {
        let budgetRepo = MockBudgetRepository()
        budgetRepo.budgetToReturn = Budget(
            monthlyIncome: Money(amount: 30000, currency: "UAH"),
            allocatedNeeds: Money(amount: 15000, currency: "UAH"),
            allocatedWants: Money(amount: 9000, currency: "UAH"),
            allocatedSavings: Money(amount: 6000, currency: "UAH"),
            periodStartDate: Date(),
            periodEndDate: Date()
        )
        budgetRepo.safeToSpendToReturn = SafeToSpendDetails(
            dailyAmount: Money(amount: 75, currency: "UAH"),
            daysLeft: 12,
            remainingBudget: Money(amount: 900, currency: "UAH")
        )
        let transactionRepo = MockTransactionRepository()
        transactionRepo.transactionsToReturn = [MockData.transaction(id: "1")]

        let vm = makeViewModel(budgetRepo: budgetRepo, transactionRepo: transactionRepo)
        await vm.loadDashboard()

        XCTAssertEqual(vm.safeToSpend.amount, 75)
        XCTAssertEqual(vm.daysLeft, 12)
        XCTAssertTrue(vm.hasBudget)
        XCTAssertEqual(vm.transactions.count, 1)
        XCTAssertNil(vm.errorMessage)
        XCTAssertFalse(vm.isLoading)
    }

    func test_loadDashboard_no404Budget_setsHasBudgetFalseWithoutError() async {
        let budgetRepo = MockBudgetRepository()
        budgetRepo.budgetError = NetworkError.httpError(404, "No active budget")
        budgetRepo.safeToSpendError = NetworkError.httpError(404, "No active budget")

        let vm = makeViewModel(budgetRepo: budgetRepo)
        await vm.loadDashboard()

        XCTAssertFalse(vm.hasBudget)
        XCTAssertNil(vm.errorMessage)
    }

    func test_loadDashboard_serverError_setsErrorMessage() async {
        let budgetRepo = MockBudgetRepository()
        budgetRepo.budgetError = NetworkError.serverError

        let vm = makeViewModel(budgetRepo: budgetRepo)
        await vm.loadDashboard()

        XCTAssertNotNil(vm.errorMessage)
    }

    func test_loadDashboard_transactionsFailure_setsErrorMessage() async {
        let transactionRepo = MockTransactionRepository()
        transactionRepo.errorToThrow = NetworkError.serverError

        let vm = makeViewModel(transactionRepo: transactionRepo)
        await vm.loadDashboard()

        XCTAssertNotNil(vm.errorMessage)
    }

    func test_sync_noNewTransactions_showsUpToDateMessage() async {
        let transactionRepo = MockTransactionRepository()
        transactionRepo.syncCountToReturn = 0

        let vm = makeViewModel(transactionRepo: transactionRepo)
        await vm.sync()

        XCTAssertEqual(vm.syncMessage, "Already up to date")
        XCTAssertFalse(vm.isSyncing)
    }

    func test_sync_newTransactions_showsImportedCountMessage() async {
        let transactionRepo = MockTransactionRepository()
        transactionRepo.syncCountToReturn = 3

        let vm = makeViewModel(transactionRepo: transactionRepo)
        await vm.sync()

        XCTAssertEqual(vm.syncMessage, "Imported 3 new transactions")
    }

    func test_sync_singleNewTransaction_usesSingularWording() async {
        let transactionRepo = MockTransactionRepository()
        transactionRepo.syncCountToReturn = 1

        let vm = makeViewModel(transactionRepo: transactionRepo)
        await vm.sync()

        XCTAssertEqual(vm.syncMessage, "Imported 1 new transaction")
    }

    func test_sync_error_showsFailureMessage() async {
        let transactionRepo = MockTransactionRepository()
        transactionRepo.errorToThrow = NetworkError.serverError

        let vm = makeViewModel(transactionRepo: transactionRepo)
        await vm.sync()

        XCTAssertEqual(vm.syncMessage, "Sync failed")
        XCTAssertFalse(vm.isSyncing)
    }

    // MARK: - Personal plan source

    func test_loadDashboard_usesPlanAllowanceWhenPlanHasObligations() async {
        let vm = makeViewModel()
        let advisor = MockAIAdvisorService()
        advisor.planToReturn = PersonalPlan(
            currency: "UAH", income: 30000,
            obligations: [PlanObligation(id: 1, name: "Rent", amount: 10000)], obligationsTotal: 10000,
            goals: [], goalsMonthlyTotal: 0, dailyAllowance: 640, remainingPool: 12800, daysLeft: 20, status: .onTrack
        )
        vm.planProvider = advisor

        await vm.loadDashboard()

        XCTAssertTrue(vm.usesPlan)
        XCTAssertEqual(vm.safeToSpend.amount, 640)
        XCTAssertEqual(vm.daysLeft, 20)
    }

    func test_loadDashboard_fallsBackToClassicWhenPlanIsEmpty() async {
        let vm = makeViewModel()
        vm.planProvider = MockAIAdvisorService()   // default plan: no obligations, no goals

        await vm.loadDashboard()

        XCTAssertFalse(vm.usesPlan)
        XCTAssertEqual(vm.safeToSpend.amount, 50)   // MockBudgetRepository default
    }
}
