//
//  CashReminderServiceTests.swift
//  Pet-IOS-ProjectTests
//
//  The daily cash reminder: scheduling rules (CashReminderService) and the Settings toggle
//  flow (save only the flag, roll back on failure, initial value from the server).
//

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
    func add(_ request: UNNotificationRequest) async throws { pending[request.identifier] = request }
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

// MARK: - Regression: teardown outside a task (how SwiftUI releases view models)

/// SwiftUI destroys @StateObject view models synchronously, outside any Swift task. With
/// SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor every class got an *isolated* deinit, and a nested
/// one (SettingsViewModel -> LogoutUseCase) aborted in swift_task_deinitOnExecutor
/// ("pointer being freed was not allocated") — e.g. on automatic sign-out.
/// These tests are deliberately synchronous to reproduce that context.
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
