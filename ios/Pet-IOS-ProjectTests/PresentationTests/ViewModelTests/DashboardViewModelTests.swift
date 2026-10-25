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

// MARK: - Mock UserRepository

final class MockUserRepository: UserRepositoryProtocol {
    var mode: TrackingMode = .manual
    var cashReminderEnabled = false
    var reminderUpdateError: Error?
    private(set) var reminderUpdates: [Bool] = []
    private(set) var settingsUpdates: [TrackingMode] = []

    func getCurrentUser() async throws -> UserProfile {
        if let profileError { throw profileError }
        return UserProfile(id: 1, email: "u@example.com", trackingMode: mode, createdAt: Date(),
                    cashReminderEnabled: cashReminderEnabled)
    }
    var settingsError: Error?
    var profileError: Error?
    private(set) var sentTokens: [String?] = []

    func updateSettings(trackingMode: TrackingMode, monobankToken: String?) async throws {
        settingsUpdates.append(trackingMode)
        sentTokens.append(monobankToken)
        if let settingsError { throw settingsError }
        mode = trackingMode
    }
    func updateCashReminder(enabled: Bool) async throws -> Bool {
        reminderUpdates.append(enabled)
        if let reminderUpdateError { throw reminderUpdateError }
        cashReminderEnabled = enabled
        return enabled
    }
    func deleteAccount() async throws {}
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
        vm.canSync = true   // Monobank user
        await vm.sync()

        XCTAssertEqual(vm.syncMessage, "Already up to date".localized)
        XCTAssertFalse(vm.isSyncing)
    }

    func test_sync_newTransactions_showsImportedCountMessage() async {
        let transactionRepo = MockTransactionRepository()
        transactionRepo.syncCountToReturn = 3

        let vm = makeViewModel(transactionRepo: transactionRepo)
        vm.canSync = true   // Monobank user
        await vm.sync()

        XCTAssertEqual(vm.syncMessage, String(format: "Imported %d new transactions".localized, 3))
    }

    func test_sync_singleNewTransaction_usesSingularWording() async {
        let transactionRepo = MockTransactionRepository()
        transactionRepo.syncCountToReturn = 1

        let vm = makeViewModel(transactionRepo: transactionRepo)
        vm.canSync = true   // Monobank user
        await vm.sync()

        XCTAssertEqual(vm.syncMessage, "Imported 1 new transaction".localized)
    }

    func test_sync_error_showsFailureMessage() async {
        let transactionRepo = MockTransactionRepository()
        transactionRepo.errorToThrow = NetworkError.serverError

        let vm = makeViewModel(transactionRepo: transactionRepo)
        vm.canSync = true   // Monobank user
        await vm.sync()

        XCTAssertEqual(vm.syncMessage, "Sync failed".localized)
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

    // MARK: - One "per day" figure (run 5)

    func test_dashboardAndPlanScreen_showTheSameDailyFigure_evenWithoutBillsOrGoals() async {
        let advisor = MockAIAdvisorService()        // plan without obligations/goals: 1000 a day
        let vm = makeViewModel()                    // budget endpoint would say 50
        vm.planProvider = advisor
        let planVM = PlanViewModel(service: advisor)

        await vm.loadDashboard()
        await planVM.load()

        XCTAssertEqual(vm.safeToSpend.amount, planVM.plan?.dailyAllowance)
        XCTAssertEqual(vm.safeToSpend.amount, 1000)
        XCTAssertEqual(vm.daysLeft, planVM.plan?.daysLeft)
        XCTAssertEqual(vm.remainingThisMonth?.amount, planVM.plan?.remainingPool)
    }

    func test_planCallFails_usesTheBudgetEndpointsSameFigure() async {
        let advisor = MockAIAdvisorService()
        advisor.planError = NetworkError.serverError
        let vm = makeViewModel()
        vm.planProvider = advisor

        await vm.loadDashboard()

        XCTAssertFalse(vm.usesPlan)
        XCTAssertEqual(vm.safeToSpend.amount, 50)   // MockBudgetRepository default
        XCTAssertNil(vm.errorMessage)
    }

    func test_noBudget_planIs404_showsNoFigureAndNoError() async {
        let advisor = MockAIAdvisorService()
        advisor.planError = NetworkError.httpError(404, "No budget")
        let budgetRepo = MockBudgetRepository()
        let vm = makeViewModel(budgetRepo: budgetRepo)
        vm.planProvider = advisor

        await vm.loadDashboard()

        XCTAssertEqual(vm.safeToSpend.amount, 0)
        XCTAssertFalse(vm.hasBudget)
        XCTAssertNil(vm.errorMessage)
    }

    func test_sync_isHiddenInManualMode_andShownForMonobank() async {
        let vm = makeViewModel()
        let users = MockUserRepository()
        vm.userProvider = users

        await vm.refreshSyncAvailability()
        XCTAssertFalse(vm.canSync, "manual users get 400 from /transactions/sync")

        users.mode = .autoMono
        await vm.refreshSyncAvailability()
        XCTAssertTrue(vm.canSync)
    }

    // MARK: - Failed reload is not "no data" (run 4)

    func test_reloadFailing_afterNoBudget_doesNotKeepClaimingThereIsNone() async {
        let budgetRepo = MockBudgetRepository()
        let transactionRepo = MockTransactionRepository()
        let vm = makeViewModel(budgetRepo: budgetRepo, transactionRepo: transactionRepo)
        await vm.loadDashboard()                       // 404: no budget yet
        XCTAssertFalse(vm.hasBudget)
        XCTAssertFalse(vm.budgetLoadFailed)

        // The user creates a budget; the reload hits the rate limiter.
        budgetRepo.budgetError = NetworkError.rateLimited(retryAfter: 27)
        transactionRepo.errorToThrow = NetworkError.rateLimited(retryAfter: 27)
        await vm.loadDashboard()

        XCTAssertTrue(vm.budgetLoadFailed)             // view hides "No budget yet"
        XCTAssertTrue(vm.transactionsLoadFailed)       // view hides "No transactions"
        XCTAssertEqual(vm.errorMessage, NetworkError.rateLimited(retryAfter: 27).errorDescription)

        budgetRepo.budgetError = nil
        transactionRepo.errorToThrow = nil
        await vm.loadDashboard()                       // retry succeeds (still 404 here)
        XCTAssertFalse(vm.budgetLoadFailed)
        XCTAssertFalse(vm.transactionsLoadFailed)
    }

}

// MARK: - Add transaction form (lives here to avoid a new pbxproj entry)

@MainActor
final class AddTransactionViewModelTests: XCTestCase {

    func test_parsedAmount_acceptsDecimalComma() async {
        let vm = AddTransactionViewModel()
        vm.amount = "120,75"
        XCTAssertEqual(vm.parsedAmount, Decimal(string: "120.75"))
    }

    func test_blankNote_isSentAsNil_notAsTheCategoryName() async {
        let repo = MockTransactionRepository()
        let vm = AddTransactionViewModel(transactionRepository: repo, notifications: NotificationCenter())
        vm.selectedCategory = .groceries
        vm.description = "   "
        vm.amount = "10"
        XCTAssertNil(vm.noteToSend)
        await vm.saveTransaction()
        XCTAssertNil(repo.createdKeysAndNotes.last?.note)

        vm.description = " Coffee "
        XCTAssertEqual(vm.noteToSend, "Coffee")
    }

    func test_save_amountOverDatabaseLimit_showsClearErrorWithoutCallingAPI() async {
        let vm = AddTransactionViewModel()
        vm.amount = "1000000000"

        await vm.saveTransaction()

        XCTAssertEqual(vm.errorMessage, "Amount is too large".localized)
        XCTAssertFalse(vm.isSaved)
        XCTAssertFalse(vm.isLoading)
    }

    func test_parseUserAmount_rejectsTrailingGarbageInsteadOfTruncating() {
        XCTAssertNil(Money.parseUserAmount("85б40"), "used to save 85")
        XCTAssertNil(Money.parseUserAmount("12abc"))
        XCTAssertNil(Money.parseUserAmount("1.234"), "more than 2 decimals")
        XCTAssertNil(Money.parseUserAmount("0"))
        XCTAssertNil(Money.parseUserAmount("-5"))
        XCTAssertNil(Money.parseUserAmount(""))
    }

    func test_parseUserAmount_acceptsCommaDotAndThousandsSpaces() {
        XCTAssertEqual(Money.parseUserAmount("85,40"), Decimal(string: "85.4"))
        XCTAssertEqual(Money.parseUserAmount("1 500"), 1500)
        XCTAssertEqual(Money.parseUserAmount("25\u{202F}000,5"), Decimal(string: "25000.5"))
        XCTAssertEqual(Money.parseUserAmount(" 300 "), 300)
    }

    // MARK: - Idempotency-Key (run 5)

    func test_everyRetryOfOneForm_sendsTheSameKey() async {
        let repo = MockTransactionRepository()
        repo.errorToThrow = NetworkError.timeout
        let vm = AddTransactionViewModel(transactionRepository: repo, notifications: NotificationCenter())
        vm.amount = "77"

        await vm.saveTransaction()                       // timed out
        XCTAssertFalse(vm.isSaved)
        XCTAssertEqual(vm.errorMessage, "The server didn't answer in time. The transaction may already be saved — save again, it won't be duplicated.".localized)
        repo.errorToThrow = NetworkError.offline
        await vm.saveTransaction()                       // lost connection
        repo.errorToThrow = nil
        await vm.saveTransaction()                       // succeeds

        let keys = repo.createdKeysAndNotes.map(\.key)
        XCTAssertEqual(keys.count, 3)
        XCTAssertEqual(Set(keys).count, 1, "one key for all attempts")
        XCTAssertEqual(keys.first, vm.idempotencyKey)
        XCTAssertTrue(vm.isSaved)
    }

    func test_newForm_getsANewKey_withinTheAPIFormat() {
        let first = AddTransactionViewModel(transactionRepository: MockTransactionRepository(), notifications: NotificationCenter())
        let second = AddTransactionViewModel(transactionRepository: MockTransactionRepository(), notifications: NotificationCenter())
        XCTAssertNotEqual(first.idempotencyKey, second.idempotencyKey)
        for key in [first.idempotencyKey, second.idempotencyKey] {
            XCTAssertTrue((8...64).contains(key.count))
            XCTAssertNil(key.range(of: "[^A-Za-z0-9_-]", options: .regularExpression))
        }
    }

    // MARK: - Kyiv "today" (run 5)

    func test_latestAllowedDate_isKyivToday_evenOnAPhoneAhead() {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        // 01:30 on 26 October in Tokyo is still 25 October (19:30) in Kyiv.
        let now = tokyo.date(from: DateComponents(year: 2026, month: 10, day: 26, hour: 1, minute: 30))!
        let latest = Transaction.latestAllowedDate(now: now, calendar: tokyo)
        let day = tokyo.dateComponents([.year, .month, .day], from: latest)
        XCTAssertEqual([day.year, day.month, day.day], [2026, 10, 25])
    }

    func test_latestAllowedDate_afterKyivMidnight_isTheNewDay() {
        var kyiv = Calendar(identifier: .gregorian)
        kyiv.timeZone = TimeZone(identifier: "Europe/Kyiv")!
        // 00:20 on 25 October in Kyiv: UTC is still the 24th, the API's today is the 25th.
        let now = kyiv.date(from: DateComponents(year: 2026, month: 10, day: 25, hour: 0, minute: 20))!
        let day = kyiv.dateComponents([.day], from: Transaction.latestAllowedDate(now: now, calendar: kyiv))
        XCTAssertEqual(day.day, 25)
    }

}

// MARK: - Budget creation form

@MainActor
final class BudgetCreationTests: XCTestCase {

    private func makeViewModel(_ repo: MockBudgetRepository = MockBudgetRepository()) -> BudgetViewModel {
        BudgetViewModel(budgetRepository: repo,
                        fetchTransactionsUseCase: FetchTransactionsUseCase(transactionRepository: MockTransactionRepository()))
    }

    func test_load_serverError_isAnErrorState_notTheCreateForm() async {
        let repo = MockBudgetRepository()
        repo.budgetError = NetworkError.timeout
        let vm = makeViewModel(repo)

        await vm.load()

        XCTAssertEqual(vm.loadError, NetworkError.timeout.localizedDescription)
        XCTAssertNil(vm.budget)
    }

    func test_load_404_meansNoBudgetYet_withoutError() async {
        let vm = makeViewModel(MockBudgetRepository())   // no budget -> 404
        await vm.load()
        XCTAssertFalse(vm.hasBudget)
        XCTAssertNil(vm.loadError)
    }

    func test_load_transactionsFail_reportsInsteadOfShowingZeroSpent() async {
        let repo = MockBudgetRepository()
        repo.budgetToReturn = Budget(
            monthlyIncome: Money(amount: 1000, currency: "UAH"),
            allocatedNeeds: Money(amount: 500, currency: "UAH"),
            allocatedWants: Money(amount: 300, currency: "UAH"),
            allocatedSavings: Money(amount: 200, currency: "UAH"),
            periodStartDate: Date(), periodEndDate: Date())
        let txRepo = MockTransactionRepository()
        txRepo.errorToThrow = NetworkError.offline
        let vm = BudgetViewModel(budgetRepository: repo,
                                 fetchTransactionsUseCase: FetchTransactionsUseCase(transactionRepository: txRepo))

        await vm.load()

        XCTAssertTrue(vm.hasBudget)
        XCTAssertEqual(vm.errorMessage, NetworkError.offline.localizedDescription)
    }

    func test_createBudget_incomeOverDatabaseLimit_showsErrorWithoutCallingAPI() async {
        let vm = makeViewModel()
        vm.incomeText = "1000000000"

        await vm.createBudget()

        XCTAssertEqual(vm.createError, "Amount is too large".localized)
        XCTAssertFalse(vm.hasBudget)
    }

    func test_createBudget_emptyOrGarbageIncome_isRejected() async {
        let vm = makeViewModel()
        for text in ["", "abc", "0", "-100"] {
            vm.incomeText = text
            await vm.createBudget()
            XCTAssertEqual(vm.createError, "Enter a valid income amount".localized, "input: \(text)")
        }
    }
}

// MARK: - Transaction list

@MainActor
final class TransactionListViewModelTests: XCTestCase {

    private func page(_ prefix: String, _ count: Int) -> [Transaction] {
        (1...count).map { MockData.transaction(id: "\(prefix)\($0)") }
    }

    func test_scrollingToLastRow_loadsNextPage_untilAShortPage() async {
        let repo = MockTransactionRepository()
        repo.pages = [page("a", 50), page("b", 3)]
        let vm = TransactionListViewModel(transactionRepository: repo, notifications: NotificationCenter())

        await vm.load()
        XCTAssertEqual(vm.allTransactions.count, 50)
        XCTAssertTrue(vm.hasMore)

        await vm.loadMoreIfNeeded(current: vm.allTransactions[10])   // not the last row: no request
        XCTAssertEqual(repo.fetchedPages, [1])

        await vm.loadMoreIfNeeded(current: vm.allTransactions.last!)
        XCTAssertEqual(vm.allTransactions.count, 53)
        XCTAssertFalse(vm.hasMore)
    }

    func test_firstPageFails_showsFullScreenErrorWithReason() async {
        let repo = MockTransactionRepository()
        repo.errorToThrow = NetworkError.offline
        let vm = TransactionListViewModel(transactionRepository: repo, notifications: NotificationCenter())

        await vm.load()

        XCTAssertEqual(vm.loadError, NetworkError.offline.localizedDescription)
        XCTAssertNil(vm.errorMessage)
    }

    func test_swipeDelete_onlyAsks_thenDeletesOnConfirm() async {
        let repo = MockTransactionRepository()
        repo.transactionsToReturn = page("t", 3)
        let vm = TransactionListViewModel(transactionRepository: repo, notifications: NotificationCenter())
        await vm.load()

        vm.requestDelete(at: IndexSet(integer: 1))
        XCTAssertEqual(vm.pendingDelete?.id, "t2")
        XCTAssertTrue(repo.deletedIds.isEmpty, "nothing deleted before confirmation")

        // What SwiftUI does: closing the dialog clears the binding before the button's Task runs.
        let presented = try! XCTUnwrap(vm.pendingDelete)
        vm.pendingDelete = nil
        await vm.confirmDelete(presented)
        XCTAssertEqual(repo.deletedIds, ["t2"])
        XCTAssertEqual(vm.allTransactions.map(\.id), ["t1", "t3"])
    }

    func test_deleteFails_putsRowBack_andExplains() async {
        let repo = MockTransactionRepository()
        repo.transactionsToReturn = page("t", 3)
        repo.deleteError = NetworkError.timeout
        let vm = TransactionListViewModel(transactionRepository: repo, notifications: NotificationCenter())
        await vm.load()

        await vm.delete(vm.allTransactions[1])

        XCTAssertEqual(vm.allTransactions.map(\.id), ["t1", "t2", "t3"])
        XCTAssertEqual(vm.errorMessage, NetworkError.timeout.localizedDescription)
    }

    func test_updateFails_returnsMessageForTheSheet() async {
        let repo = MockTransactionRepository()
        repo.transactionsToReturn = page("t", 1)
        let vm = TransactionListViewModel(transactionRepository: repo, notifications: NotificationCenter())
        await vm.load()
        repo.errorToThrow = NetworkError.httpError(422, "Description cannot be empty")

        let message = await vm.update(vm.allTransactions[0])

        XCTAssertEqual(message, "Description cannot be empty")
    }
}
