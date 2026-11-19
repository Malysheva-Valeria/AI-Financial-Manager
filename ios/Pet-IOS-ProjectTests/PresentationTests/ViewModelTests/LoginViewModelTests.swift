import XCTest
import LocalAuthentication
@testable import Pet_IOS_Project

// MARK: - Mock AuthService

final class MockAuthService: AuthServiceProtocol {
    var loginResponse = TokenResponse(accessToken: "access-token", refreshToken: "refresh-token", tokenType: "bearer")
    var errorToThrow: Error?
    var capturedEmail: String?
    var capturedPassword: String?

    func login(email: String, password: String) async throws -> TokenResponse {
        capturedEmail = email
        capturedPassword = password
        if let errorToThrow { throw errorToThrow }
        return loginResponse
    }

    func register(email: String, password: String) async throws -> TokenResponse {
        if let errorToThrow { throw errorToThrow }
        return loginResponse
    }

    func refresh(refreshToken: String) async throws -> TokenResponse {
        if let errorToThrow { throw errorToThrow }
        return loginResponse
    }
}

// MARK: - Mock StorageService

final class MockStorageService: StorageServiceProtocol {
    var savedToken: String?
    var savedRefreshToken: String?

    func saveToken(_ token: String) { savedToken = token }
    func loadToken() -> String? { savedToken }
    func deleteToken() { savedToken = nil }

    func saveRefreshToken(_ token: String) { savedRefreshToken = token }
    func loadRefreshToken() -> String? { savedRefreshToken }
    func deleteRefreshToken() { savedRefreshToken = nil }
}

/// Stands in for LAContext: records the policies asked for, never shows a prompt.
final class FakeDeviceOwnerAuth: DeviceOwnerAuthenticating {
    var policies: [LAPolicy] = []
    var canEvaluate = true
    var evaluateError: Error?

    func canEvaluatePolicy(_ policy: LAPolicy, error: NSErrorPointer) -> Bool {
        policies.append(policy)
        return canEvaluate
    }

    func evaluatePolicy(_ policy: LAPolicy, localizedReason: String) async throws -> Bool {
        policies.append(policy)
        if let evaluateError { throw evaluateError }
        return true
    }
}

// MARK: - Tests

@MainActor
final class LoginViewModelTests: XCTestCase {

    private func makeViewModel(authService: MockAuthService = MockAuthService(), storage: MockStorageService = MockStorageService()) -> LoginViewModel {
        LoginViewModel(authService: authService, storage: storage)
    }

    // async on purpose: releasing a @MainActor view model at the end of a *synchronous* test
    // (no current task) aborts in swift_task_deinitOnExecutor (TaskLocal scope free).
    func test_isFormValid_requiresAtSignAndSixCharacterPassword() async {
        let vm = makeViewModel()

        vm.email = "not-an-email"
        vm.password = "123456"
        XCTAssertFalse(vm.isFormValid)

        vm.email = "user@example.com"
        vm.password = "12345"
        XCTAssertFalse(vm.isFormValid)

        vm.email = "user@example.com"
        vm.password = "123456"
        XCTAssertTrue(vm.isFormValid)
    }

    func test_login_invalidForm_setsErrorWithoutCallingService() async {
        let authService = MockAuthService()
        let vm = makeViewModel(authService: authService)
        vm.email = ""
        vm.password = ""

        await vm.login()

        XCTAssertNotNil(vm.errorMessage)
        XCTAssertNil(authService.capturedEmail)
        XCTAssertFalse(vm.isLoggedIn)
    }

    func test_login_success_setsIsLoggedInAndSavesTokens() async {
        let authService = MockAuthService()
        authService.loginResponse = TokenResponse(accessToken: "abc123", refreshToken: "refresh456", tokenType: "bearer")
        let storage = MockStorageService()
        let vm = makeViewModel(authService: authService, storage: storage)
        vm.email = "user@example.com"
        vm.password = "password1"

        await vm.login()

        XCTAssertTrue(vm.isLoggedIn)
        XCTAssertNil(vm.errorMessage)
        XCTAssertFalse(vm.isLoading)
        XCTAssertEqual(storage.savedToken, "abc123")
        XCTAssertEqual(storage.savedRefreshToken, "refresh456")
    }

    func test_login_forwardsTrimmedCredentialsToService() async {
        let authService = MockAuthService()
        let vm = makeViewModel(authService: authService)
        vm.email = " user@example.com \n"      // autofill adds whitespace
        vm.password = "password1"

        await vm.login()

        XCTAssertEqual(authService.capturedEmail, "user@example.com")
        XCTAssertEqual(authService.capturedPassword, "password1")
    }

    func test_login_missingRefreshToken_doesNotCrashOrSaveOne() async {
        let authService = MockAuthService()
        authService.loginResponse = TokenResponse(accessToken: "abc123", refreshToken: nil, tokenType: "bearer")
        let storage = MockStorageService()
        let vm = makeViewModel(authService: authService, storage: storage)
        vm.email = "user@example.com"
        vm.password = "password1"

        await vm.login()

        XCTAssertTrue(vm.isLoggedIn)
        XCTAssertEqual(storage.savedToken, "abc123")
        XCTAssertNil(storage.savedRefreshToken)
    }

    func test_login_unauthorized_setsErrorMessageAndDoesNotLogIn() async {
        let authService = MockAuthService()
        authService.errorToThrow = NetworkError.unauthorized
        let vm = makeViewModel(authService: authService)
        vm.email = "user@example.com"
        vm.password = "wrongpassword"

        await vm.login()

        XCTAssertFalse(vm.isLoggedIn)
        // On the login screen a 401 means wrong credentials, not an expired session.
        XCTAssertEqual(vm.errorMessage, "Invalid email or password".localized)
    }

    func test_login_unknownError_setsGenericErrorMessage() async {
        struct SomeOtherError: Error {}
        let authService = MockAuthService()
        authService.errorToThrow = SomeOtherError()
        let vm = makeViewModel(authService: authService)
        vm.email = "user@example.com"
        vm.password = "password1"

        await vm.login()

        XCTAssertEqual(vm.errorMessage, "Login failed. Please try again.".localized)
    }

    // async on purpose: releasing a @MainActor view model at the end of a *synchronous* test
    // (no current task) aborts in swift_task_deinitOnExecutor (TaskLocal scope free).
    func test_clearError_resetsErrorMessage() async {
        let vm = makeViewModel()
        vm.errorMessage = "Something went wrong"

        vm.clearError()

        XCTAssertNil(vm.errorMessage)
    }
}

// MARK: - Session expiry (refresh failed)

@MainActor
final class AppCoordinatorSessionTests: XCTestCase {

    func test_sessionExpired_whileSignedIn_logsOutWithNotice() async {
        var cleared = 0
        let coordinator = AppCoordinator(clearSession: { cleared += 1 })
        coordinator.state = .authenticated

        // Called directly: posting the global notification would also sign out the real app
        // that hosts the unit tests on the simulator.
        coordinator.handleSessionExpired()

        XCTAssertEqual(coordinator.state, .notAuthenticated)
        XCTAssertEqual(coordinator.sessionNotice, "Your session has expired. Please log in again.".localized)
        XCTAssertEqual(cleared, 1, "tokens and per-account state wiped exactly once")
    }

    func test_sessionExpired_onLoginScreen_isIgnored() async {
        let coordinator = AppCoordinator(clearSession: {})
        coordinator.state = .notAuthenticated

        coordinator.handleSessionExpired()

        XCTAssertNil(coordinator.sessionNotice)
    }

    func test_login_clearsNotice() async {
        let coordinator = AppCoordinator(clearSession: {})
        coordinator.sessionNotice = "x"
        coordinator.didLogin()
        XCTAssertNil(coordinator.sessionNotice)
    }

    // MARK: - Re-lock after background (run 4)

    func test_backAfterLongBackground_withLockOn_locks() {
        let coordinator = AppCoordinator(clearSession: {})
        coordinator.state = .authenticated
        let t0 = ContinuousClock.now
        coordinator.appDidEnterBackground(now: t0)
        coordinator.appDidBecomeActive(now: t0.advanced(by: AppCoordinator.relockAfter + .seconds(1)), lockEnabled: true)
        XCTAssertEqual(coordinator.state, .locked)
    }

    func test_clockGoingBackwards_stillLocks() {
        // Lock timing uses ContinuousClock, so changing the system time cannot skip it.
        let coordinator = AppCoordinator(clearSession: {})
        coordinator.state = .authenticated
        let t0 = ContinuousClock.now
        coordinator.appDidEnterBackground(now: t0)
        coordinator.appDidBecomeActive(now: t0.advanced(by: .seconds(-3600)), lockEnabled: true)
        XCTAssertEqual(coordinator.state, .locked)
    }

    func test_quickSwitch_orLockOff_staysUnlocked() {
        let coordinator = AppCoordinator(clearSession: {})
        coordinator.state = .authenticated
        let t0 = ContinuousClock.now
        coordinator.appDidEnterBackground(now: t0)
        coordinator.appDidBecomeActive(now: t0.advanced(by: .seconds(5)), lockEnabled: true)
        XCTAssertEqual(coordinator.state, .authenticated)

        coordinator.appDidEnterBackground(now: t0)
        coordinator.appDidBecomeActive(now: t0.advanced(by: .seconds(600)), lockEnabled: false)
        XCTAssertEqual(coordinator.state, .authenticated)
    }

    // MARK: - Lock does not depend on biometry availability

    func test_launch_withLockOn_locks_evenIfBiometryIsUnavailable() async {
        let coordinator = AppCoordinator(clearSession: {})
        // Only the user's setting decides the lock.
        coordinator.resolveInitialState(token: "t", lockEnabled: true)
        XCTAssertEqual(coordinator.state, .locked)
    }

    func test_launch_withoutToken_or_lockOff() async {
        let coordinator = AppCoordinator(clearSession: {})
        coordinator.resolveInitialState(token: nil, lockEnabled: true)
        XCTAssertEqual(coordinator.state, .notAuthenticated)
        coordinator.resolveInitialState(token: "", lockEnabled: true)
        XCTAssertEqual(coordinator.state, .notAuthenticated)
        coordinator.resolveInitialState(token: "t", lockEnabled: false)
        XCTAssertEqual(coordinator.state, .authenticated)
    }

    // MARK: - Sign out from the lock screen

    func test_signOutFromLockScreen_unregistersPushBeforeClearingTheSession() async {
        var steps: [String] = []
        let coordinator = AppCoordinator(clearSession: { steps.append("clear") })
        coordinator.state = .locked

        await coordinator.signOutFromLockScreen(unregisterPush: { steps.append("unregister") },
                                                revokeSession: { steps.append("revoke") })

        // Revoke on the server while the token is still in the Keychain.
        XCTAssertEqual(steps, ["unregister", "revoke", "clear"])
        XCTAssertEqual(coordinator.state, .notAuthenticated)
    }

    // MARK: - Logout revokes the refresh token on the server

    func test_logout_revokesTheRefreshTokenOnTheServer_thenClearsIt() async throws {
        let storage = MockStorageService()
        storage.savedToken = "access"
        storage.savedRefreshToken = "refresh-1"
        var revoked: [String] = []
        var tokenStillStoredWhileRevoking = false
        let useCase = LogoutUseCase(storage: storage, revokeRefreshToken: { token in
            revoked.append(token)
            tokenStillStoredWhileRevoking = storage.savedRefreshToken != nil
        })

        try await useCase.execute()

        XCTAssertEqual(revoked, ["refresh-1"])
        XCTAssertTrue(tokenStillStoredWhileRevoking)
        XCTAssertNil(storage.savedToken)
        XCTAssertNil(storage.savedRefreshToken)
    }

    func test_logout_revokesTheTokenLeftByARefreshInFlight() async throws {
        // Logout waits for an in-flight refresh and revokes the rotated token.
        let storage = MockStorageService()
        storage.savedToken = "access"
        storage.savedRefreshToken = "refresh-1"
        var revoked: [String] = []
        let useCase = LogoutUseCase(storage: storage,
                                    revokeRefreshToken: { revoked.append($0) },
                                    waitForRefresh: { storage.savedRefreshToken = "refresh-2" })

        try await useCase.execute()

        XCTAssertEqual(revoked, ["refresh-2"])
        XCTAssertNil(storage.savedRefreshToken)
    }

    func test_logout_withoutRefreshToken_skipsTheServerCall_andStillSignsOut() async throws {
        let storage = MockStorageService()
        storage.savedToken = "access"
        var calls = 0
        let useCase = LogoutUseCase(storage: storage, revokeRefreshToken: { _ in calls += 1 })

        try await useCase.execute()

        XCTAssertEqual(calls, 0)
        XCTAssertNil(storage.savedToken)
    }

    // MARK: - Launch uses only the lock setting

    func test_checkAuthStatus_withLockOn_locks_whateverTheBiometryState() {
        // Simulator without enrolled Face ID must still lock.
        let coordinator = AppCoordinator(clearSession: {})
        coordinator.checkAuthStatus(loadToken: { "t" }, lockEnabled: { true })
        XCTAssertEqual(coordinator.state, .locked)

        coordinator.checkAuthStatus(loadToken: { nil }, lockEnabled: { true })
        XCTAssertEqual(coordinator.state, .notAuthenticated)
    }

    // MARK: - Unlock falls back to the passcode

    func test_unlock_asksForBiometryWithPasscodeFallback() async {
        let context = FakeDeviceOwnerAuth()
        let manager = BiometricAuthManager(makeContext: { context })

        let unlocked = await manager.authenticate(reason: "r")

        XCTAssertTrue(unlocked)
        XCTAssertEqual(context.policies, [.deviceOwnerAuthentication, .deviceOwnerAuthentication],
                       "biometrics-only policy cannot unlock after a Face ID lockout")
    }

    func test_unlock_failsWhenNothingCanAuthenticate_orThePromptFails() async {
        let unavailable = FakeDeviceOwnerAuth()
        unavailable.canEvaluate = false
        let unlockedWithout = await BiometricAuthManager(makeContext: { unavailable }).authenticate(reason: "r")
        XCTAssertFalse(unlockedWithout)
        XCTAssertEqual(unavailable.policies.count, 1, "no prompt when the policy can't be evaluated")

        let cancelled = FakeDeviceOwnerAuth()
        cancelled.evaluateError = LAError(.userCancel)
        let unlockedCancelled = await BiometricAuthManager(makeContext: { cancelled }).authenticate(reason: "r")
        XCTAssertFalse(unlockedCancelled)
    }

    // MARK: - Reinstall starts signed out

    func test_firstLaunchAfterInstall_wipesKeychainOnce() async {
        let suite = "FreshInstallGuardTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var wipes = 0

        XCTAssertTrue(FreshInstallGuard.wipeLeftoverSessionIfNeeded(defaults: defaults, wipe: { wipes += 1 }))
        XCTAssertFalse(FreshInstallGuard.wipeLeftoverSessionIfNeeded(defaults: defaults, wipe: { wipes += 1 }))
        XCTAssertEqual(wipes, 1, "only the first launch after install wipes the leftover session")
    }

    func test_appLaunch_ranTheFreshInstallGuard() {
        // Pet_IOS_ProjectApp.init() must call FreshInstallGuard; the host app already ran it.
        XCTAssertTrue(UserDefaults.standard.bool(forKey: FreshInstallGuard.launchedKey))
    }

    func test_freshInstallGuard_writesNothingBeforeTheWipe() async {
        // The flag is set only after the wipe ran: a crash in between wipes again next launch.
        let suite = "FreshInstallGuardOrder-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var flagDuringWipe: Bool?

        FreshInstallGuard.wipeLeftoverSessionIfNeeded(defaults: defaults, wipe: {
            flagDuringWipe = defaults.bool(forKey: FreshInstallGuard.launchedKey)
        })

        XCTAssertEqual(flagDuringWipe, false)
        XCTAssertTrue(defaults.bool(forKey: FreshInstallGuard.launchedKey))
    }

    func test_activeWithoutBackground_doesNotLock() {
        // Face ID's own prompt makes the scene inactive → active without a background trip.
        let coordinator = AppCoordinator(clearSession: {})
        coordinator.state = .authenticated
        coordinator.appDidBecomeActive(now: ContinuousClock.now.advanced(by: .seconds(600)), lockEnabled: true)
        XCTAssertEqual(coordinator.state, .authenticated)
    }

}
