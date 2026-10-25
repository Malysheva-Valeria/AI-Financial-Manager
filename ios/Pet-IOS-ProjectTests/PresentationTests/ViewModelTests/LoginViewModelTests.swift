//
//  LoginViewModelTests.swift
//  Pet-IOS-ProjectTests
//

import XCTest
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
        vm.email = "user@example.com"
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
        let t0 = Date()
        coordinator.appDidEnterBackground(now: t0)
        coordinator.appDidBecomeActive(now: t0.addingTimeInterval(AppCoordinator.relockAfter + 1), lockEnabled: true)
        XCTAssertEqual(coordinator.state, .locked)
    }

    func test_quickSwitch_orLockOff_staysUnlocked() {
        let coordinator = AppCoordinator(clearSession: {})
        coordinator.state = .authenticated
        let t0 = Date()
        coordinator.appDidEnterBackground(now: t0)
        coordinator.appDidBecomeActive(now: t0.addingTimeInterval(5), lockEnabled: true)
        XCTAssertEqual(coordinator.state, .authenticated)

        coordinator.appDidEnterBackground(now: t0)
        coordinator.appDidBecomeActive(now: t0.addingTimeInterval(600), lockEnabled: false)
        XCTAssertEqual(coordinator.state, .authenticated)
    }

    func test_activeWithoutBackground_doesNotLock() {
        // Face ID's own prompt makes the scene inactive → active without a background trip.
        let coordinator = AppCoordinator(clearSession: {})
        coordinator.state = .authenticated
        coordinator.appDidBecomeActive(now: Date().addingTimeInterval(600), lockEnabled: true)
        XCTAssertEqual(coordinator.state, .authenticated)
    }

}
