// Cash reminder scheduling and the Settings toggle.

import XCTest
import UserNotifications
@testable import Pet_IOS_Project

final class FakeNotificationScheduler: LocalNotificationScheduling {
    var status: UNAuthorizationStatus = .authorized
    var grantOnRequest = true
    private(set) var permissionRequests = 0
    private(set) var pending: [String: UNNotificationRequest] = [:]

    func authorizationStatus() async -> UNAuthorizationStatus { status }
    func requestAuthorization() async -> Bool {
        permissionRequests += 1
        status = grantOnRequest ? .authorized : .denied
        return grantOnRequest
    }
    var addError: Error?
    func add(_ request: UNNotificationRequest) async throws {
        if let addError { throw addError }
        pending[request.identifier] = request
    }
    func removePendingRequests(withIdentifiers ids: [String]) { ids.forEach { pending[$0] = nil } }

    var isScheduled: Bool { pending[CashReminderService.requestIdentifier] != nil }
}

// MARK: - Scheduling rules

@MainActor
final class CashReminderServiceTests: XCTestCase {

    private func makeService(_ fake: FakeNotificationScheduler, user: MockUserRepository = MockUserRepository()) -> CashReminderService {
        CashReminderService(scheduler: fake, userRepository: user)
    }

    func test_enabledManual_schedulesDailyAt21() async throws {
        let fake = FakeNotificationScheduler()
        let outcome = await makeService(fake).apply(enabled: true, mode: .manual, askPermission: false)

        XCTAssertEqual(outcome, .scheduled)
        let request = try XCTUnwrap(fake.pending[CashReminderService.requestIdentifier])
        let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertTrue(trigger.repeats)
        XCTAssertEqual(trigger.dateComponents.hour, 21)
        XCTAssertEqual(trigger.dateComponents.minute, 0)
        XCTAssertEqual(request.content.title, "Cash spending".localized)
    }

    func test_applyTwice_keepsSingleRequest() async {
        let fake = FakeNotificationScheduler()
        let service = makeService(fake)
        await service.apply(enabled: true, mode: .manual, askPermission: false)
        await service.apply(enabled: true, mode: .manual, askPermission: false)
        XCTAssertEqual(fake.pending.count, 1)
    }

    func test_disabled_cancels() async {
        let fake = FakeNotificationScheduler()
        let service = makeService(fake)
        await service.apply(enabled: true, mode: .manual, askPermission: false)

        let outcome = await service.apply(enabled: false, mode: .manual, askPermission: false)

        XCTAssertEqual(outcome, .cancelled)
        XCTAssertFalse(fake.isScheduled)
    }

    func test_monobankMode_cancelsEvenWhenEnabled() async {
        let fake = FakeNotificationScheduler()
        let service = makeService(fake)
        await service.apply(enabled: true, mode: .manual, askPermission: false)

        let outcome = await service.apply(enabled: true, mode: .autoMono, askPermission: false)

        XCTAssertEqual(outcome, .cancelled)
        XCTAssertFalse(fake.isScheduled)
    }

    func test_notDetermined_asksOnceAndSchedulesWhenGranted() async {
        let fake = FakeNotificationScheduler()
        fake.status = .notDetermined
        let outcome = await makeService(fake).apply(enabled: true, mode: .manual, askPermission: true)
        XCTAssertEqual(fake.permissionRequests, 1)
        XCTAssertEqual(outcome, .scheduled)
    }

    func test_permissionDeclined_reportsDeniedAndSchedulesNothing() async {
        let fake = FakeNotificationScheduler()
        fake.status = .notDetermined
        fake.grantOnRequest = false
        let outcome = await makeService(fake).apply(enabled: true, mode: .manual, askPermission: true)
        XCTAssertEqual(outcome, .permissionDenied)
        XCTAssertFalse(fake.isScheduled)
    }

    func test_notDetermined_withoutAsking_doesNotPrompt() async {
        let fake = FakeNotificationScheduler()
        fake.status = .notDetermined
        let outcome = await makeService(fake).apply(enabled: true, mode: .manual, askPermission: false)
        XCTAssertEqual(fake.permissionRequests, 0)
        XCTAssertEqual(outcome, .permissionDenied)
    }

    func test_cancel_removesPending() async {
        let fake = FakeNotificationScheduler()
        let service = makeService(fake)
        await service.apply(enabled: true, mode: .manual, askPermission: false)
        service.cancel()
        XCTAssertFalse(fake.isScheduled)
    }

    func test_syncFromServer_restoresServerValue() async {
        let fake = FakeNotificationScheduler()
        let user = MockUserRepository()
        user.cashReminderEnabled = true
        await makeService(fake, user: user).syncFromServer()
        XCTAssertTrue(fake.isScheduled)

        user.cashReminderEnabled = false
        await makeService(fake, user: user).syncFromServer()
        XCTAssertFalse(fake.isScheduled)
    }
}

// MARK: - Settings toggle

@MainActor
final class SettingsCashReminderTests: XCTestCase {

    private func makeViewModel(user: MockUserRepository, fake: FakeNotificationScheduler) -> SettingsViewModel {
        SettingsViewModel(
            logoutUseCase: LogoutUseCase(storage: MockStorageService()),
            userRepository: user,
            reminders: CashReminderService(scheduler: fake, userRepository: user)
        )
    }

    func test_loadProfile_initialisesToggleFromServer() async {
        let user = MockUserRepository()
        user.cashReminderEnabled = true
        let vm = makeViewModel(user: user, fake: FakeNotificationScheduler())

        XCTAssertFalse(vm.cashReminder, "no hard-coded default before the server answers")
        await vm.loadProfile()
        XCTAssertTrue(vm.cashReminder)
    }

    func test_turnOn_savesOnlyTheFlagAndSchedules() async {
        let user = MockUserRepository()
        let fake = FakeNotificationScheduler()
        let vm = makeViewModel(user: user, fake: fake)
        await vm.loadProfile()

        await vm.setCashReminder(true)

        XCTAssertEqual(user.reminderUpdates, [true])
        XCTAssertTrue(user.settingsUpdates.isEmpty, "tracking mode is not re-sent")
        XCTAssertTrue(vm.cashReminder)
        XCTAssertTrue(fake.isScheduled)
        XCTAssertNil(vm.reminderError)
    }

    func test_turnOn_whenIOSRefusesToSchedule_switchGoesBack_andNothingIsSaved() async {
        // Toggle shows "on" only when a reminder is actually scheduled.
        let user = MockUserRepository()
        let fake = FakeNotificationScheduler()
        fake.addError = NSError(domain: "UNErrorDomain", code: 1)
        let vm = makeViewModel(user: user, fake: fake)
        await vm.loadProfile()

        await vm.setCashReminder(true)

        XCTAssertFalse(vm.cashReminder)
        XCTAssertFalse(fake.isScheduled)
        XCTAssertTrue(user.reminderUpdates.isEmpty)
        XCTAssertEqual(vm.reminderError, "Couldn't schedule the reminder. Please try again.".localized)
    }

    func test_turnOff_savesAndCancels() async {
        let user = MockUserRepository()
        user.cashReminderEnabled = true
        let fake = FakeNotificationScheduler()
        let vm = makeViewModel(user: user, fake: fake)
        await vm.loadProfile()
        await CashReminderService(scheduler: fake, userRepository: user).apply(enabled: true, mode: .manual, askPermission: false)

        await vm.setCashReminder(false)

        XCTAssertEqual(user.reminderUpdates, [false])
        XCTAssertFalse(vm.cashReminder)
        XCTAssertFalse(fake.isScheduled)
    }

    func test_saveFails_rollsBackToggleAndSchedule_andShowsError() async {
        let user = MockUserRepository()
        user.reminderUpdateError = NetworkError.offline
        let fake = FakeNotificationScheduler()
        let vm = makeViewModel(user: user, fake: fake)
        await vm.loadProfile()

        await vm.setCashReminder(true)

        XCTAssertFalse(vm.cashReminder, "switch returns to its previous position")
        XCTAssertFalse(fake.isScheduled, "nothing left scheduled for an unsaved setting")
        XCTAssertEqual(vm.reminderError,
                       String(format: "Couldn't save the reminder: %@".localized, NetworkError.offline.localizedDescription))
    }

    func test_permissionDenied_rollsBackWithoutCallingAPI() async {
        let user = MockUserRepository()
        let fake = FakeNotificationScheduler()
        fake.status = .denied
        let vm = makeViewModel(user: user, fake: fake)
        await vm.loadProfile()

        await vm.setCashReminder(true)

        XCTAssertFalse(vm.cashReminder)
        XCTAssertTrue(user.reminderUpdates.isEmpty)
        XCTAssertEqual(vm.reminderError,
                       "Allow notifications for this app in iOS Settings to get the reminder.".localized)
    }

    func test_switchingToMonobank_cancelsReminder() async {
        let user = MockUserRepository()
        user.cashReminderEnabled = true
        let fake = FakeNotificationScheduler()
        let vm = makeViewModel(user: user, fake: fake)
        await vm.loadProfile()
        await CashReminderService(scheduler: fake, userRepository: user).syncFromServer()
        XCTAssertTrue(fake.isScheduled)

        vm.trackingMode = .autoMono
        vm.monobankToken = "tok"
        await vm.save()

        XCTAssertEqual(user.settingsUpdates, [.autoMono])
        XCTAssertFalse(fake.isScheduled)
    }
}

// MARK: - Monobank connection (Settings) — no real token exists, so every branch is mocked

@MainActor
final class SettingsMonobankTests: XCTestCase {

    private func makeViewModel(_ user: MockUserRepository, fake: FakeNotificationScheduler = FakeNotificationScheduler()) -> SettingsViewModel {
        SettingsViewModel(logoutUseCase: LogoutUseCase(storage: MockStorageService()),
                          userRepository: user,
                          reminders: CashReminderService(scheduler: fake, userRepository: user))
    }

    func test_connect_withoutToken_isRejectedLocally() async {
        let user = MockUserRepository()
        let vm = makeViewModel(user)
        await vm.loadProfile()
        vm.trackingMode = .autoMono

        await vm.save()

        XCTAssertEqual(vm.saveError, "Please enter your Monobank token".localized)
        XCTAssertTrue(user.settingsUpdates.isEmpty)
    }

    func test_connect_success_marksConnected_clearsToken_andCancelsCashReminder() async {
        let user = MockUserRepository()
        user.cashReminderEnabled = true
        let fake = FakeNotificationScheduler()
        let vm = makeViewModel(user, fake: fake)
        await vm.loadProfile()
        await CashReminderService(scheduler: fake, userRepository: user).syncFromServer()
        vm.trackingMode = .autoMono
        vm.monobankToken = "  uTokEn123  "

        await vm.save()

        XCTAssertEqual(user.sentTokens, ["uTokEn123"])
        XCTAssertTrue(vm.isMonobankConnected)
        XCTAssertEqual(vm.monobankToken, "", "secret not kept in memory")
        XCTAssertTrue(vm.saveSucceeded)
        XCTAssertFalse(fake.isScheduled, "no cash reminder in Monobank mode")
    }

    func test_connect_invalidToken_showsClearMessage() async {
        let user = MockUserRepository()
        user.settingsError = NetworkError.httpError(400, "Invalid Monobank token")
        let vm = makeViewModel(user)
        await vm.loadProfile()
        vm.trackingMode = .autoMono
        vm.monobankToken = "bad"

        await vm.save()

        XCTAssertEqual(vm.saveError, "monobank_invalid_token".localized)
        XCTAssertFalse(vm.isMonobankConnected)
        XCTAssertFalse(vm.saveSucceeded)
    }

    func test_connect_offline_explainsNetwork() async {
        let user = MockUserRepository()
        user.settingsError = NetworkError.offline
        let vm = makeViewModel(user)
        await vm.loadProfile()
        vm.trackingMode = .autoMono
        vm.monobankToken = "tok"

        await vm.save()

        XCTAssertEqual(vm.saveError, NetworkError.offline.localizedDescription)
    }

    func test_alreadyConnected_saveWithoutNewToken_hasNothingToSend() async {
        let user = MockUserRepository()
        user.mode = .autoMono
        let vm = makeViewModel(user)
        await vm.loadProfile()

        XCTAssertTrue(vm.isMonobankConnected)
        XCTAssertFalse(vm.hasChanges, "used to resend AUTO without a token -> 400")
        await vm.save()
        XCTAssertTrue(user.settingsUpdates.isEmpty)
    }

    func test_disconnect_switchesToManual() async {
        let user = MockUserRepository()
        user.mode = .autoMono
        let vm = makeViewModel(user)
        await vm.loadProfile()
        vm.trackingMode = .manual

        await vm.save()

        XCTAssertEqual(user.settingsUpdates, [.manual])
        XCTAssertEqual(user.sentTokens, [nil])
        XCTAssertFalse(vm.isMonobankConnected)
    }

    func test_profileFailsToLoad_blocksSave() async {
        let user = MockUserRepository()
        user.profileError = NetworkError.timeout
        let vm = makeViewModel(user)
        await vm.loadProfile()
        vm.trackingMode = .autoMono
        vm.monobankToken = "tok"

        await vm.save()

        XCTAssertEqual(vm.profileError, NetworkError.timeout.localizedDescription)
        XCTAssertTrue(user.settingsUpdates.isEmpty, "defaults must not overwrite the real settings")
    }

    func test_monobankErrorMapping_requiredToken() {
        let e = NetworkError.httpError(400, "Monobank token is required for AUTO mode")
        XCTAssertEqual(e.monobankUserMessage, "Please enter your Monobank token".localized)
    }
}

// MARK: - Teardown outside a task

/// SwiftUI releases view models outside any task; deinit must not crash there.
@MainActor
final class TeardownOutsideTaskTests: XCTestCase {
    func test_releasingSettingsViewModel_synchronously_doesNotCrash() {
        for _ in 0..<20 {
            _ = SettingsViewModel(logoutUseCase: LogoutUseCase(storage: MockStorageService()),
                                  userRepository: MockUserRepository())
        }
    }

    func test_releasingScreenViewModels_synchronously_doesNotCrash() {
        for _ in 0..<20 {
            _ = LoginViewModel()
            _ = RegisterViewModel()
            _ = DashboardViewModel()
            _ = BudgetViewModel()
            _ = TransactionListViewModel()
            _ = AddTransactionViewModel()
            _ = AdvisorViewModel()
            _ = PlanViewModel()
            _ = PurchaseCheckViewModel()
            _ = SettingsViewModel()
        }
    }
}

// MARK: - Face ID check when turning the lock on (run 5)

@MainActor
final class SettingsBiometricLockTests: XCTestCase {
    private var saved = false

    override func setUp() {
        super.setUp()
        saved = BiometricLockSettings.isEnabled          // the test host is the real app
        BiometricLockSettings.isEnabled = false
    }

    override func tearDown() {
        BiometricLockSettings.isEnabled = saved
        super.tearDown()
    }

    private final class Counter { var value = 0 }

    private func makeViewModel(passes: Bool, prompts: Counter = Counter()) -> SettingsViewModel {
        let user = MockUserRepository()
        return SettingsViewModel(
            logoutUseCase: LogoutUseCase(storage: MockStorageService()),
            userRepository: user,
            reminders: CashReminderService(scheduler: FakeNotificationScheduler(), userRepository: user),
            authenticateBiometrics: { _ in prompts.value += 1; return passes }
        )
    }

    func test_turningOn_withPassedCheck_enablesAndPersists() async {
        let vm = makeViewModel(passes: true)
        await vm.setBiometricLock(true)
        XCTAssertTrue(vm.biometricLockEnabled)
        XCTAssertTrue(BiometricLockSettings.isEnabled)
        XCTAssertNil(vm.biometricError)
    }

    func test_turningOn_withFailedCheck_staysOffAndExplains() async {
        let vm = makeViewModel(passes: false)
        await vm.setBiometricLock(true)
        XCTAssertFalse(vm.biometricLockEnabled)
        XCTAssertFalse(BiometricLockSettings.isEnabled)
        XCTAssertNotNil(vm.biometricError)
    }

    func test_turningOff_doesNotPrompt() async {
        let prompts = Counter()
        let vm = makeViewModel(passes: true, prompts: prompts)
        await vm.setBiometricLock(true)
        await vm.setBiometricLock(false)
        XCTAssertEqual(prompts.value, 1, "only switching on asks for Face ID")
        XCTAssertFalse(BiometricLockSettings.isEnabled)
    }
}

// MARK: - Advisor tone in Settings (run 7)

@MainActor
final class SettingsAdvisorToneTests: XCTestCase {
    private func makeViewModel(_ user: MockUserRepository) -> SettingsViewModel {
        SettingsViewModel(logoutUseCase: LogoutUseCase(storage: MockStorageService()),
                          userRepository: user,
                          reminders: CashReminderService(scheduler: FakeNotificationScheduler(), userRepository: user))
    }

    func test_load_showsTheToneStoredOnTheServer() async {
        let user = MockUserRepository()
        user.advisorTone = .buddy
        let vm = makeViewModel(user)
        await vm.loadProfile()
        XCTAssertEqual(vm.advisorTone, .buddy)
    }

    func test_changingTone_savesOnlyThatAndKeepsIt() async {
        let user = MockUserRepository()
        let vm = makeViewModel(user)
        await vm.loadProfile()
        await vm.setAdvisorTone(.buddy)
        XCTAssertEqual(user.toneUpdates, [.buddy])
        XCTAssertEqual(vm.advisorTone, .buddy)
        XCTAssertTrue(user.settingsUpdates.isEmpty, "tracking mode is not re-sent")
        XCTAssertNil(vm.toneError)
    }

    func test_failedSave_putsTheOldToneBack_andExplains() async {
        let user = MockUserRepository()
        user.toneUpdateError = NetworkError.offline
        let vm = makeViewModel(user)
        await vm.loadProfile()
        await vm.setAdvisorTone(.buddy)
        XCTAssertEqual(vm.advisorTone, .accountant)
        XCTAssertNotNil(vm.toneError)
    }

    func test_beforeTheProfileLoads_nothingIsSaved() async {
        let user = MockUserRepository()
        let vm = makeViewModel(user)
        await vm.setAdvisorTone(.buddy)
        XCTAssertTrue(user.toneUpdates.isEmpty, "could overwrite a tone we have not seen yet")
    }

    func test_toneDecodes_unknownOrMissingMeansAccountant() throws {
        func profile(_ tone: String) throws -> UserSettingsResponse {
            try JSONDecoder().decode(UserSettingsResponse.self, from: Data(#"{"id":1,"email":"a@b.c","tracking_mode":"MANUAL","created_at":"2026-10-24T20:38:12Z"\#(tone)}"#.utf8))
        }
        XCTAssertEqual(try profile(#","advisor_tone":"BUDDY""#).advisorTone, "BUDDY")
        XCTAssertNil(try profile("").advisorTone)
        XCTAssertEqual(AdvisorTone(rawValue: "SOMETHING") ?? .accountant, .accountant)
    }
}

// MARK: - Purchase check: language and server comment (run 7)

private final class CapturingAdvisorEndpoint: AdvisorEndpointProtocol {
    var languages: [String] = []
    var responseJSON = #"{"verdict":"OK","amount":180,"currency":"UAH","remaining_month_before":24447,"remaining_month_after":24267,"safe_to_spend_daily_before":3492.43,"safe_to_spend_daily_after":3466.71,"days_left":7,"comment":"  Та бери, 180 ₴ — це навіть не боляче.  "}"#

    func validatePurchase(amount: Decimal, language: String) async throws -> ValidatePurchaseResponse {
        languages.append(language)
        return try JSONDecoder().decode(ValidatePurchaseResponse.self, from: Data(responseJSON.utf8))
    }
    func getAdvice(question: String) async throws -> GeneralAdviceResponse { throw NetworkError.unknown }
    func planChat(message: String) async throws -> PlanChatResponseDTO { throw NetworkError.unknown }
    func getPlan() async throws -> PlanDTO { throw NetworkError.unknown }
    func addObligation(name: String, amount: Decimal) async throws -> PlanDTO { throw NetworkError.unknown }
    func deleteObligation(id: Int) async throws {}
    func addGoal(name: String, targetAmount: Decimal, deadline: String?) async throws -> PlanDTO { throw NetworkError.unknown }
    func contributeToGoal(id: Int, amount: Decimal) async throws -> PlanDTO { throw NetworkError.unknown }
    func deleteGoal(id: Int) async throws {}
}

@MainActor
final class PurchaseCommentTests: XCTestCase {
    func test_sendsTheAppLanguage_andKeepsTheServerComment() async throws {
        let endpoint = CapturingAdvisorEndpoint()
        let check = try await AIAdvisorService(endpoint: endpoint).validatePurchase(amount: 180)
        XCTAssertEqual(endpoint.languages, [DeviceTokenEndpoint.appLanguage])
        XCTAssertTrue(["uk", "en"].contains(endpoint.languages.first ?? ""))
        XCTAssertEqual(check.comment, "Та бери, 180 ₴ — це навіть не боляче.")
        XCTAssertEqual(check.verdict, .ok)
        XCTAssertEqual(check.remainingMonthAfter.amount, 24267)
    }

    func test_olderServerWithoutComment_leavesItEmpty() async throws {
        let endpoint = CapturingAdvisorEndpoint()
        endpoint.responseJSON = #"{"verdict":"NOT_RECOMMENDED","amount":30000,"currency":"UAH","remaining_month_before":24447,"remaining_month_after":0,"safe_to_spend_daily_before":3492.43,"safe_to_spend_daily_after":0,"days_left":7}"#
        let check = try await AIAdvisorService(endpoint: endpoint).validatePurchase(amount: 30000)
        XCTAssertEqual(check.comment, "", "the view then falls back to its own sentence")
        XCTAssertEqual(check.verdict, .notRecommended)
    }
}

// MARK: - Subcategory (run 7)

@MainActor
final class SubcategoryTests: XCTestCase {
    func test_title_isNote_thenSubcategory_thenGroup() {
        XCTAssertEqual(MockData.transaction(category: .needs, description: nil, subcategory: "groceries").displayTitle,
                       Category.groceries.localizedName)
        XCTAssertEqual(MockData.transaction(category: .needs, description: "Сільпо", subcategory: "groceries").displayTitle,
                       "Сільпо")
        XCTAssertEqual(MockData.transaction(category: .needs, description: nil, subcategory: nil).displayTitle,
                       BudgetCategory.needs.displayName, "old rows look as before")
        XCTAssertEqual(MockData.transaction(category: .needs, description: "", subcategory: "  ").displayTitle,
                       BudgetCategory.needs.displayName)
        XCTAssertEqual(MockData.transaction(category: .wants, description: nil, subcategory: "pets").displayTitle,
                       "pets", "a label the app does not know is shown as it is")
    }

    func test_everyFormCategory_hasAStableEnglishKey() {
        XCTAssertEqual(Category.systemCategories.map(\.key),
                       ["groceries", "housing", "food", "transport", "utilities", "entertainment", "dining", "savings"])
        XCTAssertTrue(Category.systemCategories.allSatisfy { $0.key.count <= 40 })
        XCTAssertEqual(Category.forSubcategory("Transport"), .transport)
    }

    func test_dtoReadsSubcategory_andRequestSendsIt() throws {
        let dto = MockData.transactionDTO(category: "NEEDS", description: nil, subcategory: "transport",
                                          transactionDate: "2026-10-25")
        XCTAssertEqual(dto.toDomain()?.subcategory, "transport")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(
            with: JSONEncoder().encode(CreateTransactionRequest.from(transaction: dto.toDomain()!))) as? [String: Any])
        XCTAssertEqual(json["subcategory"] as? String, "transport")
    }

    func test_addForm_sendsThePickedCategoryAsSubcategory() async {
        let repo = MockTransactionRepository()
        let vm = AddTransactionViewModel(transactionRepository: repo, notifications: NotificationCenter())
        vm.selectedCategory = .transport
        vm.amount = "66"
        await vm.saveTransaction()
        XCTAssertEqual(repo.createdSubcategories, ["transport"])
        XCTAssertEqual(repo.createdKeysAndNotes.first?.note ?? nil, nil, "no category name in the note")
    }
}

// MARK: - Edit monthly income (run 9)

@MainActor
final class EditIncomeTests: XCTestCase {
    private func makeViewModel(_ repo: MockBudgetRepository, _ center: NotificationCenter = NotificationCenter()) -> BudgetViewModel {
        BudgetViewModel(budgetRepository: repo,
                        fetchTransactionsUseCase: FetchTransactionsUseCase(transactionRepository: MockTransactionRepository()),
                        notifications: center)
    }

    private func repoWithBudget(_ income: Decimal = 17000) -> MockBudgetRepository {
        let repo = MockBudgetRepository()
        repo.budgetToReturn = Budget(id: "9", monthlyIncome: Money(amount: income, currency: "UAH"),
                                     allocatedNeeds: Money(amount: income / 2, currency: "UAH"),
                                     allocatedWants: Money(amount: income * Decimal(string: "0.3")!, currency: "UAH"),
                                     allocatedSavings: Money(amount: income * Decimal(string: "0.2")!, currency: "UAH"),
                                     periodStartDate: Date(), periodEndDate: Date())
        return repo
    }

    func test_sheetStartsWithTheCurrentIncome_andSaveIsOffUntilItChanges() async {
        let vm = makeViewModel(repoWithBudget())
        await vm.load()
        vm.beginIncomeEdit()
        XCTAssertEqual(Money.parseUserAmount(vm.incomeEditText), 17000)
        XCTAssertFalse(vm.canSaveIncome, "unchanged")
        for bad in ["0", "-5", "12,345", "abc", "", "100000000"] {
            vm.incomeEditText = bad
            XCTAssertFalse(vm.canSaveIncome, bad)
        }
        vm.incomeEditText = "20000,50"
        XCTAssertTrue(vm.canSaveIncome)
    }

    func test_save_patchesTheBudget_showsTheNewSplit_andTellsOtherScreens() async {
        let repo = repoWithBudget()
        let center = NotificationCenter()
        let vm = makeViewModel(repo, center)
        await vm.load()
        let posted = expectation(forNotification: .budgetDidChange, object: nil, notificationCenter: center)

        vm.incomeEditText = "20000"
        let closed = await vm.saveIncome()

        await fulfillment(of: [posted], timeout: 1)
        XCTAssertTrue(closed)
        XCTAssertEqual(repo.incomeUpdates.map(\.id), ["9"])
        XCTAssertEqual(repo.incomeUpdates.map(\.amount), [20000])
        XCTAssertEqual(vm.budget?.monthlyIncome.amount, 20000)
        XCTAssertEqual(vm.budget?.allocatedNeeds.amount, 10000)
        XCTAssertNil(vm.incomeEditError)
    }

    func test_422_isShownUnderTheField_inPlainWords_andTheIncomeStays() async {
        let repo = repoWithBudget()
        repo.updateIncomeError = NetworkError.httpError(422, "Input should be less than or equal to 99999999.99")
        let vm = makeViewModel(repo)
        await vm.load()

        vm.incomeEditText = "99999999"
        let closed = await vm.saveIncome()

        XCTAssertFalse(closed, "the sheet stays open")
        XCTAssertEqual(vm.incomeEditError, "Income is too large".localized)
        XCTAssertEqual(vm.budget?.monthlyIncome.amount, 17000, "rolled back to the stored income")
        XCTAssertEqual(vm.incomeEditText, "99999999", "the typed value is kept to fix it")
        XCTAssertEqual(BudgetViewModel.incomeValidationMessage("Input should be greater than 0"),
                       "Income must be greater than zero".localized)
    }

    func test_networkFailure_keepsTheOldIncome_andSaysWhy() async {
        let repo = repoWithBudget()
        repo.updateIncomeError = NetworkError.offline
        let center = NotificationCenter()
        let vm = makeViewModel(repo, center)
        await vm.load()
        var posts = 0
        let token = center.addObserver(forName: .budgetDidChange, object: nil, queue: nil) { _ in posts += 1 }
        defer { center.removeObserver(token) }

        vm.incomeEditText = "18000"
        _ = await vm.saveIncome()

        XCTAssertEqual(vm.budget?.monthlyIncome.amount, 17000)
        XCTAssertEqual(vm.incomeEditError, NetworkError.offline.errorDescription)
        XCTAssertEqual(posts, 0, "nothing changed, nothing to reload")
    }
}

// MARK: - Advisor chips and chat changes (run 9)

@MainActor
final class ChatPromptTests: XCTestCase {
    func test_eachChip_putsTextInTheField_withTheCursorWhereTheAmountGoes_withoutSending() async {
        let useCase = MockGetAIAdviceUseCase()
        let vm = AdvisorViewModel(useCase: useCase, notifications: NotificationCenter())
        XCTAssertTrue(vm.isEmptyChat)
        XCTAssertEqual(ChatPrompt.all.map(\.id), ["income", "bill", "goal", "cash", "buy"])

        for prompt in ChatPrompt.all {
            let cursor = vm.usePrompt(prompt)
            XCTAssertEqual(vm.inputText, prompt.text)
            XCTAssertFalse(vm.inputText.contains("%@"))
            XCTAssertEqual(vm.inputText.distance(from: vm.inputText.startIndex, to: cursor), prompt.cursorOffset)
        }
        XCTAssertEqual(useCase.callCount, 0, "chips never send")
        XCTAssertEqual(vm.messages.count, 1)
    }

    func test_everyChip_endsWhereTheAmountGoes() {
        // The multi-line field ignores a cursor set inside the text, so each template ends at the
        // amount slot and focusing the field (cursor at the end) puts the cursor there.
        for prompt in ChatPrompt.all {
            XCTAssertEqual(prompt.cursorOffset, prompt.text.count, prompt.id)
            XCTAssertTrue(prompt.text.hasSuffix(" "), "room to type the amount: \(prompt.id)")
        }
        let p = ChatPrompt(id: "x", label: "", template: "Чи можу купити щось за %@ грн?")
        XCTAssertEqual(String(p.text.prefix(p.cursorOffset)), "Чи можу купити щось за ", "marker in the middle still works")
    }

    func test_chatThatChangedTheBudget_tellsTheOtherScreens() async {
        let useCase = MockGetAIAdviceUseCase()
        useCase.changedData = true
        let center = NotificationCenter()
        let vm = AdvisorViewModel(useCase: useCase, notifications: center)
        let posted = expectation(forNotification: .budgetDidChange, object: nil, notificationCenter: center)
        vm.inputText = "змінити бюджет на 17000"
        await vm.sendMessage()
        await fulfillment(of: [posted], timeout: 1)
        XCTAssertFalse(vm.isEmptyChat)
    }

    func test_plainAnswer_doesNotReloadOtherScreens() async {
        let center = NotificationCenter()
        let vm = AdvisorViewModel(useCase: MockGetAIAdviceUseCase(), notifications: center)
        var posts = 0
        let token = center.addObserver(forName: .budgetDidChange, object: nil, queue: nil) { _ in posts += 1 }
        defer { center.removeObserver(token) }
        vm.inputText = "Чи можу купити каву?"
        await vm.sendMessage()
        XCTAssertEqual(posts, 0)
    }

    func test_chatResponse_appliedListDecodes() throws {
        let json = #"{"reply":"ok","applied":[{"type":"set_income","amount":17000.0}],"plan":{"currency":"UAH","period_start":"2026-10-01","period_end":"2026-10-31","days_left":6,"income":17000,"obligations":[],"obligations_total":0,"goals":[],"goals_monthly_total":0,"remaining_pool":16000,"daily_allowance":2666.67,"status":"ON_TRACK"}}"#
        let dto = try JSONDecoder().decode(PlanChatResponseDTO.self, from: Data(json.utf8))
        XCTAssertEqual(dto.applied?.map(\.type), ["set_income"])
    }
}

// MARK: - Spending is counted by size; category screen (run 10)

@MainActor
final class CategorySpendingTests: XCTestCase {
    private func tx(_ id: String, _ amount: Decimal, _ category: BudgetCategory = .needs,
                    type: TransactionType = .expense) -> Transaction {
        MockData.transaction(id: id, type: type, amount: amount, category: category, description: nil)
    }

    func test_bankExpensesAreNegative_butSpendingIsPositive() async {
        let txs = [tx("bank", -22073.82), tx("manual", 100), tx("income", 5000, type: .income), tx("other", -50, .wants)]
        XCTAssertEqual(txs.spent(in: .needs), Decimal(string: "22173.82"))
        XCTAssertEqual(txs.spent(in: .wants), 50)

        let repo = MockTransactionRepository()
        repo.transactionsToReturn = txs
        let budgetRepo = MockBudgetRepository()
        budgetRepo.budgetToReturn = Budget(id: "9", monthlyIncome: Money(amount: 10000, currency: "UAH"),
                                           allocatedNeeds: Money(amount: 5000, currency: "UAH"),
                                           allocatedWants: Money(amount: 3000, currency: "UAH"),
                                           allocatedSavings: Money(amount: 2000, currency: "UAH"),
                                           periodStartDate: Date(), periodEndDate: Date())
        let vm = BudgetViewModel(budgetRepository: budgetRepo,
                                 fetchTransactionsUseCase: FetchTransactionsUseCase(transactionRepository: repo),
                                 notifications: NotificationCenter())
        await vm.load()
        XCTAssertEqual(vm.needsSpent.amount, Decimal(string: "22173.82"), "was −21 973,82")
        XCTAssertGreaterThan(vm.needsSpent.amount, 0)
    }

    func test_share_isNeverNegative() {
        XCTAssertEqual(Transaction.spentShare(spent: -100, of: 1000), 0)
        XCTAssertEqual(Transaction.spentShare(spent: 100, of: 0), 0)
        XCTAssertEqual(Transaction.spentShare(spent: 2500, of: 1000), 2.5, accuracy: 0.0001)
    }

    func test_negativeBankAmount_isShownAsAnExpense_withOneMinus() {
        let bank = tx("b", -120)
        XCTAssertEqual(bank.signedDisplayAmount, "−" + Money(amount: 120, currency: "UAH").formatted)
        XCTAssertFalse(bank.signedDisplayAmount.contains("-"), "no '−-120'")
        XCTAssertEqual(tx("i", 5000, type: .income).signedDisplayAmount.first, "+")
    }

    func test_editingABankExpense_keepsItNegative() {
        XCTAssertEqual(tx("b", -1500).amountKeepingSign(size: 1600).amount, -1600)
        XCTAssertEqual(tx("m", 99).amountKeepingSign(size: 100).amount, 100)
        XCTAssertEqual(tx("b", -1500).spentAmount, 1500, "the form shows the size")
    }

    func test_categoryURL_hasTheGroupAndTheMonth() {
        var kyiv = Calendar(identifier: .gregorian)
        kyiv.timeZone = TimeZone(identifier: "Europe/Kyiv")!
        let first = kyiv.date(from: DateComponents(year: 2026, month: 10, day: 1))!
        let last = kyiv.date(from: DateComponents(year: 2026, month: 10, day: 31))!
        XCTAssertEqual(TransactionEndpoint.listPath(page: 1, pageSize: 50, startDate: first, endDate: last,
                                                    category: .wants, calendar: kyiv),
                       "/transactions/?page=1&per_page=50&start_date=2026-10-01&end_date=2026-10-31&category=WANTS")
    }

    func test_screen_asksForItsCategory_inKyivsMonth() async {
        // 00:30 on 1 November in Tokyo is still 31 October in Kyiv: the API's month is October.
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let now = tokyo.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 0, minute: 30))!
        let repo = MockTransactionRepository()
        let vm = CategoryTransactionsViewModel(category: .savings, transactionRepository: repo,
                                               notifications: NotificationCenter(), now: { now }, calendar: tokyo)
        await vm.load()
        XCTAssertEqual(repo.lastFetchCategory, .savings)
        XCTAssertEqual(repo.lastFetchPage, 1)
        XCTAssertEqual(repo.lastFetchPageSize, CategoryTransactionsViewModel.pageSize)
        let start = tokyo.dateComponents([.month, .day], from: repo.lastFetchStartDate!)
        let end = tokyo.dateComponents([.month, .day], from: repo.lastFetchEndDate!)
        XCTAssertEqual([start.month, start.day, end.month, end.day], [10, 1, 10, 31])
    }

    func test_emptyCategory_showsTheEmptyState_notAnError() async {
        let vm = CategoryTransactionsViewModel(category: .wants, transactionRepository: MockTransactionRepository(),
                                               notifications: NotificationCenter())
        XCTAssertFalse(vm.isEmpty, "not before the first load")
        await vm.load()
        XCTAssertTrue(vm.isEmpty)
        XCTAssertNil(vm.loadError)
    }

    func test_loadFailure_isAnError_notEmpty() async {
        let repo = MockTransactionRepository()
        repo.errorToThrow = NetworkError.offline
        let vm = CategoryTransactionsViewModel(category: .wants, transactionRepository: repo, notifications: NotificationCenter())
        await vm.load()
        XCTAssertFalse(vm.isEmpty)
        XCTAssertEqual(vm.loadError, NetworkError.offline.errorDescription)
    }

    func test_pages_loadAtTheLastRow() async {
        let repo = MockTransactionRepository()
        repo.pages = [(0..<50).map { tx("a\($0)", 10) }, [tx("b0", 10)]]
        let vm = CategoryTransactionsViewModel(category: .needs, transactionRepository: repo, notifications: NotificationCenter())
        await vm.load()
        XCTAssertTrue(vm.hasMore)
        await vm.loadMoreIfNeeded(current: vm.transactions[10])     // not the last row: nothing
        await vm.loadMoreIfNeeded(current: vm.transactions.last!)
        XCTAssertEqual(vm.transactions.count, 51)
        XCTAssertFalse(vm.hasMore)
        XCTAssertEqual(repo.fetchedPages, [1, 2])
    }

    func test_edit_updatesTheRow_andTellsBudgetAndDashboard() async {
        let repo = MockTransactionRepository()
        repo.transactionsToReturn = [tx("1", -120), tx("2", 30)]
        let center = NotificationCenter()
        let vm = CategoryTransactionsViewModel(category: .needs, transactionRepository: repo, notifications: center)
        await vm.load()
        let posted = expectation(forNotification: .transactionsDidChange, object: nil, notificationCenter: center)

        var moved = vm.transactions[0]
        moved.category = .wants
        let error = await vm.update(moved)

        await fulfillment(of: [posted], timeout: 1)
        XCTAssertNil(error)
        XCTAssertEqual(vm.transactions.map(\.id), ["2"], "moved to another group: leaves this list")
    }
}

// MARK: - Edit category limits (run 11)

@MainActor
final class EditLimitsTests: XCTestCase {
    private func makeViewModel(_ repo: MockBudgetRepository, _ center: NotificationCenter = NotificationCenter()) -> BudgetViewModel {
        BudgetViewModel(budgetRepository: repo,
                        fetchTransactionsUseCase: FetchTransactionsUseCase(transactionRepository: MockTransactionRepository()),
                        notifications: center)
    }

    private func repo17000() -> MockBudgetRepository {
        let repo = MockBudgetRepository()
        repo.budgetToReturn = Budget(id: "9", monthlyIncome: Money(amount: 17000, currency: "UAH"),
                                     allocatedNeeds: Money(amount: 8500, currency: "UAH"),
                                     allocatedWants: Money(amount: 5100, currency: "UAH"),
                                     allocatedSavings: Money(amount: 3400, currency: "UAH"),
                                     periodStartDate: Date(), periodEndDate: Date())
        return repo
    }

    private func set(_ vm: BudgetViewModel, _ n: String, _ w: String, _ s: String) {
        vm.needsLimitText = n; vm.wantsLimitText = w; vm.savingsLimitText = s
    }

    func test_sheetStartsWithTheStoredLimits_andSaveIsOffUntilSomethingChanges() async {
        let vm = makeViewModel(repo17000())
        await vm.load()
        vm.beginLimitsEdit()
        XCTAssertEqual(vm.parsedLimits?.needs, 8500)
        XCTAssertEqual(vm.limitsBalance, .balanced)
        XCTAssertFalse(vm.canSaveLimits, "unchanged")
    }

    func test_sumNotEqualToIncome_saysHowMuch_andBlocksSave() async {
        let vm = makeViewModel(repo17000())
        await vm.load()
        set(vm, "9000", "5100", "3400")
        XCTAssertEqual(vm.limitsBalance, .over(500))
        XCTAssertFalse(vm.canSaveLimits)
        set(vm, "7500", "5100", "3400")
        XCTAssertEqual(vm.limitsBalance, .leftToAllocate(1000))
        XCTAssertFalse(vm.canSaveLimits)
        set(vm, "8999,5", "5100", "2900")     // 0,50 short: within the 1 ₴ slack
        XCTAssertEqual(vm.limitsBalance, .balanced)
        XCTAssertTrue(vm.canSaveLimits)
        for bad in [("-1", "5101", "11900"), ("8500,123", "5100", "3399,877"), ("", "8500", "8500"), ("abc", "0", "0")] {
            set(vm, bad.0, bad.1, bad.2)
            XCTAssertEqual(vm.limitsBalance, .invalid, "\(bad)")
            XCTAssertFalse(vm.canSaveLimits)
        }
        set(vm, "17000", "0", "0,00")          // a zero limit is allowed
        XCTAssertEqual(vm.limitsBalance, .balanced)
    }

    func test_save_sendsAllThree_updatesTheCards_andTellsOtherScreens() async {
        let repo = repo17000()
        let center = NotificationCenter()
        let vm = makeViewModel(repo, center)
        await vm.load()
        let posted = expectation(forNotification: .budgetDidChange, object: nil, notificationCenter: center)
        set(vm, "10000", "4000", "3000")
        let closed = await vm.saveLimits()
        await fulfillment(of: [posted], timeout: 1)
        XCTAssertTrue(closed)
        XCTAssertEqual(repo.allocationUpdates.count, 1)
        XCTAssertEqual(repo.allocationUpdates.first?.id, "9")
        XCTAssertEqual(repo.allocationUpdates.first.map { [$0.needs, $0.wants, $0.savings] }, [10000, 4000, 3000])
        XCTAssertEqual(vm.allocated(.needs)?.amount, 10000)
        XCTAssertEqual(vm.allocated(.wants)?.amount, 4000)
    }

    func test_422_isShownInPlainWords_andTheStoredLimitsStay() async {
        let repo = repo17000()
        repo.updateAllocationsError = NetworkError.httpError(422, "Allocated amounts must sum to monthly income. Expected: 17000.00, Got: 17500")
        let vm = makeViewModel(repo)
        await vm.load()
        set(vm, "10000", "4000", "3000")
        let closed = await vm.saveLimits()
        XCTAssertFalse(closed)
        XCTAssertEqual(vm.limitsError, "The limits must add up to the monthly income.".localized)
        XCTAssertEqual(vm.allocated(.needs)?.amount, 8500)
        XCTAssertEqual(BudgetViewModel.limitsValidationMessage("Input should be greater than or equal to 0"),
                       "A limit can't be negative.".localized)
        XCTAssertEqual(BudgetViewModel.limitsValidationMessage("Decimal input should have no more than 2 decimal places"),
                       "Use at most 2 decimals.".localized)
    }

    func test_networkFailure_keepsTheStoredLimits_andTheTypedValues() async {
        let repo = repo17000()
        repo.updateAllocationsError = NetworkError.offline
        let center = NotificationCenter()
        let vm = makeViewModel(repo, center)
        await vm.load()
        var posts = 0
        let token = center.addObserver(forName: .budgetDidChange, object: nil, queue: nil) { _ in posts += 1 }
        defer { center.removeObserver(token) }
        set(vm, "10000", "4000", "3000")
        _ = await vm.saveLimits()
        XCTAssertEqual(vm.allocated(.needs)?.amount, 8500, "rolled back")
        XCTAssertEqual(vm.needsLimitText, "10000", "typed value kept to retry")
        XCTAssertEqual(vm.limitsError, NetworkError.offline.errorDescription)
        XCTAssertEqual(posts, 0)
    }

    func test_reset_gives50_30_20_ofTheIncome_toTheCent() async {
        let repo = MockBudgetRepository()
        repo.budgetToReturn = Budget(id: "9", monthlyIncome: Money(amount: Decimal(string: "12345.67")!, currency: "UAH"),
                                     allocatedNeeds: Money(amount: 12345, currency: "UAH"),
                                     allocatedWants: Money(amount: Decimal(string: "0.67")!, currency: "UAH"),
                                     allocatedSavings: Money(amount: 0, currency: "UAH"),
                                     periodStartDate: Date(), periodEndDate: Date())
        let vm = makeViewModel(repo)
        await vm.load()
        vm.resetLimitsToStandard()
        let l = vm.parsedLimits!
        XCTAssertEqual(l.wants, Decimal(string: "3703.70"))
        XCTAssertEqual(l.savings, Decimal(string: "2469.13"))
        XCTAssertEqual(l.needs + l.wants + l.savings, Decimal(string: "12345.67"), "exact, no lost cent")
        XCTAssertEqual(vm.limitsBalance, .balanced)
        XCTAssertTrue(vm.canSaveLimits)
    }

    func test_reset_forAnIncomeWhereRoundingEachPartLosesACent_stillSumsExactly() async {
        // 100.05 catches a wrong rounding of needs.
        let repo = MockBudgetRepository()
        repo.budgetToReturn = Budget(id: "9", monthlyIncome: Money(amount: Decimal(string: "100.05")!, currency: "UAH"),
                                     allocatedNeeds: Money(amount: 100, currency: "UAH"),
                                     allocatedWants: Money(amount: Decimal(string: "0.05")!, currency: "UAH"),
                                     allocatedSavings: Money(amount: 0, currency: "UAH"),
                                     periodStartDate: Date(), periodEndDate: Date())
        let vm = makeViewModel(repo)
        await vm.load()
        vm.resetLimitsToStandard()
        guard let l = vm.parsedLimits else { return XCTFail("limits should parse") }
        XCTAssertEqual(l.needs + l.wants + l.savings, Decimal(string: "100.05"), "exact, no extra cent")
        XCTAssertEqual(vm.limitsBalance, .balanced)
    }
}

@MainActor
final class IncomeSplitNoteTests: XCTestCase {
    private func vm(_ n: Decimal, _ w: Decimal, _ s: Decimal) async -> BudgetViewModel {
        let repo = MockBudgetRepository()
        repo.budgetToReturn = Budget(id: "9", monthlyIncome: Money(amount: n + w + s, currency: "UAH"),
                                     allocatedNeeds: Money(amount: n, currency: "UAH"),
                                     allocatedWants: Money(amount: w, currency: "UAH"),
                                     allocatedSavings: Money(amount: s, currency: "UAH"),
                                     periodStartDate: Date(), periodEndDate: Date())
        let model = BudgetViewModel(budgetRepository: repo,
                                    fetchTransactionsUseCase: FetchTransactionsUseCase(transactionRepository: MockTransactionRepository()),
                                    notifications: NotificationCenter())
        await model.load()
        return model
    }

    func test_standardSplit_saysItIsRecalculated() async {
        let model = await vm(8500, 5100, 3400)
        XCTAssertTrue(model.hasStandardSplit)
        XCTAssertEqual(model.incomeSplitNote, "The 50/30/20 split is recalculated automatically.".localized)
    }

    func test_customSplit_saysTheSharesStay() async {
        let model = await vm(10000, 3000, 4000)
        XCTAssertFalse(model.hasStandardSplit)
        XCTAssertEqual(model.incomeSplitNote, "Your limits keep their current shares of the income.".localized)
    }
}
