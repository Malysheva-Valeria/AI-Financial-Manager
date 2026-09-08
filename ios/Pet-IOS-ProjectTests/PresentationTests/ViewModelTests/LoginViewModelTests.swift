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

    func test_isFormValid_requiresAtSignAndSixCharacterPassword() {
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
        XCTAssertEqual(vm.errorMessage, NetworkError.unauthorized.localizedDescription)
    }

    func test_login_unknownError_setsGenericErrorMessage() async {
        struct SomeOtherError: Error {}
        let authService = MockAuthService()
        authService.errorToThrow = SomeOtherError()
        let vm = makeViewModel(authService: authService)
        vm.email = "user@example.com"
        vm.password = "password1"

        await vm.login()

        XCTAssertEqual(vm.errorMessage, "Login failed. Please try again.")
    }

    func test_clearError_resetsErrorMessage() {
        let vm = makeViewModel()
        vm.errorMessage = "Something went wrong"

        vm.clearError()

        XCTAssertNil(vm.errorMessage)
    }
}
